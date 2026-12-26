#!/usr/bin/env bash
# Personal settings from the machine KDeskbar was made on; not part of the normal setup.
#  - Plugged in: never sleep (that laptop's S3 sleep could only be woken by the power button);
#    dim after 5 min, screen off after 10. Battery settings unchanged.
#  - Don't start XWayland Video Bridge or KDE Connect at login.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
kw() { kwriteconfig6 "$@"; }
kw --file powerdevilrc --group AC --group SuspendAndShutdown --key AutoSuspendAction 0
kw --file powerdevilrc --group AC --group Display --key DimDisplayIdleTimeoutSec 300
kw --file powerdevilrc --group AC --group Display --key TurnOffDisplayIdleTimeoutSec 600
kw --file powerdevilrc --group AC --group Display --key TurnOffDisplayWhenIdle true
dbus-send --session --type=method_call --dest=org.kde.Solid.PowerManagement /org/kde/Solid/PowerManagement org.kde.Solid.PowerManagement.refreshStatus || true
mkdir -p "$HOME/.config/autostart"
cp -f "$HERE"/autostart/*.desktop "$HOME/.config/autostart/"
echo "Laptop settings applied."
