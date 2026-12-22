#!/usr/bin/env bash
# Desktop settings that go with the Haiku look.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
kw() { kwriteconfig6 "$@"; }
# Haiku window decoration: close on the left, minimise + zoom on the right
if [ -e "$(qtpaths6 --plugin-dir 2>/dev/null || echo /usr/lib64/qt6/plugins)/org.kde.kdecoration3/org.haiku.decoration.so" ]; then
    kw --file kwinrc --group org.kde.kdecoration2 --key library org.haiku.decoration
    kw --file kwinrc --group org.kde.kdecoration2 --key theme Haiku
fi
kw --file kwinrc --group org.kde.kdecoration2 --key ButtonsOnLeft X
kw --file kwinrc --group org.kde.kdecoration2 --key ButtonsOnRight IA
# Double-clicking the tab minimises (window shading was removed in KWin 6.8)
kw --file kwinrc --group Windows --key TitlebarDoubleClickCommand Minimize
dbus-send --session --type=method_call --dest=org.kde.KWin /KWin org.kde.KWin.reconfigure || true
# Don't start XWayland Video Bridge or KDE Connect at login (not used here)
mkdir -p "$HOME/.config/autostart"
cp -f "$HERE"/autostart/*.desktop "$HOME/.config/autostart/"
# Plugged in: never sleep (S3 sleep can only be woken by the power button);
# dim after 5 min, screen off after 10, any key brings it back. Battery unchanged.
kw --file powerdevilrc --group AC --group SuspendAndShutdown --key AutoSuspendAction 0
kw --file powerdevilrc --group AC --group Display --key DimDisplayIdleTimeoutSec 300
kw --file powerdevilrc --group AC --group Display --key TurnOffDisplayIdleTimeoutSec 600
kw --file powerdevilrc --group AC --group Display --key TurnOffDisplayWhenIdle true
dbus-send --session --type=method_call --dest=org.kde.Solid.PowerManagement /org/kde/Solid/PowerManagement org.kde.Solid.PowerManagement.refreshStatus || true
echo "Settings applied."
