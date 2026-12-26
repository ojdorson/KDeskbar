#!/usr/bin/env bash
# Make the files for the KDE Store (store.kde.org), into dist/store/:
#   one .plasmoid per widget, kdeskbar-peek.kwinscript and kdeskbar-peek-nudge.kwineffect
# The Store installs widgets and KWin parts one at a time, without KDeskbar's helpers,
# layouts or theme, so each description should point to the full install (README).
# Notes per item: packaging/README.md.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/dist/store"
rm -rf "$OUT"; mkdir -p "$OUT"
zipit() { (cd "$1" && zip -q -r -X "$2" . -x '*/__pycache__/*'); echo "  $(basename "$2")"; }
command -v zip >/dev/null || { echo "needs zip"; exit 1; }
for w in "$ROOT"/plasmoids/*/; do
    id=$(basename "$w"); zipit "$w" "$OUT/${id#io.github.ojdorson.}.plasmoid"
done
zipit "$ROOT/kwin/kdeskbar-peek" "$OUT/kdeskbar-peek.kwinscript"
zipit "$ROOT/kwin/kdeskbar-peek-nudge" "$OUT/kdeskbar-peek-nudge.kwineffect"
echo "Store files are in $OUT"
