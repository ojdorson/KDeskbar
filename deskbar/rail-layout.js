// Plasma desktop script: the Tab Rail layout (Concept C).
//   capsule: top-right corner, window-tab height (up to 150%):
//            [media icon, rail on top only] [tray] [shelf] [round leaf button in the corner]
//   rail:    see-through, on the bottom edge, full width (RAIL_TOP false), or on the top edge from
//            the top-left corner, growing to the right (RAIL_TOP true):
//            [workspaces] [Quick Launch] [tabs...] [media tab, rail at the bottom only]
//   dock:    rail on top only: a macOS-style Dock centered on the bottom edge, [favorites | running]
// Expects RAIL_TOP, RAIL_H, CAP_H, CAP_HIDING and SAVED (settings per widget type) to be defined.
// Prints "capsule=<id> tray=<id> rail=<id> dock=<id>".
var top = (typeof RAIL_TOP !== "undefined") && RAIL_TOP;
var railH = (typeof RAIL_H !== "undefined") ? RAIL_H : 30;
var capH = (typeof CAP_H !== "undefined") ? CAP_H : 26;
var capHiding = (typeof CAP_HIDING !== "undefined") ? CAP_HIDING : "windowsgobelow";
var dockH = (typeof DOCK_H !== "undefined") ? DOCK_H : 58;
function applySaved(w, key) {
    key = key || w.type;
    if (typeof SAVED === "undefined" || !SAVED[key]) return;
    w.currentConfigGroup = ["General"];
    for (var k in SAVED[key]) w.writeConfig(k, SAVED[key][k]);
}
// the first favorites: FAVORITES from apply-layout.sh (the ones of its list that are installed)
var favorites = (typeof FAVORITES !== "undefined") ? FAVORITES : [];
var replaceStock = (typeof KDESKBAR_REPLACE_STOCK !== "undefined") && KDESKBAR_REPLACE_STOCK;
panels().forEach(function (p) {
    var ours = p.widgets("io.github.ojdorson.kdeskbar.button").length || p.widgets("io.github.ojdorson.kdeskbar.tabrail").length;
    // Plasma's own panel (a task manager on any edge), when KDeskbar is set up the first time
    var stock = replaceStock && (p.widgets("org.kde.plasma.icontasks").length || p.widgets("org.kde.plasma.taskmanager").length);
    if (ours || stock) p.remove();
});

var cap = new Panel("org.kde.panel");
cap.location = "top";
cap.height = capH;
try { cap.alignment = "right"; } catch (e) {}
try { cap.lengthMode = "fit"; } catch (e) {}
try { cap.floating = false; } catch (e) {}
try { cap.hiding = capHiding; } catch (e) {}      // "windowsgobelow" is written by apply-layout.sh
var media = null;
if (top) {                                              // the rail's corner is taken: media goes to the capsule
    media = cap.addWidget("io.github.ojdorson.kdeskbar.media");
    applySaved(media);
}
var tray = cap.addWidget("org.kde.plasma.systemtray");
var shelf = cap.addWidget("io.github.ojdorson.kdeskbar.shelf");
applySaved(shelf);
shelf.currentConfigGroup = ["General"];
shelf.writeConfig("showWorkspaces", "false");          // workspaces live at the left of the rail
applySaved(cap.addWidget("io.github.ojdorson.kdeskbar.button"));

var rail = new Panel("org.kde.panel");
rail.location = top ? "top" : "bottom";
rail.height = railH;
try { rail.alignment = "left"; } catch (e) {}
try { rail.lengthMode = top ? "fit" : "fill"; } catch (e) {}
try { rail.floating = false; } catch (e) {}
try { rail.hiding = "none"; } catch (e) {}
var tr = rail.addWidget("io.github.ojdorson.kdeskbar.tabrail");
tr.currentConfigGroup = ["General"];
tr.writeConfig("launcherUrls", favorites);
applySaved(tr);
tr.currentConfigGroup = ["General"];
tr.writeConfig("dockMode", "false");
if (!top) {
    media = rail.addWidget("io.github.ojdorson.kdeskbar.media");
    applySaved(media);
}
// bottom rail: the media tab; capsule: the pulsing icon or the live preview, as last chosen there
media.currentConfigGroup = ["General"];
media.writeConfig("style", top ? String(media.readConfig("capsuleStyle", 2) || 2) : "3");

var dock = null;
if (top) {
    dock = new Panel("org.kde.panel");
    dock.location = "bottom";
    dock.height = dockH;
    try { dock.alignment = "center"; } catch (e) {}
    try { dock.lengthMode = "fit"; } catch (e) {}
    try { dock.floating = false; } catch (e) {}
    // "dodgewindows" (steps aside when a window needs the room), "autohide" or "none"
    try { dock.hiding = (typeof DOCK_HIDE !== "undefined") ? DOCK_HIDE : "dodgewindows"; } catch (e) {}
    var dw = dock.addWidget("io.github.ojdorson.kdeskbar.tabrail");
    dw.currentConfigGroup = ["General"];
    dw.writeConfig("launcherUrls", favorites);
    applySaved(dw, "io.github.ojdorson.kdeskbar.tabrail#dock");
    dw.currentConfigGroup = ["General"];
    dw.writeConfig("dockMode", "true");
    // the Dock and the rail's Quick Launch share one favorites list: the rail's
    tr.currentConfigGroup = ["General"];
    var shared = String(tr.readConfig("launcherUrls") || "").split(",").filter(function (u) { return u; });
    if (shared.length) dw.writeConfig("launcherUrls", shared);
}
print("capsule=" + cap.id + " tray=" + tray.id + " rail=" + rail.id + (dock ? " dock=" + dock.id : ""));
