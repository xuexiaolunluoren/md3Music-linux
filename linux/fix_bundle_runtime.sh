#!/usr/bin/env bash
# 修正 Flutter Linux release bundle 的运行时路径（在构建机上执行，打包前）：
# 1) Flutter 生成的插件 .so 的 RUNPATH 默认指向构建机的 ephemeral 目录（对外分发无效），
#    改为 $ORIGIN，让插件从自己所在的 bundle/lib 找同目录库；
# 2) 把真实的 ELF 可执行文件改名为 md3music-bin，并用跨发行版启动器 md3music 替换：
#    启动器在目标机器上检查 glibc/GTK/libsecret，并按实际安装位置解析 libmpv
#    （libmpv.so.1 或 libmpv.so.2），避免 tar 包携带构建机的绝对符号链接；
# 3) 移除 bundle/lib 里残留的 libmpv.so.1 符号链接，由启动器在目标机器运行时创建。
# 用法：bash linux/fix_bundle_runtime.sh [bundle目录]
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BUNDLE="${1:-$HERE/../build/linux/x64/release/bundle}"
LAUNCHER="$HERE/desktop/md3music-launcher.sh"
if [ ! -d "$BUNDLE/lib" ]; then
  echo "找不到 bundle/lib：$BUNDLE" >&2
  exit 1
fi
if [ ! -f "$LAUNCHER" ]; then
  echo "找不到启动器模板：$LAUNCHER" >&2
  exit 1
fi
if command -v patchelf >/dev/null 2>&1; then
  for f in "$BUNDLE"/lib/lib*.so; do
    rp="$(readelf -d "$f" | sed -n 's/.*(RUNPATH).*\[\(.*\)\]/\1/p')"
    case "$rp" in
      *ephemeral*) patchelf --set-rpath '$ORIGIN' "$f"; echo "RUNPATH -> \$ORIGIN: $(basename "$f")" ;;
    esac
  done
else
  echo "警告：未安装 patchelf，插件 RUNPATH 未修正（Ubuntu 本机可用，跨发行版分发可能有硬编码路径）" >&2
fi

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

# 不把构建机的绝对 libmpv 路径打进分发包；由 md3music 启动器在运行时解析。
if [ -L "$BUNDLE/lib/libmpv.so.1" ] || [ -e "$BUNDLE/lib/libmpv.so.1" ]; then
  rm -f "$BUNDLE/lib/libmpv.so.1"
  echo "已移除 bundle/lib/libmpv.so.1（由启动器运行时按目标系统创建）"
fi
