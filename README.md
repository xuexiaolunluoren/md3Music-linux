# MD3Music Linux（非官方 Linux 桌面移植）

基于 [zzyoxml/md3Music](https://github.com/zzyoxml/md3Music) 源码维护的 **Linux x86_64 桌面版**：Flutter + Rust，使用原生 GTK3 runner、系统 `libmpv` 与 MPRIS2，不需要 Wine，也不依赖 Arch 专属组件。

> 本仓库只维护 Linux 桌面移植与打包，不提供 Android / Windows / TV 构建。上游完整说明见[上游仓库](https://github.com/zzyoxml/md3Music)。本项目仅供学习，请勿用于商业用途，详见 [DISCLAIMER.md](DISCLAIMER.md)。

## Linux 版特性

- **在线音乐与本地播放**：搜索、推荐、排行、歌单/专辑/歌手、本地音乐扫描与播放；酷狗 API 服务（Rust）内嵌在 `lib/libkugou_server.so`，随应用本地启动，无外部服务器依赖。
- **播放后端**：`media_kit` + 系统 `libmpv` 提供在线/本地音频与视频播放；`video_player` 统一走 libmpv（MV 播放链路）。
- **歌词体验**：Apple Music 风格逐字歌词（KRC/LRC）、翻译/罗马音、动态取色与省电模式；Linux 端关闭柔边模糊与按行距渐隐、提高未唱行/翻译亮度与背景蒙版，清晰度对齐手机歌词页（见下文「Linux 适配说明」）；修复了逐帧歌词卡顿。
- **桌面集成**：MPRIS2 系统媒体控制（`org.mpris.MediaPlayer2.md3music`）、AppIndicator 系统托盘（缺少运行库或桌面无 StatusNotifier 托盘宿主时自动降级为普通窗口，关闭即退出）、关闭到托盘、单实例启动、桌面入口脚本。
- **界面与设置**：MD3 / Apple Music 双播放页风格、逐字歌词、主题配色、设置搜索；Android / Windows 专属入口（USB 独占、桌面歌词浮窗、Viper、系统更新等）在 Linux 隐藏或安全降级。

## 支持范围

| 项目 | 说明 |
| --- | --- |
| 架构 | x86_64 |
| C 运行库 | glibc ≥ 2.34 |
| 图形环境 | X11 或 Wayland（GTK3 原生窗口；CachyOS KDE Wayland 已实测） |
| 必需运行库 | `libgtk-3.so.0`、`libsecret-1.so.0`、`libmpv.so.1` 或 `libmpv.so.2`（启动器自动适配） |
| 可选运行库 | `libayatana-appindicator3.so.1` 或 `libappindicator3.so.1`（系统托盘；同时需要桌面提供 `org.kde.StatusNotifierWatcher`，GNOME 默认需启用 AppIndicator 扩展） |

**已实测**：CachyOS（KDE Plasma 6 Wayland，`libmpv.so.2`）安装、启动、在线播放、全屏歌词页、暂停/MPRIS 控制；Ubuntu 22.04（glibc 2.35，`libmpv.so.1`）构建、Xvfb 启动冒烟、只读安装目录回退验证。

**预期可用（未逐一真机验证）**：Ubuntu 22.04 / 24.04、Debian 12 / 13、Linux Mint 21+、Fedora 36+、Arch / Manjaro / CachyOS、openSUSE Tumbleweed、RHEL / Rocky 9+。Alpine（musl）、NixOS 以及 glibc < 2.34 的发行版（Ubuntu 20.04、Debian 11、openSUSE Leap 15 等）不能直接使用预编译包，需要从源码重新构建。

## 安装与运行（预编译包）

从 [Releases](https://github.com/xuexiaolunluoren/md3Music-linux/releases) 下载对应版本的预编译包（当前为 `md3music-linux-6.5.0-x86_64.tar.gz`，同页提供 `.sha256` 校验文件）。

预编译包不携带任何发行版专属路径：`md3music` 是启动器脚本，会在目标机器上检查 glibc / GTK / libsecret，并把实际找到的 `libmpv.so.1` 或 `libmpv.so.2` 链接给 `libmedia_kit_video_plugin.so`。

1. 安装运行库（按你的发行版选一行；包名已按各发行版实际仓库核对，GTK3 的 `t64` 是 64 位 `time_t` 迁移后的包名）：

```bash
# Debian 12
sudo apt install libgtk-3-0 libsecret-1-0 libmpv2

# Ubuntu 22.04 / Linux Mint 21
sudo apt install libgtk-3-0 libsecret-1-0 libmpv1

# Debian 13 / Ubuntu 24.04 及更新版本
sudo apt install libgtk-3-0t64 libsecret-1-0 libmpv2

# Fedora
sudo dnf install gtk3 libsecret mpv-libs

# RHEL / Rocky 9（mpv-libs 位于 EPEL，需先启用 EPEL）
sudo dnf install epel-release && sudo dnf install gtk3 libsecret mpv-libs

# Arch / Manjaro / CachyOS
sudo pacman -S gtk3 libsecret mpv

# openSUSE
sudo zypper install gtk3 libsecret-1-0 libmpv2
```

2. 解压并注册桌面入口：

```bash
mkdir -p ~/.local/opt
tar -xzf md3music-linux-6.5.0-x86_64.tar.gz -C ~/.local/opt
~/.local/opt/md3music-linux/install-desktop-entry.sh
```

之后从应用菜单启动 **MD3Music**，或直接执行 `~/.local/opt/md3music-linux/md3music`。卸载时删除 `~/.local/opt/md3music-linux` 及桌面入口脚本提示的两个文件即可。

## 从源码构建

依赖：

- Flutter 3.47.0+（已验证 3.50.1 / Dart 3.14.0）
- Rust stable（`cargo`，CMake 会自动构建内嵌 API 服务）
- `clang`、`cmake`、`ninja`、`pkg-config`、`patchelf`
- 构建库：GTK3、libsecret、jsoncpp、libmpv、GStreamer、PulseAudio/ALSA、libayatana-appindicator3 的开发包

Debian / Ubuntu：

```bash
sudo apt install clang cmake ninja-build pkg-config patchelf \
  libgtk-3-dev libsecret-1-dev libjsoncpp-dev libmpv-dev \
  libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev \
  libpulse-dev libasound2-dev libayatana-appindicator3-dev
```

Arch / CachyOS：

```bash
sudo pacman -S --needed clang cmake ninja pkgconf patchelf gtk3 libsecret jsoncpp mpv \
  gstreamer gst-plugins-base libpulse alsa-lib libayatana-appindicator
```

Fedora（包名以系统源为准）：

```bash
sudo dnf install clang cmake ninja-build pkgconf-pkg-config patchelf gtk3-devel \
  libsecret-devel jsoncpp-devel mpv-libs-devel gstreamer1-devel \
  gstreamer1-plugins-base-devel pulseaudio-libs-devel alsa-lib-devel \
  libayatana-appindicator-gtk3-devel
```

构建与打包：

```bash
flutter pub get
flutter build linux --release
bash linux/fix_bundle_runtime.sh   # 修正插件 RUNPATH、安装跨发行版启动器
bash linux/package_linux.sh        # 生成 dist/md3music-linux-<版本>-x86_64.tar.gz 与 .sha256
```

产物位于 `build/linux/x64/release/bundle/` 与 `dist/md3music-linux-<版本>-x86_64.tar.gz`（当前版本为 `6.5.0`）。`fix_bundle_runtime.sh` 会把真实 ELF 改名为 `md3music-bin`、安装 `md3music` 启动器，并移除构建机的 `libmpv` 绝对路径链接；测试或分发时请运行启动器 `./md3music`。更详细的技术说明见 [linux/README.md](linux/README.md)。

## Linux 适配说明

- **GTK runner 与平台门控**：新增 `linux/` Flutter GTK runner（应用 ID `com.md3music.md3music`，默认窗口 1280×800，最小 960×640）；`platform_capabilities.dart` 增加 `isLinuxDesktop` / `isPcDesktop`，把桌面交互与设置门控从 Windows 扩展到 Linux；Android 专属平台通道（USB 音频、HomeWidget、设备歌词、MediaStore 等）在 Linux 门控，避免 `MissingPluginException`。
- **音频 / 视频**：`just_audio_media_kit` + `media_kit_libs_linux` 接入 libmpv；`video_player_media_kit` 统一视频后端。
- **内嵌 Rust API 服务**：`kugou_api_server/rust` 的 `tls_roots.rs` 在非 Android 平台以 `webpki-roots` 为底，并通过 `SSL_CERT_FILE` 支持系统/代理 CA，修复在线接口证书错误。
- **安全存储**：Linux 写入 `~/.local/share/com.md3music.md3music/secure_store.json`（权限 0600，明文；Android/iOS/Windows 保持原有安全存储）。
- **桌面集成**：新增 MPRIS2 服务；`my_application.cc` 动态加载 `libayatana-appindicator3.so.1` / `libappindicator3.so.1` 提供托盘与关闭到托盘，启动前通过 D-Bus 检查 `org.kde.StatusNotifierWatcher` 是否存在（无 watcher 时禁用托盘、关闭窗口即退出，避免 GNOME 等桌面隐藏后找不到窗口），恢复主窗口时处理 Wayland 下隐藏再显示的黑窗问题；单实例由 `GApplication` 保证，重复启动会唤起已有窗口。
- **播放稳定性修复**：`linux/runner/CMakeLists.txt` 提前链接系统 `libgcc_s`，避免 Flutter 导出的无版本 `_Unwind_*` 符号抢占 LuaJIT 的版本化异常展开符号导致 libmpv 播放崩溃；`playback_error_event_gate.dart` 在曲尾 2 秒内把解码错误视为正常结束并切歌；空队列时 `resume()` 直接返回。
- **字体与 Windows 一致**：bundle 内置与 Windows 便携版相同的 `data/fonts/MD3MusicSans.ttf`（Noto Sans SC Medium 500，OFL 许可），启动时注册为全局/歌词默认字体；字重高于 500 回落到 500，避免 Linux 系统字体（文泉驿正黑等单档字族）做假粗体合成导致笔画发糊。
- **歌词清晰度（对齐手机歌词页）**：Linux 默认关闭逐字 `MaskFilter` 柔边模糊与按行距渐隐，未唱行、当前行未唱字与翻译行亮度统一为 0.72，已唱字 1.0，播放页封面背景蒙版由 35% 提高到 65%；字体/字重沿用 Windows 版的 `MD3MusicSans`。用户显式修改歌词设置仍生效，Windows 等其他平台保持原默认。
- **歌词卡顿修复**：实测全屏播放页开启「专辑动态封面」时，内嵌 1080×1080 视频纹理会把逐帧歌词从稳定 60fps（`build` ≈ 0.5–1ms / `raster` ≈ 2ms）拖到约 40fps（帧间隔 25–50ms，UI/GPU 耗时本身正常）；Linux 版因此关闭动态封面视频层并隐藏对应开关（`supportsDynamicAlbumCover`），静态封面兜底。歌词层本身保留 60fps 平滑时钟与分层 `RepaintBoundary` 优化。
- **跨发行版打包与运行时自检**：插件 RUNPATH 统一为 `$ORIGIN`；预编译包不写死构建机的 `libmpv` 路径，由 `md3music` 启动器检查 x86_64 glibc 加载器、glibc ≥ 2.34、GTK3/libsecret，按 `ldconfig`/常见库目录解析 `libmpv.so.1` 或 `libmpv.so.2` 并创建兼容链接，安装目录只读时回退到 `$XDG_RUNTIME_DIR/md3music-<uid>/lib`；`fix_bundle_runtime.sh` 与 `package_linux.sh` 可复现构建产物，包内附带 `README.md`、`LICENSE` 与 `DISCLAIMER.md`。

## 已知限制

- 仅提供 x86_64 预编译包；ARM64 或非 glibc 发行版需要自行交叉/源码构建。
- 系统托盘依赖桌面提供 `org.kde.StatusNotifierWatcher`（KDE、Xfce、启用 AppIndicator 扩展的 GNOME 等）；未提供时应用按普通窗口运行，关闭窗口即退出。
- Linux 暂无系统级桌面歌词浮窗（应用内歌词页与设置正常）；原 Windows/Android 专属能力（系统更新、任务栏进度、WASAPI/Viper/ASIO、USB 独占、系统声音内录识曲、全局热键、通知栏/锁屏歌词、桌面小组件等）不可用或安全降级。
- Linux 版关闭专辑动态封面（性能原因，未来如能消除视频纹理对帧率的影响再恢复）。
- MV 播放链路已接入 libmpv，但未做自动化出帧回归。
- `secure_store.json` 为 0600 明文，仅适用于可信本地账户。

## 验证记录（2026-12-25）

- 构建与静态检查：Ubuntu 22.04（glibc 2.35）`flutter build linux --release` 通过；`flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings` 退出码 0（492 issues：448 info + 44 warning，0 error）。
- 自动测试：`flutter test test/widgets/apple_lyrics` 1085 项通过、1 项跳过；`flutter test test/core/platform_capabilities_test.dart test/widgets/apple_lyrics/layout/linux_lyric_clarity_test.dart` 23 项通过（含 Linux 关闭动态封面、门控点与歌词清晰度默认值）。
- 歌词流畅度 A/B（CachyOS，KDE Plasma 6 Wayland）：同一首在线歌曲，动态封面开启时 40.9–44.8fps、`late25ms` 约 29–36/2s；仅关闭动态封面后 59.0–60.0fps、`late25ms` ≤1/2s，`buildAvg` 0.4–1.1ms、`rasterAvg` 1.4–2.8ms。
- 跨发行版启动器（最新预编译包，Ubuntu 22.04 / glibc 2.35 / `libmpv.so.1`）：Xvfb + 独立 session bus 下，无 `StatusNotifierWatcher` 时托盘禁用、关闭窗口退出，`first_frame` 约 0.7s（655–722ms）；伪造 watcher 时托盘启用、关闭窗口隐藏到托盘、再次启动恢复窗口，`first_frame` 718ms；只读安装目录（0555）回退到 `$XDG_RUNTIME_DIR/md3music-<uid>/lib` 创建 `libmpv.so.1` 链接，`first_frame` 约 0.65s（654–655ms）；`install-desktop-entry.sh` 生成 `applications/md3music.desktop`、`hicolor/512x512/apps/md3music.png` 与 `icon-theme.cache`。
- 跨发行版启动器（CachyOS 真机，KDE Plasma 6 Wayland，系统仅提供 `libmpv.so.2`）：解压后无 `libmpv.so.1` 链接，首次启动自动创建 `lib/libmpv.so.1 -> /usr/lib/libmpv.so.2` 并正常进入主界面、播放与全屏歌词页。该轮真机验证基于 `9df4f26d` 构建；此后新增的托盘 watcher 检测与歌词平台口径修正未在 CachyOS 真机复测。
- 兼容性边界：预编译 ELF 为 x86_64，最高要求 `GLIBC_2.34`、`GLIBCXX_3.4.29`，依赖 GTK3 / libsecret / libmpv（`libmpv.so.1` 或 `libmpv.so.2`）；Alpine（musl）、NixOS、glibc < 2.34 及 ARM64 不可直接使用预编译包。依赖包名已核对 Debian 12/13、Ubuntu 22.04/24.04、Fedora、Arch、openSUSE、RHEL/Rocky 9；除上述 Ubuntu 22.04 与历史 CachyOS 外，其余发行版未逐一真机运行。
