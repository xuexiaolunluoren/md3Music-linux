# Linux 桌面移植技术说明（x86_64）

本目录是 MD3Music 的非官方 Linux 桌面适配：Flutter GTK3 runner + `media_kit`（系统 libmpv）+ 内嵌 Rust API 服务，提供 MPRIS2 与 AppIndicator 托盘。用户向说明、发行版支持范围与安装步骤见仓库根目录 [README.md](../README.md)。

## 文件布局

- `runner/`：GTK3 runner（`my_application.cc` 负责窗口、单实例、AppIndicator 托盘与恢复窗口；`main.cc` 入口）。`runner/CMakeLists.txt` 提前链接系统 `libgcc_s`（见下文「播放崩溃修复」）。
- `CMakeLists.txt`：复用 Flutter Linux 构建，并自动 `cargo build --release` 构建 `kugou_api_server/rust`，把 `libkugou_server.so` 安装进 `bundle/lib/`。
- `fix_bundle_runtime.sh`：构建后处理脚本——要求 `patchelf` 并把插件 RUNPATH 改为 `$ORIGIN`；将 ELF 主程序改名为 `md3music-bin`，安装启动器 `md3music` 并同步桌面入口脚本 `install-desktop-entry.sh`；删除 bundle 内残留的 `libmpv.so.1` 链接。
- `desktop/md3music-launcher.sh`：跨发行版启动器——确认 x86_64 glibc 加载器存在（排除 Alpine/musl、NixOS）并检查 glibc ≥ 2.34 与 GTK3/libsecret；运行时按 `ldconfig`（含 `/sbin` 回退）或常见库目录查找 `libmpv.so.1` / `libmpv.so.2` 并创建兼容链接（安装目录只读时退回 `$XDG_RUNTIME_DIR` 或临时目录）；最后 `exec md3music-bin`。
- `desktop/install-desktop-entry.sh`：注册当前用户桌面入口（`~/.local/share/applications/md3music.desktop`），并把 512×512 图标安装到 `hicolor/512x512/apps/`。
- `package_linux.sh`：生成 `dist/md3music-linux-<version>-x86_64.tar.gz` 与 `.sha256`（当前为 `md3music-linux-6.5.0-x86_64.tar.gz`；顶级目录 `md3music-linux/`，不包含绝对 `libmpv` 链接，附带 `README.md`、`LICENSE`、`DISCLAIMER.md`），并保留固定名 `md3music-linux-x86_64.tar.gz` 兼容旧链接。

## 构建

依赖：Flutter 3.47.0+（验证 3.50.1）、Rust stable、clang、CMake、Ninja、pkg-config、patchelf，以及 GTK3 / libsecret / jsoncpp / libmpv / GStreamer / PulseAudio / ALSA / libayatana-appindicator3 开发包。各发行版包名与构建命令见根目录 README。

```bash
flutter pub get
flutter build linux --release
bash linux/fix_bundle_runtime.sh
bash linux/package_linux.sh
```

产物：`build/linux/x64/release/bundle/` 与 `dist/md3music-linux-<version>-x86_64.tar.gz`（当前为 `md3music-linux-6.5.0-x86_64.tar.gz`）及 `.sha256`。

## 本次移植的主要改动

- 新增 `linux/` Flutter GTK runner（应用 ID `com.md3music.md3music`，默认窗口 1280×800，最小 960×640）。
- `lib/core/platform_capabilities.dart` 增加 `isLinuxDesktop` / `isPcDesktop` / `supportsDynamicAlbumCover` 等门控；桌面交互与设置从 Windows 扩展到 Linux，Android/Windows 专属能力在 Linux 隐藏或降级。
- 音频：`just_audio_media_kit` + `media_kit_libs_linux`；视频：`video_player_media_kit` 统一走 libmpv。
- 内嵌 Rust API 服务器：`kugou_api_server/rust` 的 `tls_roots.rs` 以 `webpki-roots` 为底，非 Android 平台支持 `SSL_CERT_FILE` 追加系统/代理 CA。
- 安全存储：`lib/core/services/secure_store.dart`，Linux 写入 `~/.local/share/com.md3music.md3music/secure_store.json`（0600，明文）。
- MPRIS2：`lib/core/services/mpris_service.dart` 注册 `org.mpris.MediaPlayer2.md3music`。
- 托盘：`runner/my_application.cc` 动态加载 `libayatana-appindicator3.so.1` 或 `libappindicator3.so.1`，并通过 session D-Bus 检查 `org.kde.StatusNotifierWatcher`；库缺失或没有托盘宿主时自动降级为普通窗口（关闭即退出），有托盘宿主时菜单含显示主窗口/播放暂停/上一首/下一首/退出，关闭窗口隐藏到托盘。
- 窗口恢复：修复 GTK3 在 Wayland 下 `hide()` 后重新显示黑窗的问题（`present_main_window()` 通过 deiconify/present 与尺寸往返触发重绘）。
- 单实例：`GApplication` 使用唯一应用 ID，重复启动唤起已有主窗口。
- 平台通道门控：USB 音频、HomeWidget/fm_widget_sync、MediaStore 设备概览、Android SDK 版本查询、VivoMixSync、Home widget 等非 Linux 通道调用前置返回，消除启动与常用页面 `MissingPluginException`。
- 播放错误处理：`playback_error_event_gate.dart` 在曲尾 2 秒内将解码错误视为正常结束并切歌；`resume()` 空队列直接返回。
- 字体与歌词清晰度：bundle 携带 Windows 版同一份 `data/fonts/MD3MusicSans.ttf`（Noto Sans SC Medium 500，OFL），`WindowsDefaultFont` 在 Linux 启动时注册为全局与歌词默认字体，并把高于 500 的字重钳到 500，避免系统单档字族（如文泉驿正黑）假粗体导致歌词发糊。Linux 端歌词进一步对齐手机歌词页：默认关闭 `MaskFilter` 柔边模糊与按行距渐隐，未唱行、当前行未唱字与翻译行亮度统一为 0.72，已唱字 1.0，播放页背景蒙版由 35% 提高到 65%；字体/字重沿用 Windows，用户显式设置仍生效，其他平台保持原默认。
- 歌词流畅度：Linux 关闭「专辑动态封面」视频层（`supportsDynamicAlbumCover = !isLinuxDesktop`），设置页与播放页「界面设置」对应开关隐藏。实测开启时内嵌 1080×1080 视频纹理把逐帧歌词从 60fps 拖到约 40fps；关闭后稳定 59–60fps，`build` 0.4–1.1ms、`raster` 1.4–2.8ms。
- 歌词字号：Linux 当前行默认字号 40（Windows 50）；保留 60fps 平滑时钟、逐层 `RepaintBoundary` 与按行换行平衡。
- 播放崩溃修复：`libflutter_linux_gtk.so` 导出无版本 `_Unwind_*` 符号，而系统 `libmpv` 的 LuaJIT 需要版本化 `_Unwind_RaiseException@GCC_3.0`。`runner/CMakeLists.txt` 通过 `--no-as-needed` 提前链接 `libgcc_s`，使动态加载器优先解析系统符号，修复 mpv Lua 脚本抛错时的 SIGSEGV。
- 跨发行版启动：`md3music` 启动器在目标机器上确认 x86_64 glibc 加载器、glibc ≥ 2.34 与 GTK3/libsecret，定位系统 `libmpv.so.1` / `libmpv.so.2` 并创建兼容链接（只读安装目录回退到 `$XDG_RUNTIME_DIR/md3music-<uid>/lib` 并设置 `LD_LIBRARY_PATH`）；预编译包不包含构建机绝对路径；构建脚本强制使用 `patchelf`，Rust 服务按 `Cargo.lock` 以 `--locked` 构建。

## 已验证范围

### 2026-12-25（当前版本）

- Ubuntu 22.04 构建机（glibc 2.35，`libmpv.so.1`）：
  - `flutter build linux --release` 成功；`flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings` 退出码 0（492 issues：448 info + 44 warning，0 error）。
  - `flutter test test/widgets/apple_lyrics`：1085 通过 / 1 跳过；`flutter test test/core/platform_capabilities_test.dart test/widgets/apple_lyrics/layout/linux_lyric_clarity_test.dart`：23 通过。
  - 最新预编译包（Xvfb + 独立 session bus）：无 `StatusNotifierWatcher` 时托盘禁用、关闭窗口退出，`first_frame` 约 0.7s（655–722ms）；伪造 watcher 时托盘启用、关闭窗口隐藏到托盘、再次启动恢复窗口，`first_frame` 718ms；只读安装目录（0555）回退到 `$XDG_RUNTIME_DIR/md3music-<uid>/lib`，`first_frame` 约 0.65s（654–655ms）；自动创建 `lib/libmpv.so.1 -> /lib/x86_64-linux-gnu/libmpv.so.1`。
  - `install-desktop-entry.sh`：在临时 `XDG_DATA_HOME` 下生成 `applications/md3music.desktop`、`icons/hicolor/512x512/apps/md3music.png` 与 `icon-theme.cache`，desktop 的 `Exec` 含引号，`StartupWMClass=com.md3music.md3music`。
- CachyOS 真机（KDE Plasma 6 Wayland + XWayland，mpv 0.42，系统仅 `libmpv.so.2`）：预编译包解压时无 `libmpv.so.1`，启动器自动创建 `lib/libmpv.so.1 -> /usr/lib/libmpv.so.2`；主界面、在线播放、全屏歌词页、暂停/MPRIS 控制正常；整个测试过程未创建 `NativeVideoController` 视频纹理。该轮真机验证基于 `9df4f26d` 构建；之后新增的托盘 watcher 检测与歌词平台口径修正未在 CachyOS 真机复测。
- 歌词流畅度 A/B（同机同曲，插桩构建）：动态封面开启 40.9–44.8fps、`late25ms` 29–36/2s；关闭后 59.0–60.0fps、`late25ms` ≤1/2s。
- 未逐一真机验证：Fedora / openSUSE / RHEL / Debian / Linux Mint 等（依赖包名已按各发行版仓库核对；启动器逻辑覆盖 `libmpv.so.1`、`libmpv.so.2`、`/usr/lib64` 与 `$XDG_RUNTIME_DIR` 回退）。

### 2026-12-24（历史记录）

- CachyOS 真机：启动到主界面、登录态资料加载、发现页/搜索真实在线数据、本地扫描与播放、MPRIS2、AppIndicator 托盘、关闭到托盘、托盘退出。
- 在线播放与崩溃回归：修复后持续播放约 27 秒并连续切歌两次无 coredump；`LD_DEBUG=bindings` 确认 LuaJIT 的 `_Unwind_RaiseException [GCC_3.0]` 绑定到系统 `libgcc_s.so.1`。

## 已知限制

- Linux 专属系统级桌面歌词浮窗未实现；应用内歌词与设置可用。
- Windows / Android 专属能力在 Linux 不可用或安全降级（系统更新、任务栏进度、WASAPI/Viper/ASIO、USB 独占、系统声音内录识曲、系统音效、通知栏/锁屏歌词、桌面小组件、扫码登录等）。
- Linux 版关闭专辑动态封面（性能原因）。
- `secure_store.json` 为 0600 明文，仅适用于可信本地账户。
- 预编译包要求 glibc ≥ 2.34；更老的发行版（Ubuntu 20.04、Debian 11、openSUSE Leap 15 等）、Alpine（musl）、NixOS 需从源码自行构建。
