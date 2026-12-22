#!/usr/bin/env bash
# Create the Deskbar and apply its tray settings.
#   --replace-stock   also remove the stock bottom panel
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RC="$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
PRE=""; [ "${1:-}" = "--replace-stock" ] && PRE="var KDESKBAR_REPLACE_STOCK = true;"
cp -a "$RC" "$RC.kdeskbar-backup-$(date +%Y%m%d-%H%M%S)"

out=$(dbus-send --session --print-reply --dest=org.kde.plasmashell /PlasmaShell \
      org.kde.PlasmaShell.evaluateScript string:"$PRE$(cat "$HERE/deskbar-layout.js")" | sed -n 's/.*string "\(.*\)"/\1/p')
echo "$out"
PANEL=$(echo "$out" | sed -n 's/.*panel=\([0-9]*\).*/\1/p'); TRAY=$(echo "$out" | sed -n 's/.*tray=\([0-9]*\).*/\1/p')
[ -n "$PANEL" ] && [ -n "$TRAY" ] || { echo "Could not read panel/tray ids"; exit 1; }
sleep 2

# Tray: always show everything (no "<" arrow row), and only these entries.
ITEMS="org.kde.plasma.clipboard,org.kde.plasma.notifications,org.kde.plasma.volume,org.kde.plasma.mediacontroller,org.kde.plasma.bluetooth,org.kde.plasma.networkmanagement,org.kde.plasma.brightness,org.kde.plasma.battery"
systemctl --user stop plasma-plasmashell.service; sleep 1
G=(--file "$RC" --group Containments --group "$PANEL" --group Applets --group "$TRAY" --group General)
kwriteconfig6 "${G[@]}" --key extraItems "$ITEMS"
kwriteconfig6 "${G[@]}" --key showAllItems true
systemctl --user start plasma-plasmashell.service
echo "Deskbar applied."
