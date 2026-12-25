#!/usr/bin/env bash
# 修正 Flutter Linux release bundle 的运行时路径（在构建机上执行，打包前）：
# 1) Flutter 生成的插件 .so 的 RUNPATH 默认指向构建机的 ephemeral 目录（对外分发无效），
#    改为 $ORIGIN，让插件从自己所在的 bundle/lib 找同目录库；
# 2) 把真实的 ELF 可执行文件改名为 md3music-bin，并用跨发行版启动器 md3music 替换：
#    启动器在目标机器上检查 glibc/GTK/libsecret，并按实际安装位置解析 libmpv
#    （libmpv.so.1 或 libmpv.so.2），避免 tar 包携带构建机的绝对符号链接；
# 3) 移除 bundle/lib 里残留的 libmpv.so.1 符号链接，由启动器在目标机器运行时创建；
# 4) 同时刷新 bundle 内的桌面入口安装脚本，保证只改脚本重新打包时包内不是旧版本。
# 用法：bash linux/fix_bundle_runtime.sh [bundle目录]
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BUNDLE="${1:-$HERE/../build/linux/x64/release/bundle}"
LAUNCHER="$HERE/desktop/md3music-launcher.sh"
DESKTOP_INSTALLER="$HERE/desktop/install-desktop-entry.sh"
if [ ! -d "$BUNDLE/lib" ]; then
  echo "找不到 bundle/lib：$BUNDLE" >&2
  exit 1
fi
if [ ! -f "$LAUNCHER" ]; then
  echo "找不到启动器模板：$LAUNCHER" >&2
  exit 1
fi
if [ ! -f "$DESKTOP_INSTALLER" ]; then
  echo "找不到桌面入口脚本：$DESKTOP_INSTALLER" >&2
  exit 1
fi
if ! command -v patchelf >/dev/null 2>&1; then
  echo "错误：缺少 patchelf，无法修正插件 RUNPATH，分发包会带构建机路径。请先安装 patchelf。" >&2
  exit 1
fi
for f in "$BUNDLE"/lib/lib*.so; do
  rp="$(readelf -d "$f" | sed -n 's/.*(RUNPATH).*\[\(.*\)\]/\1/p')"
  case "$rp" in
    *ephemeral*) patchelf --set-rpath '$ORIGIN' "$f"; echo "RUNPATH -> \$ORIGIN: $(basename "$f")" ;;
  esac
done

# 首次运行：真实 ELF 改名为 md3music-bin；再次运行（已替换过）只刷新启动器。
if [ -f "$BUNDLE/md3music" ] && head -c 4 "$BUNDLE/md3music" 2>/dev/null | grep -q $'\x7fELF'; then
  mv -f "$BUNDLE/md3music" "$BUNDLE/md3music-bin"
fi
if [ ! -x "$BUNDLE/md3music-bin" ]; then
  echo "找不到主程序 $BUNDLE/md3music-bin" >&2
  exit 1
fi
install -m 755 "$LAUNCHER" "$BUNDLE/md3music"
echo "已安装跨发行版启动器：$BUNDLE/md3music（实际主程序 md3music-bin）"
install -m 755 "$DESKTOP_INSTALLER" "$BUNDLE/install-desktop-entry.sh"
echo "已同步桌面入口安装脚本：$BUNDLE/install-desktop-entry.sh"

# 不把构建机的绝对 libmpv 路径打进分发包；由 md3music 启动器在运行时解析。
if [ -L "$BUNDLE/lib/libmpv.so.1" ] || [ -e "$BUNDLE/lib/libmpv.so.1" ]; then
  rm -f "$BUNDLE/lib/libmpv.so.1"
  echo "已移除 bundle/lib/libmpv.so.1（由启动器运行时按目标系统创建）"
fi
