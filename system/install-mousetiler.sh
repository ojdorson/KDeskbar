#!/usr/bin/env bash
# Install (or upgrade) the Mouse Tiler KWin script from its latest GitHub release and enable it.
set -euo pipefail
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
URL=$(curl -s https://api.github.com/repos/rxappdev/MouseTiler/releases/latest \
      | python3 -I -c 'import json,sys; print([a["browser_download_url"] for a in json.load(sys.stdin)["assets"] if a["name"].endswith(".kwinscript")][0])')
curl -sL -o "$TMP/mousetiler.kwinscript" "$URL"
kpackagetool6 --type=KWin/Script -u "$TMP/mousetiler.kwinscript" 2>/dev/null || kpackagetool6 --type=KWin/Script -i "$TMP/mousetiler.kwinscript"
kwriteconfig6 --file kwinrc --group Plugins --key mousetilerEnabled true
dbus-send --session --type=method_call --dest=org.kde.KWin /KWin org.kde.KWin.reconfigure
echo "Mouse Tiler installed from $URL"
