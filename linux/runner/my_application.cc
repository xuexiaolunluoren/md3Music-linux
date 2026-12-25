#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gio/gio.h>
#include <gmodule.h>

#include "flutter/generated_plugin_registrant.h"

// ---------------------------------------------------------------------------
// MD3Music Linux 移植：系统托盘（AppIndicator / StatusNotifierItem）。
// 通过 g_module_open 动态加载 libayatana-appindicator3.so.1，避免把托盘库
// 变成硬依赖：桌面没有该库时自动降级为普通窗口（关闭按钮即退出）。
// 托盘菜单命令经 MethodChannel 发给 Dart 侧（由 PlayerProvider 执行）。
// ---------------------------------------------------------------------------
typedef struct _AppIndicator AppIndicator;
typedef AppIndicator* (*AppIndicatorNewFn)(const gchar*, const gchar*, gint);
typedef void (*AppIndicatorSetStatusFn)(AppIndicator*, gint);
typedef void (*AppIndicatorSetMenuFn)(AppIndicator*, GtkMenu*);
typedef void (*AppIndicatorSetIconFullFn)(AppIndicator*, const gchar*, const gchar*);

static AppIndicator* g_indicator = nullptr;
static AppIndicatorSetStatusFn g_indicator_set_status = nullptr;
static AppIndicatorSetMenuFn g_indicator_set_menu = nullptr;
static FlMethodChannel* g_tray_channel = nullptr;
static GtkWindow* g_main_window = nullptr;
static int g_restore_width = 0;
static int g_restore_height = 0;

static gboolean tray_restore_size_cb(gpointer user_data) {
  if (g_main_window != nullptr && g_restore_width > 1 && g_restore_height > 1) {
    gtk_window_resize(g_main_window, g_restore_width, g_restore_height);
  }
  return G_SOURCE_REMOVE;
}

static gboolean tray_grow_size_cb(gpointer user_data) {
  if (g_main_window != nullptr && g_restore_width > 1 &&
      g_restore_height > 1) {
    gtk_window_resize(g_main_window, g_restore_width, g_restore_height + 1);
    g_timeout_add(120, tray_restore_size_cb, nullptr);
  }
  return G_SOURCE_REMOVE;
}

static gboolean tray_remaximize_cb(gpointer user_data) {
  if (g_main_window != nullptr) {
    gtk_window_maximize(g_main_window);
  }
  return G_SOURCE_REMOVE;
}

static gboolean tray_unmaximize_cb(gpointer user_data) {
  if (g_main_window != nullptr) {
    gtk_window_unmaximize(g_main_window);
    g_timeout_add(140, tray_remaximize_cb, nullptr);
  }
  return G_SOURCE_REMOVE;
}

static gboolean tray_present_cb(gpointer user_data) {
  if (g_main_window != nullptr) {
    gtk_window_deiconify(g_main_window);
    gtk_window_present(g_main_window);
  }
  return G_SOURCE_REMOVE;
}

// 显示主窗口并确保 Flutter 重新出帧。
// GTK3 + Flutter Linux 在 Wayland 下 gtk_widget_hide() 会 unmap 承载 EGL 的
// 窗口；再次 show 时 Flutter embedder 不会主动重建/提交新帧，窗口全黑。
// 通过异步做一次尺寸往返（最大化窗口则 unmaximize→maximize）触发 configure
// 事件，强制 embedder 重新分配渲染面并重绘。
static void present_main_window() {
  if (g_main_window == nullptr) return;
  GtkWidget* widget = GTK_WIDGET(g_main_window);
  const gboolean was_visible = gtk_widget_get_visible(widget);
  gtk_widget_show(widget);
  gtk_window_deiconify(g_main_window);
  gtk_window_present(g_main_window);
  if (was_visible) return;
  // Wayland 下刚 map 的 surface 还没拿到 configure，立即 present 可能被
  // 合成器的 focus-stealing 防护忽略（窗口留在最小化/任务栏状态）；映射后
  // 再请求一次，并配合尺寸往返迫使 KWin 重新映射出帧。
  g_timeout_add(120, tray_present_cb, nullptr);

  if (gtk_window_is_maximized(g_main_window)) {
    g_timeout_add(80, tray_unmaximize_cb, nullptr);
  } else {
    int width = 0, height = 0;
    gtk_window_get_size(g_main_window, &width, &height);
    if (width > 1 && height > 1) {
      g_restore_width = width;
      g_restore_height = height;
      g_timeout_add(80, tray_grow_size_cb, nullptr);
    }
  }
}

static void tray_send_command(const gchar* command) {
  if (g_tray_channel == nullptr) return;
  g_autoptr(FlValue) args = fl_value_new_string(command);
  fl_method_channel_invoke_method(g_tray_channel, "onTrayCommand", args,
                                  nullptr, nullptr, nullptr);
}

static void tray_menu_show(GtkMenuItem* item, gpointer user_data) {
  present_main_window();
}

static void tray_menu_play_pause(GtkMenuItem* item, gpointer user_data) {
  tray_send_command("play_pause");
}

static void tray_menu_previous(GtkMenuItem* item, gpointer user_data) {
  tray_send_command("previous");
}

static void tray_menu_next(GtkMenuItem* item, gpointer user_data) {
  tray_send_command("next");
}

static void tray_menu_quit(GtkMenuItem* item, gpointer user_data) {
  tray_send_command("quit");
}

static GtkWidget* tray_append_item(GtkWidget* menu, const gchar* label,
                                   GCallback callback) {
  GtkWidget* item = gtk_menu_item_new_with_label(label);
  g_signal_connect(item, "activate", callback, nullptr);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), item);
  return item;
}

// 系统托盘的 AppIndicator 库通过 StatusNotifierWatcher 注册图标。若桌面没有
// 提供 watcher（例如未启用 AppIndicator 扩展的 GNOME），库虽然能加载但图标
// 无处显示，关闭窗口隐藏后用户就找不回应用。因此先确认 session bus 上有
// watcher，没有则按「无托盘」处理：不创建图标，关闭窗口正常退出。
static gboolean tray_watcher_available() {
  g_autoptr(GDBusConnection) connection =
      g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (connection == nullptr) return FALSE;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      connection, "org.freedesktop.DBus", "/org/freedesktop/DBus",
      "org.freedesktop.DBus", "NameHasOwner",
      g_variant_new("(s)", "org.kde.StatusNotifierWatcher"),
      G_VARIANT_TYPE("(b)"), G_DBUS_CALL_FLAGS_NONE, 500, nullptr, nullptr);
  if (reply == nullptr) return FALSE;
  gboolean has_owner = FALSE;
  g_variant_get(reply, "(b)", &has_owner);
  return has_owner;
}

static void setup_tray_indicator(const gchar* icon_path) {
  static gboolean tried = FALSE;
  if (tried) return;
  tried = TRUE;

  GModule* module =
      g_module_open("libayatana-appindicator3.so.1", G_MODULE_BIND_LAZY);
  if (module == nullptr) {
    module = g_module_open("libappindicator3.so.1", G_MODULE_BIND_LAZY);
  }
  if (module == nullptr) {
    g_message("MD3Music: AppIndicator 运行库不可用，系统托盘已禁用");
    return;
  }
  AppIndicatorNewFn indicator_new = nullptr;
  AppIndicatorSetIconFullFn set_icon_full = nullptr;
  g_module_symbol(module, "app_indicator_new", (gpointer*)&indicator_new);
  g_module_symbol(module, "app_indicator_set_status",
                  (gpointer*)&g_indicator_set_status);
  g_module_symbol(module, "app_indicator_set_menu",
                  (gpointer*)&g_indicator_set_menu);
  g_module_symbol(module, "app_indicator_set_icon_full",
                  (gpointer*)&set_icon_full);
  if (indicator_new == nullptr || g_indicator_set_status == nullptr ||
      g_indicator_set_menu == nullptr) {
    g_message("MD3Music: AppIndicator 符号缺失，系统托盘已禁用");
    return;
  }
  if (!tray_watcher_available()) {
    g_message(
        "MD3Music: 未检测到 StatusNotifierWatcher，系统托盘已禁用（关闭窗口将退出）");
    return;
  }
  const gchar* icon = (icon_path != nullptr && *icon_path != '\0')
                          ? icon_path
                          : "audio-x-generic";
  // APP_INDICATOR_CATEGORY_APPLICATION_STATUS = 0
  AppIndicator* indicator = indicator_new("md3music", icon, 0);
  if (indicator == nullptr) return;
  if (set_icon_full != nullptr && icon_path != nullptr) {
    set_icon_full(indicator, icon_path, "MD3Music");
  }

  GtkWidget* menu = gtk_menu_new();
  tray_append_item(menu, "显示主窗口", G_CALLBACK(tray_menu_show));
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());
  tray_append_item(menu, "播放 / 暂停", G_CALLBACK(tray_menu_play_pause));
  tray_append_item(menu, "上一首", G_CALLBACK(tray_menu_previous));
  tray_append_item(menu, "下一首", G_CALLBACK(tray_menu_next));
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());
  tray_append_item(menu, "退出 MD3Music", G_CALLBACK(tray_menu_quit));
  gtk_widget_show_all(menu);

  g_indicator_set_menu(indicator, GTK_MENU(menu));
  // APP_INDICATOR_STATUS_ACTIVE = 1
  g_indicator_set_status(indicator, 1);
  g_indicator = indicator;
  g_message("MD3Music: AppIndicator 系统托盘已启用");
}

// 关闭按钮：托盘可用时隐藏窗口到托盘（进程与音乐继续）；否则正常退出。
static gboolean main_window_delete_event(GtkWidget* widget, GdkEvent* event,
                                         gpointer user_data) {
  if (g_indicator != nullptr) {
    gtk_widget_hide(widget);
    return TRUE;
  }
  return FALSE;
}

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // 单实例：第二次启动经 GApplication 转发 Activate 到主实例这里，
  // 直接显示并抬升已存在的窗口，不再新建窗口/托盘/MPRIS 实例。
  if (g_main_window != nullptr) {
    present_main_window();
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 800);
  // MD3Music: 低于该尺寸时内容区已放不下侧栏/播放页顶栏。
  gtk_widget_set_size_request(GTK_WIDGET(window), 960, 640);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "MD3Music");
  // MD3Music Linux 移植：窗口/任务栏/托盘图标随 bundle 的 data/md3music.png 分发。
  g_autofree gchar* icon_path = nullptr;
  {
    g_autofree gchar* exe_path = g_file_read_link("/proc/self/exe", nullptr);
    if (exe_path != nullptr) {
      g_autofree gchar* exe_dir = g_path_get_dirname(exe_path);
      icon_path = g_build_filename(exe_dir, "data", "md3music.png", nullptr);
      gtk_window_set_icon_from_file(window, icon_path, nullptr);
    }
  }

  // MD3Music Linux 移植：关闭到托盘。必须在 fl_view 实例化/realize 之前连接：
  // Flutter embedder 在 view realize 时也会给顶层窗口接一个 delete-event，
  // 它的 handler 会直接发 System.requestAppExit 并返回 TRUE（吞掉事件），
  // 之后连接的 handler 根本不会被调用，导致点关闭按钮直接退出。
  // 先连接我们的 handler：托盘可用时隐藏窗口并返回 TRUE，信号发射到此为止，
  // embedder 的退出请求不会再发出；托盘不可用时返回 FALSE，交回 embedder 退出。
  g_main_window = window;
  g_signal_connect(window, "delete-event",
                   G_CALLBACK(main_window_delete_event), nullptr);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  // MD3Music Linux 移植：建立托盘通道 + 托盘图标（delete-event 已在窗口创建后连接）。
  if (g_tray_channel == nullptr) {
    FlBinaryMessenger* messenger =
        fl_engine_get_binary_messenger(fl_view_get_engine(view));
    g_tray_channel = fl_method_channel_new(
        messenger, "com.md3music.md3music/linux_tray",
        FL_METHOD_CODEC(fl_standard_method_codec_new()));
  }
  setup_tray_indicator(icon_path);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     (GApplicationFlags)0, nullptr));
}
