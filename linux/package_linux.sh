#!/usr/bin/env bash
# 生成可跨发行版分发的 Linux x86_64 预编译包：
# dist/md3music-linux-<version>-x86_64.tar.gz（解压后顶级目录 md3music-linux/）
# 以及对应的 .sha256 校验文件；同时保留固定名兼容旧链接。
# 前置：已执行 flutter build linux --release。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUNDLE="$ROOT/build/linux/x64/release/bundle"
VERSION="$(sed -n 's/^version:[[:space:]]*\([0-9][^+[:space:]]*\).*/\1/p' "$ROOT/pubspec.yaml" | head -n 1)"
if [ -z "$VERSION" ]; then
  echo "无法从 $ROOT/pubspec.yaml 读取 version" >&2
  exit 1
fi
ASSET="md3music-linux-${VERSION}-x86_64.tar.gz"
bash "$ROOT/linux/fix_bundle_runtime.sh" "$BUNDLE"
# 不携带构建机的 libmpv 绝对符号链接，由启动器在目标机器运行时解析。
rm -f "$BUNDLE/lib/libmpv.so.1"
STAGE_ROOT="$ROOT/dist/.stage"
STAGE="$STAGE_ROOT/md3music-linux"
rm -rf "$STAGE_ROOT"
mkdir -p "$STAGE" "$ROOT/dist"
tar -C "$BUNDLE" --exclude='*/.fuse*' --exclude='.fuse*' -cf - . | tar -C "$STAGE" -xf -
# 分发二进制时随包附带许可证、免责声明和 Linux 使用说明（AGPL-3.0 合规）。
for doc in LICENSE DISCLAIMER.md README.md; do
  if [ ! -f "$ROOT/$doc" ]; then
    echo "找不到 $ROOT/$doc" >&2
    exit 1
  fi
  install -m 644 "$ROOT/$doc" "$STAGE/$doc"
done
tar -C "$STAGE_ROOT" -czf "$ROOT/dist/$ASSET" md3music-linux
(cd "$ROOT/dist" && sha256sum "$ASSET" > "$ASSET.sha256")
# 兼容此前文档与脚本使用的固定文件名（硬链接，不额外占空间）。
ln -f "$ROOT/dist/$ASSET" "$ROOT/dist/md3music-linux-x86_64.tar.gz"
rm -rf "$STAGE_ROOT"
ls -lh "$ROOT/dist/$ASSET" "$ROOT/dist/$ASSET.sha256"
