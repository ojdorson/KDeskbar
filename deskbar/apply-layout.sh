#!/usr/bin/env bash
# Switch KDeskbar layouts, keeping each layout's widget settings.
#   apply-layout.sh modern            the vertical Deskbar with the KDeskbar additions (media strip...)
#   apply-layout.sh classic           the vertical Deskbar as Haiku ships it
#   apply-layout.sh rail [bottom|top] the Tab Rail (bottom: full width; top: from the top-left
#                                     corner) plus the corner capsule
#   options (remembered):  --height N            the rail's thickness (22-64, default 30)
#                          --capsule tab|125|150 the capsule: window-tab height, or 125% / 150% of it
#                          --capsule-mode ontop|below|autoraise
#                                                bigger than tab height: stay on top, step aside
#                                                when a window overlaps it (Plasma 6 has no "windows
#                                                cover it"), or hide and come back at the top edge
#   apply-layout.sh --capsule ... / --capsule-mode ...   change only the capsule, no rebuild
#   apply-layout.sh                   show the current layout
# Settings are kept in ~/.config/kdeskbar/settings.json, one set per layout.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RC="$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
SHELLRC="$HOME/.config/plasmashellrc"
STATE="$HOME/.config/kdeskbar"
mkdir -p "$STATE"
CURRENT=$(cat "$STATE/layout" 2>/dev/null || echo modern)
# remembered options
RAIL_POS=bottom; RAIL_H=30; CAPSULE=tab; CAPSULE_MODE=ontop
DOCK_H=58; DOCK_HIDE=dodgewindows     # the Dock's, set from its own right-click menu
[ -f "$STATE/options" ] && . "$STATE/options"

LAYOUT=""
REPLACE_STOCK=false           # also remove Plasma's own panel (kdeskbar-setup, the first time)
QUICK=1                       # only capsule options given: adjust the live capsule
while [ $# -gt 0 ]; do
    case "$1" in
        modern|classic|rail) LAYOUT="$1"; QUICK=0 ;;
        bottom|top) RAIL_POS="$1"; QUICK=0 ;;
        --height) RAIL_H="$2"; shift; QUICK=0 ;;
        --capsule) CAPSULE="$2"; shift ;;
        --capsule-mode) CAPSULE_MODE="$2"; shift ;;
        --replace-stock) REPLACE_STOCK=true; QUICK=0 ;;
        *) echo "usage: $0 modern | classic | rail [bottom|top] [--height N] [--capsule tab|125|150] [--capsule-mode ontop|below|autoraise] [--replace-stock]"; exit 2 ;;
    esac
    shift
done
if [ -z "$LAYOUT" ] && [ "$QUICK" = 1 ] && [ "$CAPSULE$CAPSULE_MODE" = "$(. "$STATE/options" 2>/dev/null; echo "${CAPSULE:-tab}${CAPSULE_MODE:-ontop}")" ]; then
    echo "current layout: $CURRENT$( [ "$CURRENT" = rail ] && echo " ($RAIL_POS)")"; exit 0
fi
case "$CAPSULE" in tab|125|150) ;; *) echo "--capsule must be tab, 125 or 150"; exit 2 ;; esac
case "$CAPSULE_MODE" in ontop|below|autoraise) ;; *) echo "--capsule-mode must be ontop, below or autoraise"; exit 2 ;; esac
[ "$RAIL_H" -ge 22 ] && [ "$RAIL_H" -le 64 ] || { echo "--height must be 22-64"; exit 2; }
printf 'RAIL_POS=%s\nRAIL_H=%s\nCAPSULE=%s\nCAPSULE_MODE=%s\nDOCK_H=%s\nDOCK_HIDE=%s\n' "$RAIL_POS" "$RAIL_H" "$CAPSULE" "$CAPSULE_MODE" "$DOCK_H" "$DOCK_HIDE" > "$STATE/options"
LAYOUT="${LAYOUT:-$CURRENT}"
POS="$RAIL_POS"

# the capsule: as tall as a window tab (26 px), or up to 150% of it. At tab height it sits
# beside the window tabs and stays on top; taller, it can stay on top, go behind windows or autohide.
TAB_H=26
case "$CAPSULE" in tab) CAP_H=$TAB_H ;; 125) CAP_H=$(( TAB_H * 5 / 4 )) ;; 150) CAP_H=$(( TAB_H * 3 / 2 )) ;; esac
CAP_HIDING=windowsgobelow
if [ "$CAPSULE" != tab ]; then
    case "$CAPSULE_MODE" in ontop) CAP_HIDING=windowsgobelow ;; below) CAP_HIDING=dodgewindows ;; autoraise) CAP_HIDING=autohide ;; esac
fi

shell() {   # run a Plasma desktop script, print what it printed
    busctl --user --json=short call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell \
        evaluateScript s "$1" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["data"][0])'
}

if [ "$QUICK" = 1 ]; then
    [ "$LAYOUT" = rail ] || { echo "The capsule options apply to the Tab Rail layout (saved for next time)."; exit 0; }
    CAPID=$(shell "var id = ''; panels().forEach(function (p) {
        if (p.location === 'top' && p.widgets('io.github.ojdorson.kdeskbar.button').length) { p.height = $CAP_H; id = p.id; }
    }); print(id);")
    case "$CAP_HIDING" in windowsgobelow) VIS=3 ;; dodgewindows) VIS=2 ;; autohide) VIS=1 ;; *) VIS=0 ;; esac
    if [ -n "$CAPID" ] && [ "$(kreadconfig6 --file "$SHELLRC" --group PlasmaViews --group "Panel $CAPID" --key panelVisibility)" != "$VIS" ]; then
        systemctl --user stop plasma-plasmashell.service; sleep 1
        kwriteconfig6 --file "$SHELLRC" --group PlasmaViews --group "Panel $CAPID" --key panelVisibility $VIS
        systemctl --user start plasma-plasmashell.service
    fi
    echo "Capsule: $CAPSULE ($CAP_H px), $CAP_HIDING"
    exit 0
fi

cp -a "$RC" "$RC.kdeskbar-backup-$(date +%Y%m%d-%H%M%S)"

# 1. remember the current layout's widget settings
shell "$(cat "$HERE/save-settings.js")" > "$STATE/current.json"
SAVED=$(python3 -I - "$STATE/settings.json" "$STATE/current.json" "$CURRENT" "$LAYOUT" <<'EOF'
import json, os, sys
path, cur_path, cur, target = sys.argv[1:5]
allsets = json.load(open(path)) if os.path.exists(path) else {}
cur_set = json.load(open(cur_path))
if cur_set:
    allsets[cur] = cur_set
json.dump(allsets, open(path, "w"), indent=1)
saved = dict(allsets.get(target, {}))
# a layout used for the first time borrows what it can from the other one
other = {}
for name in ("modern", "classic", "rail"):
    if name != target:
        for t, v in allsets.get(name, {}).items():
            other.setdefault(t, v)
for t in ("io.github.ojdorson.kdeskbar.button", "io.github.ojdorson.kdeskbar.shelf"):
    if t not in saved and t in other:
        saved[t] = other[t]
if target == "rail" and "io.github.ojdorson.kdeskbar.tabrail" not in saved:
    urls = other.get("org.kde.plasma.quicklaunch", {}).get("launcherUrls")
    if isinstance(urls, str):
        urls = [u for u in urls.split(",") if u]
    if urls:
        saved["io.github.ojdorson.kdeskbar.tabrail"] = {"launcherUrls": urls}
if target == "classic" and "classic" not in allsets:
    # as Haiku ships it: no search in the leaf menu, just the clock and the CPU meter in the shelf
    saved["io.github.ojdorson.kdeskbar.button"] = dict(saved.get("io.github.ojdorson.kdeskbar.button", {}), showSearch="false")
    saved["io.github.ojdorson.kdeskbar.shelf"] = dict(saved.get("io.github.ojdorson.kdeskbar.shelf", {}), showWorkspaces="false")
if target == "modern" and "io.github.ojdorson.kdeskbar.shelf" in saved:
    saved["io.github.ojdorson.kdeskbar.shelf"] = dict(saved["io.github.ojdorson.kdeskbar.shelf"])
    saved["io.github.ojdorson.kdeskbar.shelf"].setdefault("showWorkspaces", "true")
if target != "rail" and "org.kde.plasma.quicklaunch" not in saved:
    urls = other.get("io.github.ojdorson.kdeskbar.tabrail", {}).get("launcherUrls")
    if isinstance(urls, list):          # Plasma hands lists back as one comma-joined string
        urls = ",".join(urls)
    if urls:
        saved["org.kde.plasma.quicklaunch"] = {"launcherUrls": urls}
print(json.dumps(saved))
EOF
)

# the first favorites: these apps, where they're installed (as packages or Flatpaks)
FAVORITES=$(python3 -I - <<'EOF'
import json, os
dirs = os.environ.get("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":")
dirs = [os.path.expanduser("~/.local/share"), "/var/lib/flatpak/exports/share",
        os.path.expanduser("~/.local/share/flatpak/exports/share")] + dirs
wanted = [["org.mozilla.firefox", "firefox"], ["org.kde.dolphin"], ["org.kde.konsole"], ["systemsettings"],
          ["org.kde.discover"], ["libreoffice-writer", "org.libreoffice.LibreOffice.writer"],
          ["org.kde.okular"], ["org.kde.elisa"]]
out = []
for names in wanted:
    for n in names:
        hit = next((os.path.join(d, "applications", n + ".desktop") for d in dirs
                    if os.path.isfile(os.path.join(d, "applications", n + ".desktop"))), None)
        if hit:
            out.append("file://" + hit); break
print(json.dumps(out))
EOF
)
PRE="var FAVORITES = $FAVORITES; var KDESKBAR_REPLACE_STOCK = $REPLACE_STOCK;"

# 2. build the new layout
if [ "$LAYOUT" = rail ]; then
    TOP=false; [ "$POS" = top ] && TOP=true
    out=$(shell "$PRE var SAVED = $SAVED; var RAIL_TOP = $TOP; var RAIL_H = $RAIL_H; var CAP_H = $CAP_H; var CAP_HIDING = '$CAP_HIDING'; var DOCK_H = $DOCK_H; var DOCK_HIDE = '$DOCK_HIDE'; $(cat "$HERE/rail-layout.js")")
    PANEL=$(echo "$out" | sed -n 's/.*capsule=\([0-9]*\).*/\1/p')
    RAIL=$(echo "$out" | sed -n 's/.*rail=\([0-9]*\).*/\1/p')
    DOCK=$(echo "$out" | sed -n 's/.*dock=\([0-9]*\).*/\1/p')
else
    CLASSIC=false; [ "$LAYOUT" = classic ] && CLASSIC=true
    out=$(shell "$PRE var SAVED = $SAVED; var CLASSIC = $CLASSIC; $(cat "$HERE/deskbar-layout.js")")
    PANEL=$(echo "$out" | sed -n 's/.*panel=\([0-9]*\).*/\1/p')
fi
TRAY=$(echo "$out" | sed -n 's/.*tray=\([0-9]*\).*/\1/p')
echo "$out"
[ -n "$PANEL" ] && [ -n "$TRAY" ] || { echo "Could not read panel/tray ids"; exit 1; }
echo "$LAYOUT" > "$STATE/layout"
sleep 2

# 3. tray: always show everything (no "<" arrow row), and only these entries
ITEMS="org.kde.plasma.clipboard,org.kde.plasma.notifications,org.kde.plasma.volume,org.kde.plasma.mediacontroller,org.kde.plasma.bluetooth,org.kde.plasma.networkmanagement,org.kde.plasma.brightness,org.kde.plasma.battery"
systemctl --user stop plasma-plasmashell.service; sleep 1
G=(--file "$RC" --group Containments --group "$PANEL" --group Applets --group "$TRAY" --group General)
kwriteconfig6 "${G[@]}" --key extraItems "$ITEMS"
kwriteconfig6 "${G[@]}" --key showAllItems true
# the Deskbar and the capsule are solid ("opaque" uses the style's solid/ panel); the rail is
# see-through ("translucent" uses its empty translucent/ panel); the capsule's visibility too,
# since Plasma's script can't set "windows go below" (0 always, 1 autohide, 2 dodge, 3 go below)
kwriteconfig6 --file "$SHELLRC" --group PlasmaViews --group "Panel $PANEL" --key panelOpacity 1
if [ -n "${RAIL:-}" ]; then
    kwriteconfig6 --file "$SHELLRC" --group PlasmaViews --group "Panel $RAIL" --key panelOpacity 2
    # the Dock draws its own shelf: see-through panel, dodging windows
    if [ -n "${DOCK:-}" ]; then
        kwriteconfig6 --file "$SHELLRC" --group PlasmaViews --group "Panel $DOCK" --key panelOpacity 2
        case "$DOCK_HIDE" in autohide) DV=1 ;; none) DV=0 ;; *) DV=2 ;; esac
        kwriteconfig6 --file "$SHELLRC" --group PlasmaViews --group "Panel $DOCK" --key panelVisibility $DV
    fi
    case "$CAP_HIDING" in windowsgobelow) VIS=3 ;; dodgewindows) VIS=2 ;; autohide) VIS=1 ;; *) VIS=0 ;; esac
    kwriteconfig6 --file "$SHELLRC" --group PlasmaViews --group "Panel $PANEL" --key panelVisibility $VIS
fi
systemctl --user start plasma-plasmashell.service

# 4. panel thickness only sticks once the panels exist: Deskbar = 11 grid units wide
sleep 4
shell 'panels().forEach(function (p) {
    if (p.widgets("io.github.ojdorson.kdeskbar.tabrail").length) p.height = ('"${DOCK:-0}"' && p.id == '"${DOCK:-0}"') ? '"$DOCK_H"' : '"$RAIL_H"';
    else if (p.widgets("io.github.ojdorson.kdeskbar.button").length) p.height = (p.location === "right") ? Math.round(gridUnit * 11) : '"$CAP_H"';
}); print("ok");' >/dev/null
echo "Layout: $LAYOUT$( [ "$LAYOUT" = rail ] && echo " ($POS)")"
