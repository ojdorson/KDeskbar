#!/usr/bin/env bash
# Take KDeskbar off again: turn it off for you (Breeze, Plasma's default panel), then remove
# the files install.sh put in ~/.local and, with sudo, the two compiled parts.
#   ./uninstall.sh            all of it
#   ./uninstall.sh --keep-on  remove the files only (if you've already switched away)
# (Installed from a distribution package? Run "kdeskbar-setup --remove", then remove the package.)
set -euo pipefail
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
MANIFEST="$DATA/kdeskbar/MANIFEST"
[ -f "$MANIFEST" ] || { echo "No KDeskbar installed by install.sh here ($MANIFEST)."; exit 1; }
if [ "${1:-}" != "--keep-on" ] && [ -x "$DATA/kdeskbar/kdeskbar-setup" ]; then
    "$DATA/kdeskbar/kdeskbar-setup" --remove
fi
root=()
while read -r f; do
    [ -n "$f" ] || continue
    case "$f" in
        "$HOME"/*) rm -rf "$f" ;;
        *) root+=("$f") ;;
    esac
done < "$MANIFEST"
[ ${#root[@]} -gt 0 ] && sudo rm -f "${root[@]}"
rm -rf "$DATA/kdeskbar"
rm -f "$HOME/.cache/icon-cache.kcache"
echo "KDeskbar is removed. Your settings are kept in ~/.config/kdeskbar (backups from each setup)."
