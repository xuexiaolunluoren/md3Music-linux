#!/usr/bin/env bash
# MD3Music Linux 启动器：跨发行版运行时自检 + libmpv 兼容链接。
#
# 预编译包在 Ubuntu 22.04（glibc 2.35）上构建，目标运行环境为 2022 年以后的主流
# x86_64 桌面发行版（glibc >= 2.34）。各发行版 libmpv 的 soname 不同（Ubuntu 22.04
# 为 libmpv.so.1，Arch/Fedora/openSUSE 及 Ubuntu 24.04 为 libmpv.so.2），而 Flutter
# 插件 libmedia_kit_video_plugin.so 链接时记录了 libmpv.so.1，因此这里在目标机器上
# 实际查找可用的 libmpv 并创建兼容链接，避免把构建机的绝对路径写死进 tar 包。
set -euo pipefail

SELF="$(readlink -f "$0" 2>/dev/null || printf '%s' "$0")"
DIR="$(cd "$(dirname "$SELF")" && pwd)"
BIN="$DIR/md3music-bin"

die() {
  printf 'MD3Music: %s\n' "$*" >&2
  exit 1
}

LIB_DIRS="/usr/lib/x86_64-linux-gnu /usr/lib64 /usr/lib /lib/x86_64-linux-gnu /lib64 /usr/local/lib"

has_soname() {
  local soname="$1" d
  if command -v ldconfig >/dev/null 2>&1; then
    if ldconfig -p 2>/dev/null | awk -v s="$soname" '$1 == s { found = 1 } END { exit !found }'; then
      return 0
    fi
  fi
  for d in $LIB_DIRS; do
    if [ -e "$d/$soname" ]; then return 0; fi
  done
  return 1
}

find_libmpv() {
  local soname p d
  if command -v ldconfig >/dev/null 2>&1; then
    for soname in libmpv.so.1 libmpv.so.2; do
      p="$(ldconfig -p 2>/dev/null | awk -v s="$soname" '$1 == s && $0 ~ /x86-64/ { print $NF; exit }')"
      if [ -n "${p:-}" ] && [ -e "$p" ]; then
        printf '%s\n' "$p"
        return 0
      fi
    done
  fi
  for soname in libmpv.so.1 libmpv.so.2; do
    for d in $LIB_DIRS; do
      if [ -e "$d/$soname" ]; then
        printf '%s\n' "$d/$soname"
        return 0
      fi
    done
  done
  return 1
}

# 1) glibc 版本下限：bundle 中二进制最高需要 GLIBC_2.34。
if command -v ldd >/dev/null 2>&1; then
  glibc="$(ldd --version 2>/dev/null | head -n 1 | awk '{print $NF}')"
  case "$glibc" in
    *[!0-9.]*|'') ;;
    *)
      major="${glibc%%.*}"
      rest="${glibc#*.}"
      minor="${rest%%.*}"
      if [ "$major" -lt 2 ] || { [ "$major" -eq 2 ] && [ "$minor" -lt 34 ]; }; then
        die "需要 glibc >= 2.34（当前 $glibc）。支持 Ubuntu 22.04+、Debian 12+、Fedora 36+、Arch/Manjaro/CachyOS、openSUSE Tumbleweed、RHEL/Rocky 9+ 等；更老的发行版请从源码重新构建。"
      fi
      ;;
  esac
fi

# 2) 系统依赖检查（GTK3 / libsecret 为硬依赖；AppIndicator 可选，缺失时自动降级为普通窗口）。
missing=""
has_soname libgtk-3.so.0 || missing="$missing libgtk-3.so.0"
has_soname libsecret-1.so.0 || missing="$missing libsecret-1.so.0"
if [ -n "$missing" ]; then
  cat >&2 <<MSG
MD3Music 缺少运行库：$missing
请按发行版安装（包名以系统软件源为准）：
  Debian/Ubuntu: sudo apt install libgtk-3-0 libsecret-1-0 libmpv2   # Ubuntu 22.04 为 libmpv1
  Fedora/RHEL:   sudo dnf install gtk3 libsecret mpv-libs
  Arch/Manjaro:  sudo pacman -S gtk3 libsecret mpv
  openSUSE:      sudo zypper install gtk3 libsecret-1-0 libmpv2
MSG
  exit 1
fi

# 3) libmpv soname 兼容：bundle 内没有可用 libmpv.so.1 时，在目标机器上解析并创建链接。
BUNDLE_MPV="$DIR/lib/libmpv.so.1"
if [ ! -e "$BUNDLE_MPV" ]; then
  rm -f "$BUNDLE_MPV" 2>/dev/null || true
  if ! MPV="$(find_libmpv)"; then
    cat >&2 <<'MSG'
MD3Music 缺少 libmpv。请按发行版安装（包名以系统软件源为准）：
  Debian/Ubuntu: sudo apt install libmpv2   # Ubuntu 22.04 为 libmpv1
  Fedora/RHEL:   sudo dnf install mpv-libs
  Arch/Manjaro:  sudo pacman -S mpv
  openSUSE:      sudo zypper install libmpv2
MSG
    exit 1
  fi
  if ln -sfn "$MPV" "$BUNDLE_MPV" 2>/dev/null && [ -e "$BUNDLE_MPV" ]; then
    :
  else
    # 安装目录只读时退回用户运行时目录（仅需一个 libmpv.so.1 链接）。
    RUNTIME_DIR="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/md3music-$(id -u)/lib"
    mkdir -p "$RUNTIME_DIR" || die "无法创建临时目录 $RUNTIME_DIR"
    ln -sfn "$MPV" "$RUNTIME_DIR/libmpv.so.1"
    export LD_LIBRARY_PATH="$RUNTIME_DIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  fi
fi

if [ ! -x "$BIN" ]; then
  die "找不到主程序 $BIN（请确认 bundle 完整，且已通过 linux/fix_bundle_runtime.sh 完成打包）"
fi
exec "$BIN" "$@"
