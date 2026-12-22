#!/usr/bin/env bash
# Install the Haiku theme's data parts (colours, Plasma style, icons, cursors,
# global theme) for this user and apply them, keeping the current panel layout.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="${KDESKBAR_BUILD:-$HERE/../build}/haiku-plasma-theme"
[ -d "$SRC" ] || { echo "Run theme/build-plugins.sh first (it fetches the upstream theme)."; exit 1; }
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
mkdir -p "$DATA/color-schemes" "$DATA/plasma/desktoptheme" "$DATA/plasma/look-and-feel" "$DATA/icons" "$DATA/aurorae/themes"
cp -f "$SRC/colors/HaikuR1.colors" "$DATA/color-schemes/"
for p in plasma/desktoptheme/haiku plasma/look-and-feel/org.haiku.desktop aurorae/themes/Haiku; do
    rm -rf "$DATA/$p"; cp -a "$SRC/$p" "$DATA/$(dirname "$p")/"
done
# icons: keep KDeskbar's extra icons (they are re-added by icons/install-icons.sh)
rm -rf "$DATA/icons/Haiku" "$DATA/icons/Haiku-Cursors"
cp -a "$SRC/icons/Haiku" "$DATA/icons/"
cp -a "$SRC/cursors/Haiku-Cursors" "$DATA/icons/"

plasma-apply-lookandfeel -a org.haiku.desktop || true
plasma-apply-colorscheme HaikuR1 >/dev/null || true
plasma-apply-desktoptheme haiku >/dev/null || true
plasma-apply-cursortheme Haiku-Cursors >/dev/null || true
kwriteconfig6 --file kdeglobals --group Icons --key Theme Haiku
if [ -e "$(qtpaths6 --plugin-dir 2>/dev/null || echo /usr/lib64/qt6/plugins)/styles/libhaikustyle.so" ]; then
    kwriteconfig6 --file kdeglobals --group KDE --key widgetStyle Haiku
fi
echo "Theme data installed."
