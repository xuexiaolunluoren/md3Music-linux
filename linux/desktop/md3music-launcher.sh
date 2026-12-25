#!/usr/bin/env bash
# MD3Music Linux 启动器：跨发行版运行时自检 + libmpv 兼容链接。
#
# 预编译包在 Ubuntu 22.04（glibc 2.35）上构建，目标运行环境为 2022 年以后的主流
# x86_64 glibc 桌面发行版（glibc >= 2.34）。各发行版 libmpv 的 soname 不同（Ubuntu 22.04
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

print_install_help() {
  cat >&2 <<'MSG'
请按发行版安装缺少的运行库（包名以系统软件源为准）：
  Debian 12:                 sudo apt install libgtk-3-0 libsecret-1-0 libmpv2
  Ubuntu 22.04 / Mint 21:    sudo apt install libgtk-3-0 libsecret-1-0 libmpv1
  Debian 13 / Ubuntu 24.04+: sudo apt install libgtk-3-0t64 libsecret-1-0 libmpv2
  Fedora:                    sudo dnf install gtk3 libsecret mpv-libs
  RHEL / Rocky 9:            sudo dnf install epel-release && sudo dnf install gtk3 libsecret mpv-libs
  Arch / Manjaro / CachyOS:  sudo pacman -S gtk3 libsecret mpv
  openSUSE:                  sudo zypper install gtk3 libsecret-1-0 libmpv2
MSG
}

# 非登录 shell（例如部分桌面启动器）的 PATH 可能不含 /sbin。
find_ldconfig() {
  if command -v ldconfig >/dev/null 2>&1; then
    command -v ldconfig
    return 0
  fi
  local p
  for p in /sbin/ldconfig /usr/sbin/ldconfig; do
    if [ -x "$p" ]; then
      printf '%s\n' "$p"
      return 0
    fi
  done
  return 1
}

LDCONFIG="$(find_ldconfig || true)"

has_soname() {
  local soname="$1" d
  if [ -n "$LDCONFIG" ]; then
    if "$LDCONFIG" -p 2>/dev/null | awk -v s="$soname" '$1 == s { found = 1 } END { exit !found }'; then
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
  if [ -n "$LDCONFIG" ]; then
    for soname in libmpv.so.1 libmpv.so.2; do
      p="$("$LDCONFIG" -p 2>/dev/null | awk -v s="$soname" '$1 == s && $0 ~ /x86-64/ { print $NF; exit }' || true)"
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

# 1) 仅支持 x86_64 glibc（排除 Alpine/musl、NixOS 等非 FHS 系统），并检查 glibc 版本下限。
GLIBC_LOADER=""
for p in /lib64/ld-linux-x86-64.so.2 /lib/x86_64-linux-gnu/ld-linux-x86-64.so.2 /usr/lib64/ld-linux-x86-64.so.2; do
  if [ -e "$p" ]; then
    GLIBC_LOADER="$p"
    break
  fi
done
if [ -z "$GLIBC_LOADER" ]; then
  die "未找到 glibc 动态加载器 ld-linux-x86-64.so.2。预编译包仅支持 x86_64 glibc 发行版，不支持 Alpine（musl）、NixOS 等系统；请从源码重新构建。"
fi
glibc="$("$GLIBC_LOADER" --version 2>/dev/null | head -n 1 | awk '{print $NF}' || true)"
glibc="${glibc%.}"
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

# 2) 系统依赖检查（GTK3 / libsecret 为硬依赖；AppIndicator 可选，缺失或无托盘宿主时自动降级为普通窗口）。
missing=""
has_soname libgtk-3.so.0 || missing="$missing libgtk-3.so.0"
has_soname libsecret-1.so.0 || missing="$missing libsecret-1.so.0"
if [ -n "$missing" ]; then
  printf 'MD3Music 缺少运行库：%s\n' "$missing" >&2
  print_install_help
  exit 1
fi

# 3) libmpv soname 兼容：bundle 内没有可用 libmpv.so.1 时，在目标机器上解析并创建链接。
BUNDLE_MPV="$DIR/lib/libmpv.so.1"
if [ ! -e "$BUNDLE_MPV" ]; then
  rm -f "$BUNDLE_MPV" 2>/dev/null || true
  if ! MPV="$(find_libmpv)"; then
    printf 'MD3Music 缺少 libmpv。\n' >&2
    print_install_help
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