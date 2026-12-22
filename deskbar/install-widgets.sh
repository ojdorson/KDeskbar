#!/usr/bin/env bash
# Install the Deskbar widgets (FEDORA leaf-menu button, shelf with clock and
# CPU/memory meter) and regenerate the FEDORA logo.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids"
mkdir -p "$DEST"
for w in org.haiku.deskbarbutton org.haiku.deskbarshelf org.haiku.deskbarteams; do
    rm -rf "$DEST/$w"; cp -a "$HERE/plasmoids/$w" "$DEST/"
done
python3 -I "$HERE/art/mklogo.py" "$HERE/art/haiku-logo-white.svg" "$DEST/org.haiku.deskbarbutton/contents/images/fedora-button.svg"
echo "Widgets installed (restart plasmashell to load changes)."
