#!/usr/bin/env bash
# 把 MD3Music 注册到当前用户的应用程序菜单（写入 ~/.local/share，不需要 root）。
# 用法：在解压后的 bundle 目录里执行 ./install-desktop-entry.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="$HERE/md3music"
ICON="$HERE/data/md3music.png"
APPS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
ICON_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor"
# bundle 里的 md3music.png 是 512x512，按实际尺寸放进 hicolor 主题。
ICON_DIR="$ICON_ROOT/512x512/apps"
mkdir -p "$APPS_DIR" "$ICON_DIR"
cp -f "$ICON" "$ICON_DIR/md3music.png"
cat > "$APPS_DIR/md3music.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=MD3Music
Comment=MD3 Music 风格的音乐播放器（Linux 移植版）
Exec="$BIN"
Icon=md3music
Terminal=false
Categories=AudioVideo;Audio;Player;
StartupWMClass=com.md3music.md3music
DESKTOP
chmod 644 "$APPS_DIR/md3music.desktop"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
# 刷新 hicolor 主题根目录缓存（不是 512x512 子目录）；用户目录没有 index.theme
# 时该命令可能返回非零，图标仍会被桌面环境按目录扫描到，因此忽略失败。
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -t "$ICON_ROOT" >/dev/null 2>&1 || true
echo "已安装桌面入口：$APPS_DIR/md3music.desktop"
echo "图标：$ICON_DIR/md3music.png"
echo "卸载：删除这两个文件即可。"
