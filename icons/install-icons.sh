#!/usr/bin/env bash
# Draw KDeskbar's Haiku-style tray icons (volume, notifications, clipboard,
# Bluetooth, brightness/night light, Wi-Fi, battery) into the Haiku icon theme.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/icons/Haiku/scalable/devices"
[ -d "$(dirname "$DEST")" ] || { echo "Haiku icon theme not installed (run theme/install-theme-data.sh)."; exit 1; }
python3 -I "$HERE/mkvol.py"  "$DEST"
python3 -I "$HERE/mktray.py" "$DEST"
rm -f "$HOME/.cache/icon-cache.kcache"
command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q -f "$(dirname "$(dirname "$DEST")")" || true
echo "Tray icons installed."
