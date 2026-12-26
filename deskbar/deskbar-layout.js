// Plasma desktop script: (re)create the Haiku-style Deskbar.
// Removes any existing Deskbar (a panel holding io.github.ojdorson.kdeskbar.button) and,
// if asked, the stock bottom panel. Prints "panel=<id> tray=<id>".
// SAVED (settings per widget type, from apply-layout.sh) is applied over the defaults when defined.
var replaceStock = (typeof KDESKBAR_REPLACE_STOCK !== "undefined") && KDESKBAR_REPLACE_STOCK;
function applySaved(w) {
    if (typeof SAVED === "undefined" || !SAVED[w.type]) return;
    w.currentConfigGroup = ["General"];
    for (var k in SAVED[w.type]) w.writeConfig(k, SAVED[w.type][k]);
}
panels().forEach(function (p) {
    var isDeskbar = p.widgets("io.github.ojdorson.kdeskbar.button").length > 0 || p.widgets("io.github.ojdorson.kdeskbar.tabrail").length > 0;
    // Plasma's own panel (a task manager on any edge), when KDeskbar is set up the first time
    var stock = replaceStock && (p.widgets("org.kde.plasma.icontasks").length > 0 || p.widgets("org.kde.plasma.taskmanager").length > 0);
    if (isDeskbar || stock) p.remove();
});

var panel = new Panel("org.kde.panel");
panel.location = "right";
panel.height = Math.round(gridUnit * 11);           // Deskbar width
try { panel.alignment = "left"; } catch (e) {}       // "left" = top on a vertical panel
try { panel.lengthMode = "fit"; } catch (e) {}
try { panel.floating = false; } catch (e) {}
try { panel.hiding = "dodgewindows"; } catch (e) {}  // closest Plasma 6 has to Haiku auto-raise

applySaved(panel.addWidget("io.github.ojdorson.kdeskbar.button"));
var tray = panel.addWidget("org.kde.plasma.systemtray");
applySaved(panel.addWidget("io.github.ojdorson.kdeskbar.shelf"));

var ql = panel.addWidget("org.kde.plasma.quicklaunch");
ql.currentConfigGroup = ["General"];
// the first four favorites (FAVORITES from apply-layout.sh: the ones of its list that are installed)
ql.writeConfig("launcherUrls", ((typeof FAVORITES !== "undefined") ? FAVORITES : []).slice(0, 4).join(","));
ql.writeConfig("maxSectionCount", "6");
ql.writeConfig("showLauncherNames", "false");
ql.writeConfig("enablePopup", "false");
applySaved(ql);

// running apps and their windows (Haiku "teams"); style 0 = list, 1 = icons, 2 = tabs (Tab Rail)
var teams = panel.addWidget("io.github.ojdorson.kdeskbar.teams");
teams.currentConfigGroup = ["General"];
teams.writeConfig("style", "0");
teams.writeConfig("showWindows", "true");
teams.writeConfig("oneClick", "true");
applySaved(teams);

// the media strip: only takes space while something is playing or paused
if (!(typeof CLASSIC !== "undefined" && CLASSIC))
    applySaved(panel.addWidget("io.github.ojdorson.kdeskbar.media"));

print("panel=" + panel.id + " tray=" + tray.id);
