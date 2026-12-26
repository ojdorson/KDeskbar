#!/usr/bin/env bash
# Install KDeskbar's files. Used by install.sh (for one person, into ~/.local) and by the
# distribution packages (into /usr, under a staging DESTDIR). Changes no settings: that's
# kdeskbar-setup's job, run by each person.
#
#   scripts/install-files.sh [--prefix DIR] [--destdir DIR] [--theme-src DIR]
#                            [--plugin-dir DIR] [--no-plugins] [--manifest FILE]
#     --prefix      where it goes (default ~/.local)
#     --destdir     staging root for packaging (default none)
#     --theme-src   the upstream Haiku theme, built (default build/haiku-plasma-theme,
#                   as theme/build-plugins.sh leaves it)
#     --plugin-dir  Qt's plugin folder for the two compiled theme parts (default: qtpaths6's)
#     --no-plugins  leave the compiled parts out (install.sh installs them with sudo itself)
#     --manifest    write the list of installed files here (install.sh keeps it for uninstall.sh)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$HOME/.local"; DESTDIR=""; SRC="${KDESKBAR_BUILD:-$ROOT/build}/haiku-plasma-theme"
PLUGDIR=""; PLUGINS=1; MANIFEST=""
while [ $# -gt 0 ]; do
    case "$1" in
        --prefix) PREFIX="$2"; shift ;;
        --destdir) DESTDIR="$2"; shift ;;
        --theme-src) SRC="$2"; shift ;;
        --plugin-dir) PLUGDIR="$2"; shift ;;
        --no-plugins) PLUGINS=0 ;;
        --manifest) MANIFEST="$2"; shift ;;
        *) echo "install-files.sh: unknown option $1" >&2; exit 2 ;;
    esac
    shift
done
[ -d "$SRC/plasma" ] || { echo "No upstream theme at $SRC: run theme/build-plugins.sh first." >&2; exit 1; }
SHARE="$DESTDIR$PREFIX/share"
BIN="$DESTDIR$PREFIX/bin"
LIST=$(mktemp); trap 'rm -f "$LIST"' EXIT
put() {     # put SOURCE TARGET-DIR: copy a file or folder in, replacing what was there
    local name; name=$(basename "$1")
    mkdir -p "$2"; rm -rf "${2:?}/$name"; cp -a "$1" "$2/"
    echo "${2#"$DESTDIR"}/$name" >> "$LIST"
}

# the widgets, and the KWin script and effect
for w in "$ROOT"/plasmoids/*/; do put "${w%/}" "$SHARE/plasma/plasmoids"; done
put "$ROOT/kwin/kdeskbar-peek" "$SHARE/kwin/scripts"
put "$ROOT/kwin/kdeskbar-peek-nudge" "$SHARE/kwin/effects"

# the helpers, and the commands people run
H="$SHARE/kdeskbar"
mkdir -p "$H"; echo "${H#"$DESTDIR"}" >> "$LIST"
for f in apply-layout.sh deskbar-layout.js rail-layout.js save-settings.js kdeskbar-ctl kdeskbar-logo \
         kdeskbar-progress.py kdeskbar-progress.service kdeskbar-setup kdeskbar-wallpaper; do
    install -m "$( [ -x "$ROOT/deskbar/$f" ] && echo 755 || echo 644)" "$ROOT/deskbar/$f" "$H/$f"
done
install -m 644 "$ROOT/gestures/config.yaml" "$ROOT/gestures/inputactions-client.desktop" "$H/"
mkdir -p "$BIN"
for c in kdeskbar-setup kdeskbar-ctl; do
    ln -sf "../share/kdeskbar/$c" "$BIN/$c"; echo "${BIN#"$DESTDIR"}/$c" >> "$LIST"
done

# the Haiku theme's data: colors, Plasma style (plus KDeskbar's panel backgrounds), global
# theme, window theme for Aurorae, icons (plus KDeskbar's tray icons) and cursors
mkdir -p "$SHARE/color-schemes"
install -m 644 "$SRC/colors/HaikuR1.colors" "$SHARE/color-schemes/"; echo "${SHARE#"$DESTDIR"}/color-schemes/HaikuR1.colors" >> "$LIST"
put "$SRC/plasma/desktoptheme/haiku" "$SHARE/plasma/desktoptheme"
cp -a "$ROOT/theme/extra/." "$SHARE/plasma/desktoptheme/haiku/"
put "$SRC/plasma/look-and-feel/org.haiku.desktop" "$SHARE/plasma/look-and-feel"
put "$SRC/aurorae/themes/Haiku" "$SHARE/aurorae/themes"
put "$SRC/icons/Haiku" "$SHARE/icons"
put "$SRC/cursors/Haiku-Cursors" "$SHARE/icons"
python3 -I "$ROOT/icons/mkvol.py" "$SHARE/icons/Haiku/scalable/devices"
python3 -I "$ROOT/icons/mktray.py" "$SHARE/icons/Haiku/scalable/devices"

# the two compiled parts: the window decoration and the Qt application style
if [ "$PLUGINS" = 1 ]; then
    PLUGDIR="${PLUGDIR:-$(qtpaths6 --plugin-dir)}"
    for p in "build/deco/org.haiku.decoration.so:org.kde.kdecoration3" "build/style/libhaikustyle.so:styles"; do
        so="$SRC/${p%%:*}"; [ -f "$so" ] || { echo "Not built: $so (theme/build-plugins.sh)" >&2; exit 1; }
        install -Dm755 "$so" "$DESTDIR$PLUGDIR/${p##*:}/$(basename "$so")"
        echo "$PLUGDIR/${p##*:}/$(basename "$so")" >> "$LIST"
    done
fi
[ -n "$MANIFEST" ] && { mkdir -p "$(dirname "$MANIFEST")"; sort -u "$LIST" > "$MANIFEST"; }
echo "KDeskbar's files are in $DESTDIR$PREFIX."
