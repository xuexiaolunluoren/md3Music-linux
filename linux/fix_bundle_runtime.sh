#!/usr/bin/env bash
# 修正 Flutter Linux release bundle 的运行时路径（在构建机上执行，打包前）：
# 1) Flutter 生成的插件 .so 的 RUNPATH 默认指向构建机的 ephemeral 目录（对外分发无效），
#    改为 $ORIGIN，让插件从自己所在的 bundle/lib 找同目录库；
# 2) media_kit_video 的 Linux 插件对 libmpv.so.1 有硬链接依赖（Ubuntu libmpv1 的 soname），
#    而 CachyOS/Arch 的 mpv 包只提供 libmpv.so.2。这里在 bundle/lib 放兼容符号链接
#    libmpv.so.1 指向系统实际存在的 libmpv（优先 .so.1，其次 .so.2）：CachyOS 命中
#    libmpv.so.2；Ubuntu 等直接命中系统 libmpv.so.1。找不到系统库时跳过并警告。
# 用法：bash linux/fix_bundle_runtime.sh [bundle目录]
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BUNDLE="${1:-$HERE/../build/linux/x64/release/bundle}"
if [ ! -d "$BUNDLE/lib" ]; then
  echo "找不到 bundle/lib：$BUNDLE" >&2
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
MPV_TARGET=""
if command -v ldconfig >/dev/null 2>&1; then
  for soname in libmpv.so.1 libmpv.so.2; do
    cand="$(ldconfig -p 2>/dev/null | awk -v s="$soname" '$1 == s && $0 ~ /x86-64/ { print $NF; exit }')"
    if [ -n "$cand" ] && [ -e "$cand" ]; then
      MPV_TARGET="$cand"
      break
    fi
  done
fi
if [ -z "$MPV_TARGET" ]; then
  for cand in /usr/lib/libmpv.so.2 /usr/lib64/libmpv.so.2 \
              /usr/lib/x86_64-linux-gnu/libmpv.so.2 \
              /usr/lib/libmpv.so.1 /usr/lib/x86_64-linux-gnu/libmpv.so.1; do
    if [ -e "$cand" ]; then
      MPV_TARGET="$cand"
      break
    fi
  done
fi
if [ -n "$MPV_TARGET" ]; then
  ln -sfn "$MPV_TARGET" "$BUNDLE/lib/libmpv.so.1"
  echo "libmpv.so.1 -> $MPV_TARGET 兼容链接已就位：$BUNDLE/lib/libmpv.so.1"
else
  echo "警告：未找到系统 libmpv.so.1 / libmpv.so.2，未创建兼容链接" >&2
fi
