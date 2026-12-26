#!/usr/bin/env bash
# KDeskbar: a Haiku-style desktop for KDE Plasma 6, with a Tab Rail, a Dock, Mission Control
# and App Exposé. This installs it for you (into ~/.local) and turns it on.
#
#   ./install.sh [LAYOUT] [--keep-panels] [--no-theme]
#       LAYOUT: rail-top (default), rail-bottom, modern or classic: see kdeskbar-setup --help
#   ./install.sh --files-only     install, but don't change your desktop (run kdeskbar-setup later)
#
# The window decoration and the application style are compiled here and go into Qt's plugin
# folder, so that step asks for your password (sudo). Everything else stays in your home folder.
# Distribution packages (packaging/) install the same files system-wide.
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$PWD"
SETUP=1; ARGS=()
for a in "$@"; do
    case "$a" in
        --files-only) SETUP=0 ;;
        -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) ARGS+=("$a") ;;
    esac
done
say() { printf '\033[1m==> %s\033[0m\n' "$*"; }
. scripts/distro.sh

say "Checking this system"
if ! scripts/check-requirements.sh --build; then
    echo
    echo "Install what's missing, then run ./install.sh again. The build tools:"
    echo "  $PKG_INSTALL $PKG_BUILD"
    exit 1
fi

say "Building the window decoration and the application style"
theme/build-plugins.sh

say "Installing into ~/.local"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
MANIFEST="$DATA/kdeskbar/MANIFEST"
scripts/install-files.sh --prefix "$HOME/.local" --no-plugins --manifest "$ROOT/build/MANIFEST"

say "Installing the compiled parts into Qt's plugin folder (sudo)"
PLUG="$(qtpaths6 --plugin-dir)"
SRC="${KDESKBAR_BUILD:-$ROOT/build}/haiku-plasma-theme"
sudo install -Dm755 "$SRC/build/deco/org.haiku.decoration.so" "$PLUG/org.kde.kdecoration3/org.haiku.decoration.so"
sudo install -Dm755 "$SRC/build/style/libhaikustyle.so" "$PLUG/styles/libhaikustyle.so"
{ cat "$ROOT/build/MANIFEST"; echo "$PLUG/org.kde.kdecoration3/org.haiku.decoration.so"; echo "$PLUG/styles/libhaikustyle.so"; } \
    | sort -u > "$MANIFEST"
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) echo "   (~/.local/bin isn't on your PATH: run $HOME/.local/bin/kdeskbar-setup by its full name)";; esac

if [ "$SETUP" = 1 ]; then
    "$HOME/.local/bin/kdeskbar-setup" "${ARGS[@]}"
    echo
    echo "Log out and back in once, so every app picks up the Haiku style and window decoration."
else
    echo "Installed. Turn it on with: kdeskbar-setup"
fi
