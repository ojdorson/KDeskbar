// Plasma desktop script: (re)create the Haiku-style Deskbar.
// Removes any existing Deskbar (a panel holding org.haiku.deskbarbutton) and,
// if asked, the stock bottom panel. Prints "panel=<id> tray=<id>".
var replaceStock = (typeof KDESKBAR_REPLACE_STOCK !== "undefined") && KDESKBAR_REPLACE_STOCK;
panels().forEach(function (p) {
    var isDeskbar = p.widgets("org.haiku.deskbarbutton").length > 0;
    if (isDeskbar || (replaceStock && p.location === "bottom")) p.remove();
});

var panel = new Panel("org.kde.panel");
panel.location = "right";
panel.height = Math.round(gridUnit * 11);           // Deskbar width
try { panel.alignment = "left"; } catch (e) {}       // "left" = top on a vertical panel
try { panel.lengthMode = "fit"; } catch (e) {}
try { panel.floating = false; } catch (e) {}
try { panel.hiding = "dodgewindows"; } catch (e) {}  // closest Plasma 6 has to Haiku auto-raise

panel.addWidget("org.haiku.deskbarbutton");
var tray = panel.addWidget("org.kde.plasma.systemtray");
panel.addWidget("org.haiku.deskbarshelf");

var ql = panel.addWidget("org.kde.plasma.quicklaunch");
ql.currentConfigGroup = ["General"];
ql.writeConfig("launcherUrls", [
    "file:///usr/share/applications/systemsettings.desktop",
    "file:///usr/share/applications/org.kde.dolphin.desktop",
    "file:///usr/share/applications/org.mozilla.firefox.desktop",
    "file:///usr/share/applications/org.kde.konsole.desktop"].join(","));
ql.writeConfig("maxSectionCount", "6");
ql.writeConfig("showLauncherNames", "false");
ql.writeConfig("enablePopup", "false");

var tasks = panel.addWidget("org.kde.plasma.taskmanager");
tasks.currentConfigGroup = ["General"];
tasks.writeConfig("launchers", "");
tasks.writeConfig("showOnlyCurrentDesktop", "false");
tasks.writeConfig("groupingStrategy", "1");          // group windows by app, like Haiku
tasks.writeConfig("groupPopups", "false");           // expand groups in place
tasks.writeConfig("onlyGroupWhenFull", "false");
tasks.writeConfig("maxStripes", "1");

print("panel=" + panel.id + " tray=" + tray.id);
