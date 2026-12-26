// Plasma desktop script: print the General settings of every KDeskbar widget as JSON.
var types = ["io.github.ojdorson.kdeskbar.button", "io.github.ojdorson.kdeskbar.shelf", "io.github.ojdorson.kdeskbar.teams",
             "io.github.ojdorson.kdeskbar.media", "io.github.ojdorson.kdeskbar.tabrail", "org.kde.plasma.quicklaunch"];
var out = {};
panels().forEach(function (p) {
    if (!p.widgets("io.github.ojdorson.kdeskbar.button").length && !p.widgets("io.github.ojdorson.kdeskbar.tabrail").length) return;
    types.forEach(function (t) {
        p.widgets(t).forEach(function (w) {
            w.currentConfigGroup = ["General"];
            // the bottom Dock is a Tab Rail in dock mode: its settings are kept apart
            var key = (t === "io.github.ojdorson.kdeskbar.tabrail" && String(w.readConfig("dockMode")) === "true") ? t + "#dock" : t;
            var o = out[key] || {};
            w.configKeys.forEach(function (k) { o[k] = w.readConfig(k); });
            out[key] = o;
        });
    });
});
print(JSON.stringify(out));
