#!/usr/bin/env bash
# 生成可跨发行版分发的 Linux x86_64 预编译包：
# dist/md3music-linux-x86_64.tar.gz（解压后顶级目录 md3music-linux/）。
# 前置：已执行 flutter build linux --release。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUNDLE="$ROOT/build/linux/x64/release/bundle"
bash "$ROOT/linux/fix_bundle_runtime.sh" "$BUNDLE"
# 不携带构建机的 libmpv 绝对符号链接，由启动器在目标机器运行时解析。
rm -f "$BUNDLE/lib/libmpv.so.1"
STAGE_ROOT="$ROOT/dist/.stage"
STAGE="$STAGE_ROOT/md3music-linux"
rm -rf "$STAGE_ROOT"
mkdir -p "$STAGE" "$ROOT/dist"
tar -C "$BUNDLE" --exclude='*/.fuse*' --exclude='.fuse*' -cf - . | tar -C "$STAGE" -xf -
tar -C "$STAGE_ROOT" -czf "$ROOT/dist/md3music-linux-x86_64.tar.gz" md3music-linux
rm -rf "$STAGE_ROOT"
ls -lh "$ROOT/dist/md3music-linux-x86_64.tar.gz"
