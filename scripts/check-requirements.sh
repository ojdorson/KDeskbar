#!/usr/bin/env bash
# Check that this system can run KDeskbar. Prints what's missing and how to get it.
#   scripts/check-requirements.sh [--build]   --build: also the tools to compile the theme parts
# Exit status: 0 ready, 1 something required is missing.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD=0; [ "${1:-}" = "--build" ] && BUILD=1
ok=1
bad() { printf '  \033[31mmissing\033[0m %s\n' "$*"; ok=0; }
warn() { printf '  \033[33mnote\033[0m    %s\n' "$*"; }
good() { printf '  ok      %s\n' "$*"; }
. "$HERE/distro.sh"

echo "KDeskbar requirements ($DISTRO_NAME)"
# Plasma 6 on Wayland
v=$(plasmashell --version 2>/dev/null | awk '{print $2}')
if [ -z "$v" ]; then bad "KDE Plasma 6 (plasmashell)"
else
    major=${v%%.*}; minor=$(echo "$v" | cut -d. -f2)
    if [ "$major" -lt 6 ]; then bad "Plasma 6 (this is Plasma $v)"
    elif [ "$minor" -lt 8 ]; then warn "Plasma $v: KDeskbar is made and tested on Plasma 6.8; older versions may not work"
    else good "Plasma $v"; fi
fi
[ "${XDG_SESSION_TYPE:-wayland}" = wayland ] && good "Wayland session" || warn "this is an ${XDG_SESSION_TYPE} session: KDeskbar needs Plasma on Wayland"

# the commands it uses
for c in busctl systemd-run systemctl kwriteconfig6 kreadconfig6 qtpaths6 python3 kioclient plasma-apply-lookandfeel; do
    command -v "$c" >/dev/null && good "$c" || bad "the $c command"
done
# the QML modules its widgets import
QML="$(qtpaths6 --query QT_INSTALL_QML 2>/dev/null)"
for m in org/kde/layershell:layer-shell-qt org/kde/pipewire:kpipewire org/kde/plasma/plasma5support:plasma5support \
         org/kde/taskmanager:plasma-workspace org/kde/plasma/private/mpris:plasma-workspace \
         org/kde/plasma/workspace/dbus:plasma-workspace org/kde/plasma/private/volume:plasma-pa \
         org/kde/plasma/private/kicker:plasma-workspace org/kde/milou:milou org/kde/kitemmodels:kitemmodels \
         org/kde/kcmutils:kcmutils QtQuick/Effects:qtdeclarative; do
    [ -n "$QML" ] && [ -e "$QML/${m%%:*}/qmldir" ] && good "QML ${m%%:*}" || bad "QML module ${m%%:*} (from ${m##*:})"
done
# optional
python3 -I -c 'from gi.repository import Gio' 2>/dev/null && good "Python GObject (progress on tabs)" \
    || warn "Python GObject missing: no download/copy progress on the tabs ($PKG_GI)"
{ command -v inputactions-client >/dev/null || ls "$(qtpaths6 --plugin-dir 2>/dev/null)"/kwin/effects/plugins/*inputactions* >/dev/null 2>&1; } \
    && good "InputActions (trackpad gestures)" \
    || warn "InputActions missing: no trackpad gestures (see the README)"

if [ "$BUILD" = 1 ]; then
    echo "To build the window decoration and application style:"
    for c in cmake c++ git; do command -v "$c" >/dev/null && good "$c" || bad "$c"; done
    for f in ECM KDecoration3 KF6CoreAddons Qt6Widgets; do
        found=""
        for d in /usr/lib64/cmake /usr/lib/cmake /usr/lib/x86_64-linux-gnu/cmake /usr/lib/aarch64-linux-gnu/cmake /usr/share/ECM/cmake; do
            ls "$d"/"$f"/*Config.cmake >/dev/null 2>&1 && found=1
            ls "$d"/*Config.cmake 2>/dev/null | grep -q "/${f}Config.cmake" && found=1
        done
        [ -n "$found" ] && good "$f (CMake)" || bad "$f development files"
    done
    [ "$ok" = 1 ] || echo "  Install them with:  $PKG_INSTALL $PKG_BUILD"
fi
[ "$ok" = 1 ] && echo "Ready." || echo "Not ready yet (see 'missing' above)."
[ "$ok" = 1 ]
