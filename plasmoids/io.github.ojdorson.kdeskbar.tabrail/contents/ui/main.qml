import QtQuick
import QtQuick.Layouts
import QtQml.Models
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import org.kde.kitemmodels as KItemModels
import org.kde.pipewire as PipeWire
import org.kde.layershell as LayerShell
import QtQuick.Window
import QtQuick.Effects
import org.kde.plasma.private.volume as PA
import org.kde.plasma.private.mpris as Mpris

// Concept C, the Tab Rail: [workspaces] [Dock: favorites | running apps] [one Haiku tab per window].
// No background: the tabs are drawn like the Haiku window decoration's own tabs.
// When the rail runs out of room, the apps with the most windows fold into one
// stacked tab each. Works on the bottom edge (full width) or the top edge
// (pinned top-left, growing to the right). Everything scales with the rail's height.
PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    readonly property bool atTop: Plasmoid.location === PlasmaCore.Types.TopEdge
    readonly property bool fillMode: !atTop                 // bottom: full width; top: grow as needed
    property int railH: 30                                  // the panel's thickness (set by the rail)
    readonly property int tabH: railH - 4
    readonly property int tabFont: Math.max(11, Math.round(tabH * 0.47))
    readonly property int tabIcon: Math.max(14, Math.round(tabH * 0.62))
    readonly property int tabPref: Math.round(railH * 6.2)
    readonly property int tabMin: Math.round(railH * 3.2)
    readonly property int gap: 3

    property var stacked: ({})          // appKey -> true when the app is folded into one stacked tab
    property var stackFront: ({})       // appKey -> index of the window at the front of its stack
    property int tabW: tabPref
    property int tabsWidth: 0           // width the tabs need (fit mode)
    // set by the full representation, whose ids the layout code can't see
    property Item appRep: null
    property Item tabsArea: null
    property Item lead: null

    // ---- Haiku decoration colors (as org.haiku.decoration paints its tabs) ----
    function tint(c, t) {           // < 1 lightens towards white, > 1 darkens
        const f = (v) => t < 1 ? 1 - (1 - v) * t : v * (2 - t);
        return Qt.rgba(f(c.r), f(c.g), f(c.b), 1);
    }
    readonly property color activeTab: "#ffcb00"
    readonly property color inactiveTab: "#e8e8e8"
    readonly property color hiddenTab: "#d2d2d2"
    readonly property color attentionTab: "#ff9a1f"

    TaskManager.VirtualDesktopInfo { id: vdi }
    TaskManager.ActivityInfo { id: activityInfo }

    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupApplications
        groupInline: false
        groupingWindowTasksThreshold: -1
        sortMode: TaskManager.TasksModel.SortManual
        separateLaunchers: true
        hideActivatedLaunchers: true
        launchInPlace: false
        filterHidden: false               // on Wayland "hidden" means minimized; those keep their tab
        filterByVirtualDesktop: true
        virtualDesktop: vdi.currentDesktop
        filterByActivity: true
        activity: activityInfo.currentActivity
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => disconnectSource(source)
        function run(cmd) { connectSource(cmd); }
    }
    function switchDesktop(n) {   // 1-based, as KWin counts
        exec.run("dbus-send --session --type=method_call --dest=org.kde.KWin /KWin org.kde.KWin.setCurrentDesktop int32:" + n);
    }

    // ---- shared actions ------------------------------------------------------
    function appIndex(row) { return tasks.makeModelIndex(row); }
    function windowIndex(row, child) { return child < 0 ? tasks.makeModelIndex(row) : tasks.makeModelIndex(row, child); }
    function activateOrMinimize(idx, isActive, isMinimized) {      // Haiku: clicking the front window hides it
        if (isActive && !isMinimized) tasks.requestToggleMinimized(idx);
        else tasks.requestActivate(idx);
    }
    function setFront(key, i) {
        if (root.stackFront[key] === i) return;
        const f = Object.assign({}, root.stackFront); f[key] = i; root.stackFront = f;
    }
    // a window picked from a preview, a pile or Exposé becomes its stack's front tab
    function frontFromPick(it) {
        const a = root.appRep ? root.appRep.itemAt(it.row) : null;
        if (a && it.child >= 0) setFront(a.appKey, it.child);
    }
    // every window an app row stands for: [{row, child, idx}]
    function windowsOf(row) {
        const n = tasks.data(appIndex(row), TaskManager.AbstractTasksModel.ChildCount) || 0;
        const isGroup = !!tasks.data(appIndex(row), TaskManager.AbstractTasksModel.IsGroupParent);
        const out = [];
        if (!isGroup) out.push({ row: row, child: -1, idx: appIndex(row) });
        else for (let c = 0; c < n; ++c) out.push({ row: row, child: c, idx: windowIndex(row, c) });
        return out;
    }
    function windowInfo(w) {
        const d = (role) => tasks.data(w.idx, role);
        const ids = d(TaskManager.AbstractTasksModel.WinIdList);
        return { row: w.row, child: w.child, idx: w.idx,
                 uuid: ids && ids.length ? String(ids[0]) : "",
                 title: d(Qt.DisplayRole) || "",
                 icon: d(Qt.DecorationRole),
                 minimized: !!d(TaskManager.AbstractTasksModel.IsMinimized),
                 active: !!d(TaskManager.AbstractTasksModel.IsActive),
                 pid: d(TaskManager.AbstractTasksModel.AppPid) || 0,
                 appName: d(TaskManager.AbstractTasksModel.AppName) || "",
                 launcher: String(d(TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon) || "") };
    }

    // ---- sound: which windows are playing, and pausing or muting them ---------
    PA.SinkInputModel { id: sinkInputs }
    property int audioRev: 0
    Instantiator {
        id: streams
        model: sinkInputs
        delegate: QtObject {
            required property var model
            readonly property int pid: Number(model.Client?.properties["application.process.id"] ?? 0)
            readonly property string name: String(model.Client?.properties["application.name"] ?? model.Name ?? "")
            readonly property bool corked: !!model.Corked
            readonly property bool muted: !!model.Muted
            readonly property var obj: model.PulseObject
            onCorkedChanged: root.audioRev++
            onMutedChanged: root.audioRev++
        }
        onObjectAdded: root.audioRev++
        onObjectRemoved: root.audioRev++
    }
    Mpris.Mpris2Model { id: mpris }
    property int playersRev: 0
    Instantiator {
        id: players
        model: mpris
        delegate: QtObject {
            required property var model
            readonly property var c: model.container
            readonly property int status: c ? c.playbackStatus : 0
            onStatusChanged: root.playersRev++
        }
        onObjectAdded: root.playersRev++
        onObjectRemoved: root.playersRev++
    }
    function sameApp(a, b) {
        a = String(a || "").toLowerCase(); b = String(b || "").toLowerCase();
        return a.length > 0 && b.length > 0 && (a === b || a.indexOf(b) >= 0 || b.indexOf(a) >= 0);
    }
    function launcherId(url) {          // "applications:org.mozilla.firefox.desktop" -> "org.mozilla.firefox"
        url = String(url || "");
        return url.substring(url.lastIndexOf("/") + 1).replace(/^applications:/, "").replace(/\.desktop$/, "");
    }
    function streamsFor(pid, appName) {
        const out = [];
        for (let i = 0; i < streams.count; ++i) {
            const s = streams.objectAt(i);
            if (s && ((pid > 0 && s.pid === pid) || sameApp(s.name, appName))) out.push(s);
        }
        return out;
    }
    function playerFor(pid, appName, launcher) {
        const id = launcherId(launcher);
        let byName = null;
        for (let i = 0; i < players.count; ++i) {
            const p = players.objectAt(i);
            const c = p ? p.c : null;
            if (!c) continue;
            if (pid > 0 && (c.instancePid === pid || c.kdePid === pid)) return c;
            if (!byName && (sameApp(c.desktopEntry, id) || sameApp(c.identity, appName))) byName = c;
        }
        return byName;
    }
    // {playing, muted, paused, player} for a window; rev arguments make bindings re-run
    function soundOf(pid, appName, launcher, rev1, rev2) {
        const ss = streamsFor(pid, appName);
        const player = playerFor(pid, appName, launcher);
        const playing = ss.some(s => !s.corked && !s.muted)
                        || (player !== null && player.playbackStatus === Mpris.PlaybackStatus.Playing && ss.length > 0);
        return { playing: playing,
                 muted: ss.length > 0 && ss.every(s => s.muted),
                 paused: player !== null && player.playbackStatus === Mpris.PlaybackStatus.Paused,
                 player: player };
    }
    // the speaker: pause what plays (or play what was paused); mute if there's nothing to pause
    function toggleSound(pid, appName, launcher) {
        const snd = soundOf(pid, appName, launcher, 0, 0);
        if (snd.player && snd.player.canControl) {
            if (snd.player.playbackStatus === Mpris.PlaybackStatus.Playing) snd.player.Pause();
            else snd.player.Play();
            return;
        }
        const ss = streamsFor(pid, appName);
        const mute = !ss.every(s => s.muted);
        ss.forEach(s => { if (s.obj) s.obj.muted = mute; });
    }
    Timer {     // MPRIS doesn't push positions: ask while something plays
        interval: 1000; repeat: true
        running: root.playersRev >= 0 && players.count > 0
        onTriggered: {
            for (let i = 0; i < players.count; ++i) {
                const p = players.objectAt(i);
                if (p && p.c && p.c.playbackStatus === Mpris.PlaybackStatus.Playing) p.c.updatePosition();
            }
        }
    }

    // ---- job progress (downloads, copies) reported with the Unity LauncherEntry API,
    // collected by the kdeskbar-progress helper into one small file
    property var progress: ({})         // desktop id -> 0..1
    P5Support.DataSource {
        id: progressFeed
        engine: "executable"
        interval: 1500
        connectedSources: ["cat \"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/kdeskbar/progress.json\" 2>/dev/null"]
        property string last: ""
        onNewData: (source, data) => {
            const out = data["stdout"] || "";
            if (out === last) return;
            last = out;
            try {
                const d = JSON.parse(out || "{}"), p = {};
                for (const k in d) if (d[k].visible) p[k.replace(/\.desktop$/, "")] = d[k].progress;
                root.progress = p;
            } catch (e) { root.progress = {}; }
        }
    }
    function progressOf(launcher) {
        const id = launcherId(launcher);
        if (!id) return -1;
        for (const k in root.progress) if (sameApp(k, id)) return root.progress[k];
        return -1;
    }

    // ---- menus: drawn like the leaf menu, Haiku style ---------------------------
    // items: [{text, icon, action, separator, header, enabled, bold}]
    readonly property int menuRowH: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 3
    readonly property int menuW: Kirigami.Units.gridUnit * 14
    function menuRowHeight(it) {
        return it.separator ? Kirigami.Units.smallSpacing * 2 + 1 : it.header ? Math.round(menuRowH * 0.8) : menuRowH;
    }
    PlasmaCore.Dialog {
        id: haikuMenu
        type: PlasmaCore.Dialog.PopupMenu
        backgroundHints: PlasmaCore.Dialog.NoBackground
        flags: Qt.WindowStaysOnTopHint
        hideOnWindowDeactivate: true
        location: Plasmoid.location
        visible: false
        property var items: []
        // show only once the rows exist: the window takes its size when it is shown
        function popup(item, list) {
            bigView.hideHover();
            visible = false;
            visualParent = item; items = list;
            menuShow.restart();
        }
        mainItem: Item {
            id: menuBody
            readonly property int shadow: 3
            // from the items, not the Column: a hidden window's Column lays nothing out,
            // and the window takes its size before it is shown
            readonly property int frameH: haikuMenu.items.reduce((h, it) => h + root.menuRowHeight(it), 0) + 2
            width: root.menuW + 2 + shadow
            height: frameH + shadow
            implicitWidth: width; implicitHeight: height
            Layout.minimumWidth: width; Layout.minimumHeight: height
            Layout.maximumHeight: height; Layout.preferredHeight: height
            focus: true
            Keys.onEscapePressed: haikuMenu.visible = false
            // drawn like the leaf menu: rounded, softly lit, a hard rounded shadow
            Rectangle { x: menuBody.shadow; y: menuBody.shadow; width: parent.width - menuBody.shadow; height: menuBody.frameH; radius: 6; color: "#000000"; opacity: 0.26 }
            Rectangle {
                width: parent.width - menuBody.shadow; height: menuBody.frameH; radius: 6; border.color: "#5e5e5e"
                gradient: Gradient { GradientStop { position: 0; color: "#ececec" } GradientStop { position: 1; color: "#dadada" } }
                Rectangle { x: 1; y: 1; width: parent.width - 2; height: parent.height - 2; radius: 5; color: "transparent"; border.color: "#ffffff"; opacity: 0.8 }
                Rectangle { x: 6; y: 1; width: parent.width - 12; height: 1; color: "#ffcb00"; opacity: 0.55 }
            }
            Column {
                id: menuCol
                x: 1; y: 1
                width: root.menuW
                Repeater {
                    model: haikuMenu.items
                    delegate: Item {
                        id: mr
                        required property var modelData
                        readonly property bool sep: !!modelData.separator
                        readonly property bool head: !!modelData.header
                        readonly property bool on: modelData.enabled !== false && !sep && !head
                        width: root.menuW
                        height: root.menuRowHeight(modelData)
                        Rectangle {
                            visible: mr.sep
                            anchors.verticalCenter: parent.verticalCenter
                            x: Kirigami.Units.smallSpacing; width: parent.width - 2 * x; height: 1
                            color: Kirigami.Theme.disabledTextColor; opacity: 0.6
                        }
                        Rectangle {
                            visible: mr.on && rowMouse.containsMouse
                            anchors.fill: parent
                            color: Kirigami.Theme.highlightColor; opacity: 0.35
                        }
                        RowLayout {
                            visible: !mr.sep
                            anchors { fill: parent; leftMargin: Kirigami.Units.smallSpacing * 2; rightMargin: Kirigami.Units.smallSpacing * 2 }
                            spacing: Kirigami.Units.smallSpacing * 2
                            Kirigami.Icon {
                                visible: !mr.head
                                source: mr.modelData.icon || ""
                                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                opacity: mr.on ? 1 : 0.45
                            }
                            PlasmaComponents.Label {
                                text: mr.modelData.text || ""
                                font.bold: !!mr.modelData.bold || mr.head
                                font.pixelSize: mr.head ? Math.round(Kirigami.Theme.defaultFont.pixelSize * 0.9) : -1
                                opacity: mr.on || mr.head ? (mr.head ? 0.7 : 1) : 0.45
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            enabled: mr.on
                            hoverEnabled: true
                            onClicked: { haikuMenu.visible = false; if (mr.modelData.action) mr.modelData.action(); }
                        }
                    }
                }
            }
        }
    }

    Timer { id: menuShow; interval: 30; onTriggered: { haikuMenu.visible = true; haikuMenu.requestActivate(); menuBody.forceActiveFocus(); } }

    // KWin's window view with just these windows, spread out over the screen (like Exposé)
    function appExpose(row) { mc.openApp(String(tasks.data(appIndex(row), TaskManager.AbstractTasksModel.AppId) || "")); }
    function hideAll(row) { windowsOf(row).forEach(w => { if (!windowInfo(w).minimized) tasks.requestToggleMinimized(w.idx); }); }
    function revealAll(row) {
        const ws = windowsOf(row);
        ws.forEach(w => { if (windowInfo(w).minimized) tasks.requestToggleMinimized(w.idx); });
        if (ws.length) tasks.requestActivate(ws[0].idx);
    }
    function closeAll(row) { windowsOf(row).forEach(w => tasks.requestClose(w.idx)); }

    // right-click on a tab or a stack
    // ---- the rail's own menu: right-click the workspaces icon or an empty part of the rail
    function railRun(args) { exec.run("systemd-run --user --collect --quiet " + helper("apply-layout.sh") + " rail " + args); }
    // KDeskbar's helper programs: beside the widgets (share/kdeskbar), or in the user's or the
    // system's data folder. A shell expression that names the program.
    readonly property string helperDir: String(Qt.resolvedUrl("../../../../../kdeskbar")).replace("file://", "")
    function helper(name) {
        return "\"$(for d in '" + helperDir + "' \"${XDG_DATA_HOME:-$HOME/.local/share}/kdeskbar\" /usr/local/share/kdeskbar /usr/share/kdeskbar; "
             + "do [ -x \"$d/" + name + "\" ] && { echo \"$d/" + name + "\"; break; }; done)\"";
    }
    // ---- the Dock's menu: right-click an empty part of its shelf
    // Size and visibility apply to the live panel at once and are remembered for the next layout.
    function dockPanel(js) {
        const sc = "panels().forEach(function(p){ p.widgets(\"io.github.ojdorson.kdeskbar.tabrail\").forEach(function(w){"
                 + " w.currentConfigGroup=[\"General\"]; if (String(w.readConfig(\"dockMode\")) === \"true\") { " + js + " } }); });";
        exec.run("busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s '" + sc + "'");
    }
    function rememberDock(key, value) {
        const f = "$HOME/.config/kdeskbar/options";
        exec.run("sh -c 'f=" + f + "; mkdir -p $(dirname $f); touch $f; grep -q ^" + key + "= $f && sed -i s/^" + key + "=.*/" + key + "=" + value + "/ $f || echo " + key + "=" + value + " >> $f'");
    }
    function openDockSettings(item) {
        const cfg = Plasmoid.configuration;
        const pick = (on) => on ? "dialog-ok-apply" : "";
        const L = [{ header: true, text: "Dock Size" }];
        [[48, "Small"], [58, "Standard"], [68, "Large"], [80, "Extra Large"]].forEach(h => {
            const on = Math.abs(root.railH - h[0]) <= 1;
            L.push({ text: h[1], icon: pick(on), bold: on, action: () => { dockPanel("p.height = " + h[0] + ";"); rememberDock("DOCK_H", h[0]); } });
        });
        L.push({ separator: true });
        L.push({ header: true, text: "Visibility" });
        [["none", "Always Visible"], ["dodgewindows", "Steps Aside for Windows"], ["autohide", "Hides, Returns at the Edge"]].forEach(v => {
            const on = (cfg.dockHide || "dodgewindows") === v[0];
            L.push({ text: v[1], icon: pick(on), bold: on, action: () => {
                cfg.dockHide = v[0]; dockPanel("p.hiding = \"" + v[0] + "\";"); rememberDock("DOCK_HIDE", v[0]); } });
        });
        L.push({ separator: true });
        L.push({ header: true, text: "Magnification" });
        [[1, "Off"], [1.6, "Subtle"], [2.1, "Standard"], [2.7, "Large"]].forEach(z => {
            const on = Math.abs(root.macMax - z[0]) < 0.05;
            L.push({ text: z[1], icon: pick(on), bold: on, action: () => cfg.dockZoom = z[0] });
        });
        L.push({ separator: true });
        L.push({ text: "Dock Settings\u2026", icon: "configure", action: () => Plasmoid.internalAction("configure").trigger() });
        haikuMenu.popup(item, L);
    }
    function openRailMenu(item) {
        const cfg = Plasmoid.configuration;
        const pos = root.atTop ? "top" : "bottom";
        const pick = (on) => on ? "dialog-ok-apply" : "";
        const L = [{ header: true, text: "Tab Rail" }];
        L.push({ text: "On the Top Edge", icon: pick(root.atTop), bold: root.atTop, action: () => railRun("top") });
        L.push({ text: "On the Bottom Edge", icon: pick(!root.atTop), bold: !root.atTop, action: () => railRun("bottom") });
        L.push({ separator: true });
        L.push({ header: true, text: "Height" });
        [[26, "Window-Tab Height"], [30, "Standard"], [36, "Large"], [44, "Extra Large"]].forEach(h => {
            const on = Math.abs(root.railH - h[0]) <= 1;
            L.push({ text: h[1] + " (" + h[0] + ")", icon: pick(on), bold: on, action: () => railRun(pos + " --height " + h[0]) });
        });
        L.push({ separator: true });
        L.push({ header: true, text: "Workspaces" });
        L.push({ text: "Show the Workspaces Icon", icon: pick(cfg.showWorkspaces), bold: cfg.showWorkspaces,
                 action: () => cfg.showWorkspaces = !cfg.showWorkspaces });
        [5, 8, 10].forEach(z => {
            const on = (cfg.workspaceZoom || 8) === z;
            L.push({ text: "Grows to " + z + "\u00d7", icon: pick(on), bold: on, enabled: cfg.showWorkspaces, action: () => cfg.workspaceZoom = z });
        });
        L.push({ separator: true });
        L.push({ header: true, text: "Tab Preview Delay" });
        [[300, "Short"], [550, "Standard"], [900, "Long"]].forEach(d => {
            const on = Math.abs((cfg.hoverDelay || 550) - d[0]) < 100;
            L.push({ text: d[1], icon: pick(on), bold: on, action: () => cfg.hoverDelay = d[0] });
        });
        L.push({ separator: true });
        L.push({ text: "Tab Rail Settings\u2026", icon: "configure", action: () => Plasmoid.internalAction("configure").trigger() });
        haikuMenu.popup(item, L);
    }
    function openTabMenu(item, row, child) {
        const ws = windowsOf(row);
        const app = tasks.data(appIndex(row), TaskManager.AbstractTasksModel.AppName) || "";
        const one = child >= 0 ? windowInfo({ row: row, child: child, idx: windowIndex(row, child) })
                               : windowInfo(ws[0] || { row: row, child: -1, idx: appIndex(row) });
        const L = [];
        L.push({ header: true, text: app });
        L.push({ text: "App Expos\u00e9", icon: "view-grid", action: () => root.appExpose(row) });
        if (ws.length > 1) {
            L.push({ text: "Hide All Windows", icon: "window-minimize", action: () => root.hideAll(row) });
            L.push({ text: "Reveal All Windows", icon: "window-restore", action: () => root.revealAll(row) });
            L.push({ text: "Close All Windows", icon: "window-close", action: () => root.closeAll(row) });
            L.push({ separator: true });
            ws.forEach(w => {
                const info = windowInfo(w);
                L.push({ text: info.title || "Window", icon: info.icon, bold: info.active,
                         action: () => { tasks.requestActivate(w.idx); root.frontFromPick(info); } });
            });
        }
        L.push({ separator: true });
        L.push({ header: true, text: ws.length > 1 ? "Front window" : "Window" });
        L.push({ text: one.minimized ? "Show" : "Hide", icon: one.minimized ? "window" : "window-minimize",
                 action: () => tasks.requestToggleMinimized(one.idx) });
        L.push({ text: "Zoom", icon: "window-maximize", action: () => tasks.requestToggleMaximized(one.idx) });
        for (let d = 0; d < vdi.numberOfDesktops; ++d) {
            const id = vdi.desktopIds[d];
            if (id === vdi.currentDesktop) continue;
            L.push({ text: "Move to " + (vdi.desktopNames[d] || ("Workspace " + (d + 1))), icon: "go-next",
                     action: () => tasks.requestVirtualDesktops(one.idx, [id]) });
        }
        L.push({ text: "Close", icon: "window-close", action: () => tasks.requestClose(one.idx) });
        L.push({ separator: true });
        L.push({ text: "New Window", icon: "window-new", action: () => tasks.requestNewInstance(appIndex(row)) });
        const url = String(tasks.data(appIndex(row), TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon) || "");
        if (url && !root.isFavorite(url)) L.push({ text: "Keep in Dock", icon: "list-add", action: () => root.addFavorite(url) });
        haikuMenu.popup(item, L);
    }

    // ---- fitting the tabs: stack the busiest apps first, then shrink ---------
    function relayout() {
        if (!root.appRep || !root.tabsArea) return;
        const apps = [];
        for (let i = 0; i < root.appRep.count; ++i) {
            const it = root.appRep.itemAt(i);
            if (it) apps.push({ key: it.appKey, n: it.multi ? Math.max(1, it.childCount) : 1 });
        }
        const per = root.tabPref + root.gap;
        let count = apps.reduce((s, a) => s + a.n, 0);
        const avail = root.fillMode ? root.tabsArea.width : root.maxTabsWidth();
        const st = {};
        const busy = apps.filter(a => a.n > 1).sort((a, b) => b.n - a.n);
        for (let i = 0; i < busy.length && count * per > avail; ++i) {
            st[busy[i].key] = true;
            count -= busy[i].n - 1;
        }
        root.stacked = st;
        root.tabW = Math.max(root.tabMin, Math.min(root.tabPref, Math.floor(avail / Math.max(1, count)) - root.gap));
        root.tabsWidth = count * (root.tabW + root.gap) + 8;
    }
    function maxTabsWidth() {
        const scr = Plasmoid.containment ? Plasmoid.containment.screenGeometry : null;
        const w = scr && scr.width > 0 ? scr.width : 1600;
        return Math.max(300, w - 460 - (root.lead ? root.lead.width : 0));   // leave the top-right corner to the capsule
    }
    Timer { id: relayoutTimer; interval: 0; onTriggered: root.relayout() }
    function scheduleRelayout() { relayoutTimer.restart(); }
    onRailHChanged: scheduleRelayout()

    // ---- the Dock: favorites | running apps ------------------------------------
    // Left of the divider, your favorites; right of it, apps that are running and aren't
    // favorites. Each side shows three, largest next to the divider, the third small and
    // half faded; scroll over a side to cycle through it. The icon under the pointer swells
    // out of the rail and wiggles. Right-click: keep in / remove from the Dock.
    TaskManager.TasksModel {
        id: launcherTasks
        launcherList: Plasmoid.configuration.launcherUrls
        separateLaunchers: true
        hideActivatedLaunchers: false
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterHidden: true
    }
    KItemModels.KSortFilterProxyModel {
        id: launchers
        sourceModel: launcherTasks
        // launchers only: not the startup task of an app being launched (a second icon, briefly)
        filterRowCallback: (row, parent) => {
            const ix = launcherTasks.index(row, 0, parent);
            return !!launcherTasks.data(ix, TaskManager.AbstractTasksModel.IsLauncher)
                && !launcherTasks.data(ix, TaskManager.AbstractTasksModel.IsStartup);
        }
    }
    // The favorites are the saved list itself, in its order. Plasma's launcher model only lends
    // icons and names (cached, since it reorders and folds launchers away as apps start).
    readonly property var favList: favorites()
    property var favCache: ({})
    function favInfo(url, rev) {
        const id = launcherId(url);
        for (let r = 0; r < launcherTasks.count; ++r) {
            const ix = launcherTasks.index(r, 0);
            if (launcherId(launcherTasks.data(ix, TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon)) !== id) continue;
            const info = { icon: launcherTasks.data(ix, Qt.DecorationRole),
                           name: launcherTasks.data(ix, TaskManager.AbstractTasksModel.AppName) || launcherTasks.data(ix, Qt.DisplayRole) || "",
                           row: launcherTasks.data(ix, TaskManager.AbstractTasksModel.IsLauncher) ? r : -1 };
            if (info.icon) { favCache[id] = { icon: info.icon, name: info.name }; return info; }
        }
        return Object.assign({ icon: "application-x-executable", name: id, row: -1 }, favCache[id] || {});
    }
    function launch(i) {
        const url = favList[i];
        if (!url) return;
        const info = favInfo(url, 0);
        if (info.row >= 0) launcherTasks.requestActivate(launcherTasks.index(info.row, 0));
        else exec.run("kioclient exec '" + String(url).replace(/'/g, "") + "'");
    }
    function launcherUrl(i) { return String(favList[i] || ""); }
    function favorites() {
        const l = Plasmoid.configuration.launcherUrls;
        return (typeof l === "string" ? l.split(",") : Array.from(l || [])).filter(u => u);
    }
    // the rail's Quick Launch and the Dock share one list: a change here is written to every
    // Tab Rail (the receivers only take it, so nothing echoes back)
    function setFavorites(L) {
        Plasmoid.configuration.launcherUrls = L;
        const list = "[" + L.map(u => "\"" + String(u).replace(/["'\\]/g, "") + "\"").join(",") + "]";
        const js = "panels().forEach(function(p){ p.widgets(\"io.github.ojdorson.kdeskbar.tabrail\").forEach(function(w){"
                 + " w.currentConfigGroup=[\"General\"]; w.writeConfig(\"launcherUrls\", " + list + "); }); });";
        exec.run("busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s '" + js + "'");
    }
    function isFavorite(url) { const id = launcherId(url); return favorites().some(u => launcherId(u) === id); }
    function addFavorite(url) {
        url = String(url);
        if (url.startsWith("/")) url = "file://" + url;
        if (!url.endsWith(".desktop") || isFavorite(url)) return;
        setFavorites(favorites().concat([url]));
    }
    function removeFavorite(url) {
        const id = launcherId(url);
        setFavorites(favorites().filter(u => launcherId(u) !== id));
    }

    // running apps that aren't favorites, as task rows; tasksRev re-runs anything reading the model
    property int tasksRev: 0
    Connections {
        target: tasks
        function onRowsInserted() { root.tasksRev++; }
        function onRowsRemoved() { root.tasksRev++; }
        function onModelReset() { root.tasksRev++; }
        function onRowsMoved() { root.tasksRev++; }
        function onDataChanged() { root.tasksRev++; }
    }
    Connections {
        target: launcherTasks
        function onRowsInserted() { root.tasksRev++; }
        function onRowsRemoved() { root.tasksRev++; }
        function onModelReset() { root.tasksRev++; }
    }
    readonly property var runningRows: {
        root.tasksRev; Plasmoid.configuration.launcherUrls;
        const out = [];
        for (let r = 0; r < tasks.count; ++r) {
            const ix = appIndex(r);
            if (tasks.data(ix, TaskManager.AbstractTasksModel.IsStartup)) continue;
            const url = String(tasks.data(ix, TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon) || "");
            if (!isFavorite(url)) out.push(r);
        }
        return out;
    }
    function runningRowFor(url, rev) {
        const id = launcherId(url);
        if (!id) return -1;
        for (let r = 0; r < tasks.count; ++r)
            if (launcherId(tasks.data(appIndex(r), TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon)) === id) return r;
        return -1;
    }
    // bring an app forward: its front window
    function activateApp(row) {
        const ws = windowsOf(row);
        if (!ws.length) return;
        // the most recently active window; with no record of that, the Tab Rail's front window
        let f = -1, last = null;
        for (let k = 0; k < ws.length; ++k) {
            const t = tasks.data(ws[k].idx, TaskManager.AbstractTasksModel.LastActivated);
            if (t && (!last || t > last)) { last = t; f = k; }
        }
        if (f < 0) {
            const a = root.appRep ? root.appRep.itemAt(row) : null;
            f = a && a.multi ? Math.min(a.front, ws.length - 1) : 0;
        }
        tasks.requestActivate(ws[f].idx);
    }

    // slot geometry, measured from the divider: 0 big, 1 medium, 2 small and half faded;
    // -1 and 3 are where icons fade in and out while a side cycles
    readonly property real dockBig: Math.round(railH * 0.86)
    readonly property real dockGap: Math.max(3, Math.round(railH * 0.12))
    readonly property var dockSizes: [dockBig * 0.3, dockBig, Math.round(dockBig * 0.7), Math.round(dockBig * 0.5), dockBig * 0.3]
    readonly property var dockOpacity: [0, 1, 1, 0.5, 0]
    readonly property var dockDist: {
        const sz = dockSizes, g = dockGap;
        const d0 = g + sz[1] / 2, d1 = d0 + sz[1] / 2 + g + sz[2] / 2, d2 = d1 + sz[2] / 2 + g + sz[3] / 2;
        return [g * 0.5, d0, d1, d2, d2 + sz[3] / 2 + g];
    }
    function slotLerp(arr, sl) {             // sl in [-1, 3]
        const t = Math.max(-1, Math.min(3, sl)) + 1, i = Math.floor(Math.min(3.999, t)), f = t - i;
        return arr[i] + (arr[Math.min(4, i + 1)] - arr[i]) * f;
    }
    function sideExtent(n) {                 // how far a side reaches from the divider
        const k = Math.min(n, 3);
        return k === 0 ? 0 : dockDist[k] + dockSizes[k] / 2 + dockGap * 0.5;
    }

    component DockSide: Item {
        id: side
        property bool running: false         // false: favorites, left of the divider
        readonly property int n: running ? (root.atTop ? 0 : root.runningRows.length) : root.favList.length
        // First Position: the big icon next to the divider
        function first() {
            let best = -1, bd = 1e9;
            for (let i = 0; i < n; ++i) { const d = Math.abs(slotOf(i)); if (d < bd) { bd = d; best = i; } }
            return best;
        }
        property real offset: 0
        Behavior on offset { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        // on the rail an icon pops out as it scrolls into first place, not under the pointer
        property bool hoverMag: false
        property string dragUrl: ""
        onOffsetChanged: if (!hoverMag) arrive.restart()      // fires once it has settled
        Timer {
            id: arrive; interval: 60
            onTriggered: {
                const i = side.first();
                if (i < 0) return;
                side.hot = i; root.magnify(side, i);
                if (!sideMouse.containsMouse) popDone.restart();     // scrolled from elsewhere: pop, then settle
            }
        }
        Timer { id: popDone; interval: 1100; onTriggered: { side.hot = -1; root.unmagnify(side); } }
        property real wheelAcc: 0
        property int hot: -1
        width: Math.ceil(root.sideExtent(n))
        height: root.railH
        function slotOf(i) { return n <= 3 ? i : ((((i - offset + 1) % n) + n) % n) - 1; }
        function centerOf(sl) { const d = root.slotLerp(root.dockDist, sl); return running ? d : width - d; }
        function itemAt(px) {
            let best = -1, bd = 1e9;
            for (let i = 0; i < n; ++i) {
                const sl = slotOf(i);
                if (sl < -0.5 || sl > 2.5) continue;
                const half = root.slotLerp(root.dockSizes, sl) / 2 + root.dockGap / 2;
                const dd = Math.abs(px - centerOf(sl));
                if (dd <= half && dd < bd) { bd = dd; best = i; }
            }
            return best;
        }
        // what an entry is: {icon, name, row (running task row or -1), url}
        function entry(i, rev) { return root.dockEntry(running, i, rev); }
        Repeater {
            model: side.n
            delegate: Item {
                id: di
                required property int index
                readonly property real sl: side.slotOf(index)
                readonly property var info: side.entry(index, root.tasksRev)
                readonly property real sz: root.slotLerp(root.dockSizes, sl)
                readonly property bool hot: side.hot === index
                width: sz; height: width
                x: side.centerOf(sl) - width / 2
                y: Math.round((root.railH - height) / 2)
                visible: sl > -1 && sl < 3
                opacity: root.slotLerp(root.dockOpacity, sl) * (root.magDrawn && root.magSide === side ? 0 : 1)   // the magnifier draws it
                Kirigami.Icon { anchors.fill: parent; source: di.info.icon }
                // running: a dot under it, green for a favorite, red for any other app
                Rectangle {
                    visible: di.info.row >= 0
                    width: 4; height: 4; radius: 2
                    color: side.running ? root.dotRunning : root.dotPinned
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: root.atTop ? parent.height + 1 : -5
                }
            }
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            id: sideMouse
            // the pointer anywhere over the side: First Position doubles, with its name
            function track(px) {
                if (!side.hoverMag) {
                    const i = side.first();
                    if (i < 0) return;
                    popDone.stop();
                    side.hot = i; root.magnify(side, i);
                    return;
                }
                side.hot = side.itemAt(px);
                if (side.hot >= 0) root.magnify(side, side.hot);
                else root.unmagnify(side);
            }
            // drag a favorite along the rail to reorder it: it takes the slot under the pointer
            property real pressX: 0
            property int pressSlot: 0
            property bool dragged: false
            onPressed: (m) => {
                dragged = false; pressX = m.x;
                const i = side.itemAt(m.x);
                pressSlot = i >= 0 ? Math.round(side.slotOf(i)) : -1;
                root.railDragUrl = "";
                if (!side.running && i >= 0 && m.button === Qt.LeftButton) side.dragUrl = side.entry(i, root.tasksRev).url;
                else side.dragUrl = "";
            }
            onReleased: { root.railDragUrl = ""; side.dragUrl = ""; if (dragged) Qt.callLater(() => dragged = false); }
            onPositionChanged: (m) => {
                track(m.x);
                if (!pressed || !side.dragUrl || pressSlot < 0) return;
                if (!dragged && Math.abs(m.x - pressX) < 8) return;
                dragged = true; root.railDragUrl = side.dragUrl;
                const slotW = (root.slotLerp(root.dockSizes, 0) + root.slotLerp(root.dockSizes, 1)) / 2 + root.dockGap;
                // favorites grow toward the divider (right): moving left is a higher slot
                const to = Math.max(0, Math.min(Math.min(2, side.n - 1), pressSlot + Math.round((pressX - m.x) / slotW)));
                if (to === pressSlot) return;
                for (let k = 0; k < side.n; ++k) {
                    if (Math.round(side.slotOf(k)) !== to) continue;
                    root.moveFavorite(side.dragUrl, root.favList[k]);
                    break;
                }
                pressX -= (to - pressSlot) * slotW; pressSlot = to;
            }
            onEntered: track(mouseX)
            onExited: { popDone.stop(); side.hot = -1; root.unmagnify(side); }
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            // a click anywhere over the side is for First Position
            onClicked: (m) => {
                if (dragged) return;
                const i = side.hoverMag ? side.itemAt(m.x) : side.first();
                if (i < 0) return;
                const e = side.entry(i, root.tasksRev);
                const expose = m.button === Qt.MiddleButton || (m.button === Qt.RightButton && (m.modifiers & Qt.ControlModifier));
                if (expose) { if (e.row >= 0) root.appExpose(e.row); return; }
                if (m.button === Qt.RightButton) { root.openDockMenu(side, i, e, side.running); return; }
                if (e.row >= 0) root.activateApp(e.row);
                else root.launch(i);
            }
            onWheel: (w) => {
                if (side.n <= 3) return;
                side.wheelAcc += (w.angleDelta.y !== 0 ? w.angleDelta.y : w.angleDelta.x);
                while (Math.abs(side.wheelAcc) >= 120) {
                    side.offset += side.wheelAcc > 0 ? -1 : 1;
                    side.wheelAcc -= side.wheelAcc > 0 ? 120 : -120;
                }
            }
        }
        DropArea {   // apps dropped on the favorites side are kept
            anchors.fill: parent
            enabled: !side.running
            onDropped: (ev) => { if (ev.hasUrls) ev.urls.forEach(u => root.addFavorite(u)); }
        }
    }
    function openDockMenu(item, i, e, running) {
        const L = [{ header: true, text: e.name }];
        if (e.row >= 0) {
            L.push({ text: "Show", icon: "window", action: () => root.activateApp(e.row) });
            L.push({ text: "App Expos\u00e9", icon: "view-grid", action: () => root.appExpose(e.row) });
            L.push({ text: "Hide All Windows", icon: "window-minimize", action: () => root.hideAll(e.row) });
            L.push({ text: "New Window", icon: "window-new", action: () => tasks.requestNewInstance(root.appIndex(e.row)) });
        } else {
            L.push({ text: "Open", icon: "media-playback-start", action: () => root.launch(i) });
        }
        L.push({ separator: true });
        if (running) L.push({ text: "Keep in Dock", icon: "list-add", enabled: !!e.url, action: () => root.addFavorite(e.url) });
        else L.push({ text: "Remove from Dock", icon: "list-remove", action: () => root.removeFavorite(e.url) });
        if (e.row >= 0) {
            L.push({ separator: true });
            L.push({ text: "Quit", icon: "application-exit", action: () => root.closeAll(e.row) });
        }
        L.push({ separator: true });
        if (root.dockMode) L.push({ text: "Dock Options\u2026", icon: "configure", action: () => root.openDockSettings(item) });
        else L.push({ text: "Tab Rail Options\u2026", icon: "configure", action: () => root.openRailMenu(item) });
        haikuMenu.popup(item, L);
    }


    // ---- the bottom Dock (dock mode): all favorites | all running apps -------------------
    // macOS-style: icons swell with the pointer's distance and the Dock spreads both ways. The
    // panel draws it at rest; while the pointer is over it, a click-through overlay draws it
    // grown, since a panel can't draw beyond its own strip.
    readonly property bool dockMode: !!Plasmoid.configuration.dockMode
    function dockEntry(running, i, rev) {
        if (running) {
            const r = root.runningRows[i];
            const ix = root.appIndex(r);
            return { icon: tasks.data(ix, Qt.DecorationRole), name: tasks.data(ix, TaskManager.AbstractTasksModel.AppName) || tasks.data(ix, Qt.DisplayRole) || "",
                     row: r, url: String(tasks.data(ix, TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon) || ""),
                     active: !!tasks.data(ix, TaskManager.AbstractTasksModel.IsActive) };
        }
        const url = root.launcherUrl(i);
        const r = root.runningRowFor(url, rev);
        const f = root.favInfo(url, rev);
        return { icon: f.icon, name: f.name,
                 row: r, url: url, active: r >= 0 && !!tasks.data(root.appIndex(r), TaskManager.AbstractTasksModel.IsActive) };
    }
    readonly property var macList: {
        root.tasksRev;
        const L = [{ leaf: true, i: -1, e: { icon: root.leafLogo, name: "Applications", row: -1, url: "" } }, { div: true }];
        for (let i = 0; i < favList.length; ++i) L.push({ fav: true, i: i, e: dockEntry(false, i, root.tasksRev) });
        if (runningRows.length) L.push({ div: true });
        for (let j = 0; j < runningRows.length; ++j) L.push({ fav: false, i: j, e: dockEntry(true, j, root.tasksRev) });
        return L;
    }
    readonly property real macB: Math.round(railH * 0.66)          // icon size at rest
    // the leaf button, pinned at the Dock's left end; it opens the real leaf menu, just above
    // the Dock's menu button wears the distribution's logo, as the Deskbar's button does
    property string leafLogo: "start-here-kde"
    P5Support.DataSource {
        id: logoSource
        engine: "executable"
        connectedSources: []
        onNewData: (src, data) => {
            disconnectSource(src);
            try { const o = JSON.parse(String(data.stdout || "{}")); if (o.icon) root.leafLogo = o.icon; } catch (e) { }
        }
        Component.onCompleted: connectSource(root.helper("kdeskbar-logo"))
    }
    function openLeafMenu(gx, gy, which) {      // screen coordinates: the menu's left edge and its bottom
        const js = "panels().forEach(function(p){ p.widgets(\"io.github.ojdorson.kdeskbar.button\").forEach(function(w){"
                 + " w.currentConfigGroup=[\"General\"]; w.writeConfig(\"openRequest\", \"" + Math.round(gx) + "," + Math.round(gy) + "," + Date.now() + "," + (which || "menu") + "\"); }); });";
        exec.run("busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s '" + js + "'");
    }
    // drag a favorite along the Dock to reorder it
    property string macDragUrl: ""
    function moveFavorite(url, toUrl) {
        const L = favorites();
        const from = L.findIndex(u => launcherId(u) === launcherId(url));
        const to = L.findIndex(u => launcherId(u) === launcherId(toUrl));
        if (from < 0 || to < 0 || from === to) return;
        const [u] = L.splice(from, 1);
        L.splice(to, 0, u);
        setFavorites(L);
    }
    readonly property real macGap: Math.max(4, Math.round(railH * 0.1))
    readonly property real macMax: Math.max(1, Plasmoid.configuration.dockZoom || 2.1)   // the icon under the pointer
    readonly property real macShelfH: macB + macGap * 2 + 4
    property real macMouse: -1
    Behavior on macMouse { enabled: root.macAmt > 0.99; NumberAnimation { duration: 70; easing.type: Easing.OutQuad } }
    property bool macHover: false
    property bool macDrawn: false
    property real macAmt: macHover ? 1 : 0
    Behavior on macAmt { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
    property real macOriginX: 0
    property string macBounce: ""          // the launching app's url: it bounces wherever it sits
    property real macBounceY: 0
    function macSlot(it) { return it.div ? macGap * 2 + 3 : macB + macGap; }
    function macLayout(mouse, amt) {
        const R = (macB + macGap) * 2.7;
        const out = [];
        let rest = macGap, grown = 0;
        for (const it of macList) {
            const w = macSlot(it), c = rest + w / 2;
            let s = 1;
            if (mouse >= 0 && !it.div && amt > 0) {
                const d = Math.abs(mouse - c);
                if (d < R) s = 1 + (macMax - 1) * amt * (Math.cos(Math.PI * d / R) + 1) / 2;
            }
            out.push({ w: w * s, s: s, it: it });
            rest += w; grown += w * s;
        }
        const w0 = rest + macGap, w1 = grown + macGap * 2;
        let gx = macGap - (w1 - w0) / 2;
        for (const o of out) { o.x = gx; gx += o.w; }
        return { items: out, left: -(w1 - w0) / 2, width: w1, width0: w0 };
    }
    function macHit(px) {
        const lay = macLayout(macHover ? macMouse : -1, macAmt);
        for (let k = 0; k < lay.items.length; ++k) {
            const o = lay.items[k];
            if (!o.it.div && px >= o.x && px < o.x + o.w) return k;
        }
        return -1;
    }
    SequentialAnimation {
        id: macBounceAnim
        loops: 2
        NumberAnimation { target: root; property: "macBounceY"; to: root.macB * 0.45; duration: 220; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "macBounceY"; to: 0; duration: 260; easing.type: Easing.OutBounce }
        onFinished: root.macBounce = ""
    }
    // the shelf: Haiku gray, raised, with a soft rounded corner
    component MacShelf: Rectangle {
        radius: 7
        border.color: "#7c7c7c"
        gradient: Gradient {
            GradientStop { position: 0; color: "#f2f2f2" }
            GradientStop { position: 0.5; color: "#dcdcdc" }
            GradientStop { position: 1; color: "#c4c4c4" }
        }
        Rectangle { x: 6; y: 1; width: parent.width - 12; height: 1; color: "#ffffff"; opacity: 0.9 }
        Rectangle {   // a hard Haiku shadow under it
            z: -1; x: 3; y: 3; width: parent.width; height: parent.height; radius: parent.radius
            color: "#000000"; opacity: 0.25
        }
    }
    // one layout drawn: by the panel at rest (mouse -1) or by the overlay grown
    component MacIcons: Item {
        id: mi
        property var lay
        property real iconBottom: 0
        MacShelf {
            x: mi.lay.left; width: mi.lay.width
            y: mi.iconBottom - root.macB - root.macGap - 2; height: root.macShelfH
        }
        Repeater {
            model: mi.lay.items.length
            delegate: Item {
                id: mic
                required property int index
                readonly property var o: mi.lay.items[index]
                x: o.x; width: o.w
                Rectangle {      // a divider: a groove, dark then light
                    visible: !!mic.o.it.div
                    x: mic.o.w / 2 - 1.5; width: 2; color: "#5a5a5a"
                    y: mi.iconBottom - root.macB * 1.05; height: root.macB * 1.15
                    Rectangle { x: 2; width: 1; height: parent.height; color: "#ffffff" }
                }
                Rectangle {      // the leaf button's disc
                    visible: !!mic.o.it.leaf
                    readonly property real full: Math.round(root.macB * root.macMax)
                    width: full; height: full; radius: full / 2
                    x: (mic.o.w - full) / 2; y: mi.iconBottom - full
                    transformOrigin: Item.Bottom
                    scale: mic.o.s / root.macMax
                    border.color: "#6a6a6a"; border.width: 2
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#fafafa" }
                        GradientStop { position: 1; color: "#bdbdbd" }
                    }
                }
                Kirigami.Icon {
                    // drawn once at full size and scaled: resizing an icon redraws it every frame
                    visible: !mic.o.it.div
                    readonly property bool lifted: !!mic.o.it.fav && root.macDragUrl !== "" && mic.o.it.e.url === root.macDragUrl
                    opacity: lifted ? 0.75 : 1
                    readonly property real full: Math.round(root.macB * root.macMax)
                    width: full; height: full
                    x: (mic.o.w - full) / 2
                    y: mi.iconBottom - full - (mic.o.it.e && root.macBounce !== "" && mic.o.it.e.url === root.macBounce ? root.macBounceY : 0)
                       - (mic.o.it.leaf ? root.macB * mic.o.s * 0.17 : 0)      // centered on its disc
                    transformOrigin: Item.Bottom
                    scale: mic.o.s / root.macMax * (mic.o.it.leaf ? 0.66 : 1) * (lifted ? 1.12 : 1)
                    smooth: true
                    source: mic.o.it.e ? mic.o.it.e.icon : ""
                }
                Rectangle {      // running: a dot under it
                    visible: !mic.o.it.div && mic.o.it.e && mic.o.it.e.row >= 0
                    width: 5; height: 5; radius: 2.5
                    color: mic.o.it.fav ? root.dotPinned : root.dotRunning
                    x: mic.o.w / 2 - 2.5; y: mi.iconBottom + Math.max(1, root.macGap / 2 - 2)
                }
                Rectangle {      // the name, over the biggest
                    readonly property bool biggest: mi.lay.items.every(q => q.s <= mic.o.s + 0.001) && mic.o.s > 1.6
                    visible: biggest && !mic.o.it.div
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: mi.iconBottom - root.macB * mic.o.s - height - 6
                    width: macLabel.implicitWidth + 14; height: macLabel.implicitHeight + 6; radius: 4
                    color: "#ffffc8"; border.color: "#555555"
                    Text { id: macLabel; anchors.centerIn: parent; text: mic.o.it.e ? mic.o.it.e.name : ""; font.pixelSize: 12; color: "#1e1e1e" }
                }
            }
        }
    }
    component MacDock: Item {
        id: md
        width: Math.ceil(root.macLayout(-1, 0).width0)
        height: root.railH
        readonly property real iconBottom: height - root.macGap - 4
        MacIcons {
            anchors.fill: parent
            lay: root.macLayout(-1, 0)
            iconBottom: md.iconBottom
            // the panel hands over only once the overlay has drawn: no blank frame between them
            opacity: root.macDrawn && (root.macAmt > 0 || root.macBounce !== "") ? 0 : 1
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onEntered: { root.macOriginX = md.mapToGlobal(0, 0).x - Screen.virtualX; root.macMouse = mouseX; root.macHover = true; }
            property int pressK: -1
            property real pressX: 0
            property bool dragged: false
            onPressed: (m) => {
                dragged = false; pressX = m.x;
                const k = root.macHit(m.x);
                pressK = (k >= 0 && root.macList[k].fav && m.button === Qt.LeftButton) ? k : -1;
            }
            onPositionChanged: (m) => {
                root.macMouse = m.x;
                if (!pressed || pressK < 0) return;
                if (!dragged && Math.abs(m.x - pressX) < 8) return;
                if (!dragged) { dragged = true; root.macHover = false; root.macDragUrl = root.macList[pressK].e.url; }
                // over another favorite: take its place
                const lay = root.macLayout(-1, 0);
                for (let k = 0; k < lay.items.length; ++k) {
                    const o = lay.items[k];
                    if (o.it.fav && m.x >= o.x && m.x < o.x + o.w && o.it.e.url !== root.macDragUrl) {
                        root.moveFavorite(root.macDragUrl, o.it.e.url);
                        break;
                    }
                }
            }
            onReleased: if (dragged) { root.macDragUrl = ""; Qt.callLater(() => dragged = false); }
            onExited: root.macHover = false
            onClicked: (m) => {
                if (dragged) return;
                const k = root.macHit(m.x);
                if (k < 0 || root.macList[k].div) {      // the shelf between icons
                    if (m.button === Qt.RightButton) { root.macHover = false; root.openDockSettings(md); }
                    return;
                }
                const it = root.macList[k];
                const e = it.e;
                if (it.leaf) {      // left-click: the leaf menu; right- or middle-click: Deskbar Layout
                    const lay = root.macLayout(-1, 0);
                    const g = md.mapToGlobal(lay.items[k].x, md.iconBottom - root.macB - root.macGap - 2);
                    root.macHover = false;
                    root.openLeafMenu(g.x - Screen.virtualX, g.y - Screen.virtualY - 2, m.button === Qt.LeftButton ? "menu" : "layout");
                    return;
                }
                const expose = m.button === Qt.MiddleButton || (m.button === Qt.RightButton && (m.modifiers & Qt.ControlModifier));
                if (expose) { if (e.row >= 0) root.appExpose(e.row); return; }
                if (m.button === Qt.RightButton) { root.openDockMenu(md, it.i, e, !it.fav); return; }
                root.macHover = false;     // settle: the app's window may make the Dock step aside
                if (e.row >= 0) root.activateApp(e.row);
                else { root.launch(it.i); root.macBounce = e.url; macBounceAnim.restart(); }
            }
        }
        DropArea {
            anchors.fill: parent
            onDropped: (ev) => { if (ev.hasUrls) ev.urls.forEach(u => root.addFavorite(u)); }
        }
    }
    Window {
        id: macWin
        flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
        color: "transparent"
        width: Screen.width
        height: Math.round(root.railH + root.macB * (root.macMax - 1) + 50)
        // mapped only while needed: always there, it kept the Dock from stepping aside
        visible: root.dockMode && (root.macHover || root.macAmt > 0 || root.macBounce !== "")
        onFrameSwapped: root.macDrawn = visible
        onVisibleChanged: if (!visible) root.macDrawn = false
        LayerShell.Window.scope: "kdeskbar-dock"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        MacIcons {
            visible: root.macAmt > 0 || root.macBounce !== ""     // a launch bounces above the panel
            x: root.macOriginX; y: 0
            width: 10; height: macWin.height
            lay: root.macLayout(root.macMouse, root.macAmt)
            iconBottom: macWin.height - root.macGap - 4
        }
    }

    // ---- the magnifier: a see-through, click-through window along the rail's edge -----
    // (the rail starts at the screen's left edge in both positions, so rail coordinates
    // are screen coordinates)
    property Item railItem: null
    property string railDragUrl: ""        // the favorite being dragged along the rail
    property Item magSide: null
    property bool magOn: false
    property real magAmt: magOn ? 1 : 0
    Behavior on magAmt { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    property real magOriginX: 0
    property bool magDrawn: false
    function magnify(sideItem, i) {
        unmagTimer.stop();
        magSide = sideItem;
        magOriginX = sideItem.mapToItem(root.railItem, 0, 0).x;
        magOn = true;
    }
    function unmagnify(sideItem) { if (magSide === sideItem) unmagTimer.restart(); }
    Timer { id: unmagTimer; interval: 60; onTriggered: root.magOn = false }
    // First Position doubles; the icons beside it swell a little as they pass through it
    function magGrow(sl) { return 1 + root.magAmt * Math.max(0, 1 - Math.abs(sl)); }
    // the dots: green under a running favorite, red under a running app that isn't one
    readonly property color dotPinned: "#2fa84f"
    readonly property color dotRunning: "#d33a2c"
    Window {
        id: magWin
        flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
        color: "transparent"
        width: Screen.width
        height: Math.round(root.railH + root.dockBig + 44)
        visible: root.magAmt > 0 && root.railItem !== null && root.magSide !== null
        onFrameSwapped: root.magDrawn = visible
        onVisibleChanged: if (!visible) root.magDrawn = false
        LayerShell.Window.scope: "kdeskbar-dock-magnifier"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: (root.atTop ? LayerShell.Window.AnchorTop : LayerShell.Window.AnchorBottom)
                                   | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        Repeater {
            model: root.magSide ? root.magSide.n : 0
            delegate: Item {
                id: mg
                required property int index
                readonly property real sl: root.magSide ? root.magSide.slotOf(index) : 9
                readonly property var info: root.magSide ? root.magSide.entry(index, root.tasksRev) : ({})
                readonly property real base: root.slotLerp(root.dockSizes, sl)
                readonly property real sz: base * root.magGrow(sl)
                readonly property real full: root.dockBig * 2
                readonly property bool lifted: root.railDragUrl !== "" && info.url === root.railDragUrl
                visible: sl > -1 && sl < 3
                width: full; height: full
                x: root.magOriginX + (root.magSide ? root.magSide.centerOf(sl) : 0) - full / 2
                // where the rail draws it, growing away from the screen edge
                y: root.atTop ? Math.round((root.railH - base) / 2) : magWin.height - Math.round((root.railH - base) / 2) - full
                Kirigami.Icon {
                    anchors.fill: parent
                    source: mg.info.icon
                    transformOrigin: root.atTop ? Item.Top : Item.Bottom
                    scale: mg.sz / mg.full * (mg.lifted ? 1.1 : 1)
                    opacity: root.slotLerp(root.dockOpacity, mg.sl) * (mg.lifted ? 0.75 : 1)
                    smooth: true
                }
                Rectangle {
                    visible: mg.info.row >= 0
                    width: 5; height: 5; radius: 2.5
                    color: root.magSide && root.magSide.running ? root.dotRunning : root.dotPinned
                    x: mg.full / 2 - 2.5
                    y: root.atTop ? mg.sz + 1 : mg.full - mg.sz - 6
                }
                Rectangle {     // First Position: its name, and where it is in the list
                    visible: Math.abs(mg.sl) < 0.5 && root.magAmt > 0.7 && root.railDragUrl === ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: root.atTop ? mg.sz + 9 : mg.full - mg.sz - height - 9
                    width: mgLabel.implicitWidth + 14; height: mgLabel.implicitHeight + 6; radius: 4
                    color: "#ffffc8"; border.color: "#555555"
                    Text {
                        id: mgLabel; anchors.centerIn: parent; font.pixelSize: 12; color: "#1e1e1e"
                        text: (mg.info.name || "") + (root.magSide && root.magSide.n > 1 ? "    " + (mg.index + 1) + " / " + root.magSide.n : "")
                    }
                }
            }
        }
    }

    component Dock: Row {
        spacing: 0
        height: root.railH
        visible: root.favList.length + root.runningRows.length > 0
        DockSide { id: favSide; running: false }
        Item {          // the divider: favorites | running
            width: root.dockGap * 2 + 3; height: root.railH
            visible: favSide.n > 0 && runSide.n > 0
            Rectangle { x: root.dockGap; width: 2; height: Math.round(root.railH * 0.84); anchors.verticalCenter: parent.verticalCenter; color: "#4a4a4a" }
            Rectangle { x: root.dockGap + 2; width: 1; height: Math.round(root.railH * 0.84); anchors.verticalCenter: parent.verticalCenter; color: "#ffffff"; opacity: 0.85 }
        }
        DockSide { id: runSide; running: true }
        function cycle(which, d) { (which === "running" ? runSide : favSide).offset += d; }
        function magTest(i) { favSide.hot = i; root.magnify(favSide, i); }
    }

    // ---- workspaces: a small stack of desktop cards, the current one on top with its number.
    // Hover it, or drag a tab onto it, and the stack deals itself out, right where it is, into
    // a row of live workspaces (Workspaces grows to …× in the rail menu sets how big). With
    // Dynamic Workspaces the last, empty workspace is the spare: it shows as a +.
    readonly property string windowMime: "application/x-kdeskbar-window"
    readonly property real wsScale: Math.max(2, Plasmoid.configuration.workspaceZoom || 8)
    property var wsWins: []                 // every window, for the grown row's thumbnails
    function wsRefresh() { wsWins = root.allWindows(); }
    Connections {      // keep the spare (an empty last workspace) known between hovers
        target: vdi
        function onCurrentDesktopChanged() { Qt.callLater(root.wsRefresh); }
        function onNumberOfDesktopsChanged() { Qt.callLater(root.wsRefresh); }
    }
    Timer { interval: 1500; running: true; onTriggered: root.wsRefresh() }
    function wsHasWindows(i) {
        const id = String(vdi.desktopIds[i]);
        return wsWins.some(w => !w.all && w.desks.indexOf(id) >= 0);
    }
    component WsDeck: Item {
        id: dk
        property real grow: 0               // 0: the stack in the rail; 1: the row
        property real cardH: 12
        property real maxW: 1600            // the row's room
        property int dropCell: -1
        property int hoverCell: -1
        readonly property int count: vdi.numberOfDesktops
        readonly property int current: Math.max(0, vdi.desktopIds.indexOf(vdi.currentDesktop))
        readonly property bool spare: count > 1 && current !== count - 1 && !root.wsHasWindows(count - 1)
        readonly property real aspect: Screen.width / Math.max(1, Screen.height)
        readonly property real cardW: Math.round(cardH * aspect * 0.9)
        readonly property real off: Math.max(2, Math.round(cardH * 0.14))
        readonly property real gap: 10
        readonly property real labelH: 20
        // the row's cells: as big as Workspaces grows to, as long as the row fits
        readonly property real bigH: Math.min(cardH * root.wsScale, (maxW - gap * (count - 1)) / Math.max(1, count) / aspect)
        readonly property real bigW: Math.round(bigH * aspect)
        readonly property real fullW: count * bigW + (count - 1) * gap
        readonly property real fullH: bigH + labelH
        readonly property real smallW: cardW + 2 * off
        readonly property real smallH: cardH + 2 * off
        width: smallW + (fullW - smallW) * grow
        height: smallH + (fullH - smallH) * grow
        function lerp(a, b) { return a + (b - a) * grow; }
        function cellAt(px) { return Math.max(0, Math.min(count - 1, Math.floor(px / (bigW + gap)))); }
        Repeater {
            model: dk.count
            delegate: Item {
                id: cell
                required property int index
                readonly property bool isCurrent: index === dk.current
                readonly property bool isSpare: dk.spare && index === dk.count - 1
                // its place in the stack: the current workspace on top, two behind it
                readonly property int depth: isCurrent ? 0 : (index === (dk.current + 1) % dk.count ? 1 : 2)
                readonly property real sx: depth * dk.off
                readonly property real sy: (2 - depth) * dk.off
                readonly property real rx: index * (dk.bigW + dk.gap)
                readonly property real ry: 0
                readonly property real cw: dk.lerp(dk.cardW, dk.bigW)
                readonly property real ch: dk.lerp(dk.cardH, dk.bigH)
                readonly property real yAt: dk.lerp(sy, ry)
                x: dk.lerp(sx, rx)
                y: root.atTop ? yAt : dk.height - yAt - ch - dk.labelH * dk.grow
                width: cw; height: ch
                z: dk.grow < 0.5 ? 10 - depth : 1
                // in the stack, only three cards show (and never the spare)
                opacity: dk.grow > 0.02 ? 1 : (isSpare && !isCurrent ? 0 : (depth <= 2 ? 1 : 0))
                readonly property bool lit: index === dk.dropCell || index === dk.hoverCell
                Rectangle {      // a hard Haiku shadow, grown
                    x: 5; y: 5; width: parent.width; height: parent.height
                    color: "#000000"; opacity: 0.3 * dk.grow
                    visible: !cell.isSpare
                }
                Rectangle {
                    id: pane
                    anchors.fill: parent
                    visible: !cell.isSpare || dk.grow < 0.05
                    color: cell.isCurrent ? root.activeTab : cell.lit ? "#b8cccc" : "#8aa0a0"
                    border.color: cell.index === dk.dropCell ? "#000000" : "#333333"
                    border.width: cell.index === dk.dropCell ? 2 : 1
                    clip: true
                    Image {      // grown: the desktop picture...
                        anchors { fill: parent; margins: 2 }
                        visible: dk.grow > 0.3
                        opacity: Math.min(1, (dk.grow - 0.3) / 0.5)
                        source: root.wallpaper ? "file://" + root.wallpaper : ""
                        sourceSize.width: 400
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                    Item {       // ...and its windows, live
                        anchors { fill: parent; margins: 2 }
                        visible: dk.grow > 0.6
                        Repeater {
                            model: dk.grow > 0.6 && wsGrow.shown
                                   ? root.wsWins.filter(w => !w.minimized && root.onDesktop(w, String(vdi.desktopIds[cell.index])))
                                                .sort((p, q) => (p.active ? 1 : 0) - (q.active ? 1 : 0))
                                   : []
                            delegate: Item {
                                required property var modelData
                                readonly property real k: (cell.width - 4) / Screen.width
                                x: modelData.g.x * k; y: modelData.g.y * k
                                width: modelData.g.w * k; height: modelData.g.h * k
                                Rectangle { x: 1; y: 2; width: parent.width; height: parent.height; color: "#000000"; opacity: 0.35 }
                                LivePreview { anchors.fill: parent; uuid: modelData.uuid; live: wsGrow.shown; icon: modelData.icon }
                            }
                        }
                    }
                    // bevel
                    Rectangle { x: 1; y: 1; width: parent.width - 2; height: 1; color: "#ffffff"; opacity: 0.7 }
                    Rectangle { x: 1; y: 1; width: 1; height: parent.height - 2; color: "#ffffff"; opacity: 0.7 }
                    Rectangle { x: 1; y: parent.height - 2; width: parent.width - 2; height: 1; color: "#000000"; opacity: 0.35 }
                    Rectangle { x: parent.width - 2; y: 1; width: 1; height: parent.height - 2; color: "#000000"; opacity: 0.35 }
                    Text {       // the stack: the current workspace's number on the top card
                        anchors.centerIn: parent
                        visible: cell.isCurrent && dk.grow < 0.3
                        opacity: 1 - dk.grow / 0.3
                        text: cell.index + 1
                        font.pixelSize: Math.max(8, Math.round(dk.cardH * 0.72)); font.bold: true
                        color: "#1e1e1e"
                    }
                    Rectangle {  // grown: the current workspace wears the active tab's color as a frame
                        anchors.fill: parent
                        visible: cell.isCurrent && dk.grow > 0.5
                        color: "transparent"; border.color: root.activeTab; border.width: 3
                    }
                }
                Rectangle {      // the spare: a + to drop a window on, or to go to
                    anchors.fill: parent
                    visible: cell.isSpare && dk.grow >= 0.05
                    radius: 8
                    color: cell.lit ? "#c8d8d8" : "#40ffffff"
                    border.color: cell.index === dk.dropCell ? "#000000" : "#8a8a8a"
                    border.width: cell.index === dk.dropCell ? 2 : 1
                    Text {
                        anchors.centerIn: parent; text: "+"
                        font.pixelSize: Math.round(cell.height * 0.45); font.weight: Font.Light
                        color: "#333333"
                    }
                }
                Rectangle {      // grown: its name underneath, on a Haiku tab (yellow for the current one)
                    visible: dk.grow > 0.6
                    opacity: (dk.grow - 0.6) / 0.4
                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.bottom; topMargin: 2 }
                    width: Math.min(parent.width, nameText.implicitWidth + 16); height: 18
                    radius: 3
                    color: cell.isCurrent ? root.activeTab : "#e4e4e4"
                    border.color: "#6a6a6a"
                    Rectangle { x: 1; y: 1; width: parent.width - 2; height: 1; color: "#ffffff"; opacity: 0.8 }
                    Text {
                        id: nameText
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        text: cell.isSpare ? "New Workspace" : (vdi.desktopNames[cell.index] || ("Workspace " + (cell.index + 1)))
                        font.pixelSize: 12; font.bold: cell.isCurrent
                        color: "#1e1e1e"
                    }
                }
            }
        }
    }
    component WorkspaceIcon: Item {
        id: wsi
        readonly property real cardH: Math.max(6, root.railH - 15)
        width: small.width; height: small.height
        WsDeck { id: small; cardH: wsi.cardH; opacity: wsGrow.shown ? 0 : 1 }
        MouseArea {
            anchors { fill: parent; margins: -3 }
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            // a short pause first: passing over it on the way to a corner, or to the panels over a
            // full-screen window, shouldn't deal out the row
            onEntered: { wsOpenLater.item = wsi; wsOpenLater.interval = 350; wsOpenLater.restart(); }
            onExited: wsOpenLater.stop()
            onClicked: (m) => {
                wsOpenLater.stop();
                if (m.button === Qt.RightButton) { wsGrow.shown = false; root.openRailMenu(wsi); return; }
                wsGrow.open(wsi);
            }
            onWheel: (w) => root.wsStep(w.angleDelta.y < 0 ? 1 : -1)
        }
        DropArea {
            anchors { fill: parent; margins: -3 }
            keys: [root.windowMime]
            onEntered: { wsOpenLater.item = wsi; wsOpenLater.interval = 200; wsOpenLater.restart(); }
            onExited: wsOpenLater.stop()
        }
    }
    Timer { id: wsOpenLater; property Item item: null; onTriggered: if (item) wsGrow.open(item) }
    function wsStep(d) {
        const n = vdi.numberOfDesktops, cur = vdi.desktopIds.indexOf(vdi.currentDesktop);
        root.switchDesktop(((cur + d) % n + n) % n + 1);
    }
    function moveWindowTo(spec, desktop) {   // spec "row,child"
        const p = String(spec).split(",");
        if (desktop < 0 || desktop >= vdi.desktopIds.length) return;
        const to = [vdi.desktopIds[desktop]];
        if (p[1] === "all") { windowsOf(Number(p[0])).forEach(w => tasks.requestVirtualDesktops(w.idx, to)); return; }   // a whole stack
        const idx = windowIndex(Number(p[0]), Number(p[1]));
        if (idx) tasks.requestVirtualDesktops(idx, to);
    }
    // the grown icon is drawn in its own window from the screen corner (layer-shell windows here
    // can't be offset), covering the small icon exactly and growing away from the edge
    Window {
        id: wsGrow
        property Item src: null
        property bool shown: false
        property real ix: 0                 // the small icon, in rail coordinates
        property real iy: 0
        property real iw: 0
        property real ih: 0
        function open(item) {
            closeWs.stop();
            const p = item.mapToItem(root.railItem, 0, 0);
            src = item; ix = p.x; iy = p.y; iw = item.width; ih = item.height;
            root.wsRefresh();
            shown = true;
        }
        function maybeClose() { closeWs.restart(); }
        flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
        color: "transparent"
        readonly property real edgeGap: root.atTop ? iy : root.railH - iy - ih
        width: Math.ceil(ix + big.fullW + 12)
        height: Math.ceil(edgeGap + big.fullH + 12)
        visible: shown && root.railItem !== null
        LayerShell.Window.scope: "kdeskbar-workspaces"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: (root.atTop ? LayerShell.Window.AnchorTop : LayerShell.Window.AnchorBottom) | LayerShell.Window.AnchorLeft
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        Item {
            id: growBox
            x: wsGrow.ix
            y: root.atTop ? wsGrow.edgeGap : wsGrow.height - wsGrow.edgeGap - big.height
            width: big.width; height: big.height
            property real grow: wsGrow.shown ? 1 : 0
            Behavior on grow { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            WsDeck {
                id: big
                grow: growBox.grow
                cardH: wsGrow.src ? wsGrow.src.cardH : 12
                maxW: Screen.width - wsGrow.ix - 24
                hoverCell: bigHover.hovered ? cellAt(bigHover.point.position.x) : -1
                dropCell: bigDrop.containsDrag ? bigDrop.cell : -1
            }
            HoverHandler {
                id: bigHover
                onHoveredChanged: if (!hovered) wsGrow.maybeClose(); else closeWs.stop()
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: (m) => {
                    if (m.button === Qt.RightButton) { const src = wsGrow.src; wsGrow.shown = false; root.openRailMenu(src); return; }
                    root.switchDesktop(big.cellAt(m.x) + 1); wsGrow.shown = false;
                }
                onWheel: (w) => root.wsStep(w.angleDelta.y < 0 ? 1 : -1)
            }
            DropArea {
                id: bigDrop
                anchors.fill: parent
                keys: [root.windowMime]
                property int cell: -1
                onEntered: closeWs.stop()
                onPositionChanged: (ev) => cell = big.cellAt(ev.x)
                onExited: wsGrow.maybeClose()
                onDropped: (ev) => { root.moveWindowTo(ev.getDataAsString(root.windowMime), big.cellAt(ev.x)); wsGrow.shown = false; }
            }
        }
    }
    Timer { id: closeWs; interval: 250; onTriggered: if (!bigHover.hovered && !bigDrop.containsDrag) wsGrow.shown = false }

    // ---- a live window thumbnail, as Plasma's own task manager makes them --------
    component LivePreview: Item {
        id: lp
        property string uuid: ""
        property bool live: true
        property var icon
        property bool minimized: false
        property size sourceSize: Qt.size(0, 0)    // the window's size: scale down from it, mipmapped
        Rectangle { anchors.fill: parent; color: "#2b2b2b"; border.color: "#555555" }
        TaskManager.ScreencastingRequest { id: cast; uuid: lp.live ? lp.uuid : "" }
        PipeWire.PipeWireSourceItem {
            id: pw
            anchors.fill: parent; anchors.margins: 1
            nodeId: cast.nodeId
            visible: cast.nodeId > 0        // must be visible to start drawing frames (and become ready)
            layer.enabled: lp.sourceSize.width > 0 && lp.sourceSize.width > width * 1.3
            layer.textureSize: Qt.size(Math.min(lp.sourceSize.width, 2560), Math.min(lp.sourceSize.height, 1600))
            layer.mipmap: true
            layer.smooth: true
        }
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height) * 0.4; height: width
            visible: !pw.ready
            source: lp.icon
            opacity: 0.5
        }
        Text {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 6 }
            visible: lp.minimized && !pw.ready
            text: "Hidden"; color: "#bbbbbb"; font.pixelSize: 11
        }
    }

    // a speaker in a corner: shown while the window plays sound (or its player is paused);
    // clicking pauses it, or mutes it when there is nothing to pause
    component Speaker: Item {
        id: spk
        property int pid: 0
        property string appName: ""
        property string launcher: ""
        readonly property var snd: root.soundOf(pid, appName, launcher, root.audioRev, root.playersRev)
        visible: snd.playing || snd.paused || snd.muted
        Rectangle { anchors.fill: parent; radius: width / 2; color: "#e8e8e8"; border.color: "#555555"; opacity: 0.92 }
        Kirigami.Icon {
            anchors.fill: parent; anchors.margins: Math.round(parent.width * 0.16)
            source: spk.snd.muted ? "audio-volume-muted" : (spk.snd.playing ? "audio-volume-high" : "media-playback-pause")
        }
        MouseArea {
            anchors.fill: parent; anchors.margins: -2
            onClicked: root.toggleSound(spk.pid, spk.appName, spk.launcher)
        }
    }

    // ---- previews: hover (after a pause) or middle-click a tab -----------------
    // single window: its live preview; a stack: every window, Exposé-style
    component ExposeView: Item {
        id: ev
        property var items: []
        property bool live: false
        signal picked(var item)
        readonly property int cols: Math.min(items.length, items.length > 4 ? 3 : 2)
        readonly property int cardW: items.length > 1 ? 240 : 300
        readonly property int cardH: Math.round(cardW * 0.62)
        width: Math.max(1, cols) * (cardW + 10)
        height: Math.ceil(items.length / Math.max(1, cols)) * (cardH + 26) + (items.length > 1 ? 18 : 0)
        Grid {
            columns: Math.max(1, ev.cols)
            spacing: 10
            Repeater {
                model: ev.items
                delegate: Column {
                    id: card
                    required property var modelData
                    spacing: 4
                    LivePreview {
                        width: ev.cardW; height: ev.cardH
                        uuid: card.modelData.uuid; live: ev.live
                        icon: card.modelData.icon; minimized: card.modelData.minimized
                        Rectangle {        // the window you'd get: Haiku-yellow edge
                            anchors.fill: parent; color: "transparent"
                            border.color: cardMouse.containsMouse ? root.activeTab : "transparent"; border.width: 3
                        }
                        MouseArea { id: cardMouse; anchors.fill: parent; hoverEnabled: true; onClicked: ev.picked(card.modelData) }
                        Speaker {
                            anchors { right: parent.right; bottom: parent.bottom; margins: 6 }
                            width: 26; height: 26
                            pid: card.modelData.pid; appName: card.modelData.appName; launcher: card.modelData.launcher
                        }
                    }
                    Row {
                        spacing: 5
                        Kirigami.Icon { width: 16; height: 16; source: card.modelData.icon }
                        Text {
                            width: ev.cardW - 21; elide: Text.ElideRight
                            text: card.modelData.title; font.pixelSize: 12; font.bold: true
                            color: card.modelData.minimized ? "#777777" : Kirigami.Theme.textColor
                        }
                    }
                }
            }
        }
        Text {
            anchors.bottom: parent.bottom
            visible: ev.items.length > 1
            text: "Click a window to bring it forward \u00b7 scroll over the stack to shuffle"
            font.pixelSize: 10; color: Kirigami.Theme.textColor; opacity: 0.6
        }
    }
    function previewItems(row) { return windowsOf(row).map(w => windowInfo(w)); }


    // ---- Mission Control and App Exposé, as on macOS ------------------------------------------
    // One overlay for both. Every window flies from where it really is to its place in the
    // spread, and back when you leave. Mission Control: the current workspace's windows, grouped
    // by app, under a bar of all workspaces (click one to go there, drag a window onto one to
    // move it, + for a new one). App Exposé: one app's windows, its minimized ones in a row along
    // the bottom. Click a window to bring it forward; click the background, or press Esc, to leave.
    TaskManager.TasksModel {
        id: allTasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortAlpha
        filterHidden: false
        filterByVirtualDesktop: false
        filterByActivity: true
        activity: activityInfo.currentActivity
    }
    property string wallpaper: ""
    P5Support.DataSource {
        id: wallpaperSource
        engine: "executable"
        connectedSources: []
        onNewData: (src, data) => { root.wallpaper = String(data.stdout || "").trim(); disconnectSource(src); }
        // the desktop's picture: a file, or a wallpaper package's biggest image
        function look() {
            connectSource(root.helper("kdeskbar-wallpaper") + " #" + Date.now());
        }
        Component.onCompleted: look()
    }
    function onDesktop(w, id) { return w.all || w.desks.indexOf(String(id)) >= 0; }
    function allWindows() {
        const out = [];
        for (let r = 0; r < allTasks.count; ++r) {
            const ix = allTasks.index(r, 0);
            const d = (role) => allTasks.data(ix, role);
            if (!d(TaskManager.AbstractTasksModel.IsWindow)) continue;
            const ids = d(TaskManager.AbstractTasksModel.WinIdList);
            const g = d(TaskManager.AbstractTasksModel.Geometry);
            out.push({ ix: ix, uuid: ids && ids.length ? String(ids[0]) : "",
                       title: d(Qt.DisplayRole) || "", icon: d(Qt.DecorationRole),
                       app: String(d(TaskManager.AbstractTasksModel.AppId) || ""),
                       appName: d(TaskManager.AbstractTasksModel.AppName) || "",
                       minimized: !!d(TaskManager.AbstractTasksModel.IsMinimized),
                       active: !!d(TaskManager.AbstractTasksModel.IsActive),
                       desks: Array.from(d(TaskManager.AbstractTasksModel.VirtualDesktops) || []).map(String),
                       all: !!d(TaskManager.AbstractTasksModel.IsOnAllVirtualDesktops),
                       g: g && g.width > 0 ? { x: g.x, y: g.y, w: g.width, h: g.height } : { x: 200, y: 150, w: 800, h: 520 } });
        }
        return out;
    }
    // rows of windows, each kept in proportion, as big as fits (never bigger than they are)
    function packWindows(list, ax, ay, aw, ah, gap, maxScale) {
        if (!list.length) return;
        const rowsAt = (s) => {
            const rows = []; let row = [], rw = 0;
            for (const w of list) {
                const ww = w.g.w * s;
                if (row.length && rw + gap + ww > aw) { rows.push({ items: row, w: rw }); row = []; rw = 0; }
                rw += (row.length ? gap : 0) + ww; row.push(w);
            }
            rows.push({ items: row, w: rw });
            const th = rows.reduce((h, r) => h + Math.max(...r.items.map(w => w.g.h * s)), 0) + gap * (rows.length - 1);
            return { rows: rows, th: th, ok: th <= ah && rows.every(r => r.w <= aw + 0.5) };
        };
        let lo = 0.01, hi = maxScale;
        for (let k = 0; k < 24; ++k) { const s = (lo + hi) / 2; if (rowsAt(s).ok) lo = s; else hi = s; }
        const s = lo, L = rowsAt(s);
        let y = ay + (ah - L.th) / 2;
        for (const r of L.rows) {
            const rh = Math.max(...r.items.map(w => w.g.h * s));
            let x = ax + (aw - r.w) / 2;
            for (const w of r.items) {
                w.t = { x: x, y: y + (rh - w.g.h * s) / 2, w: w.g.w * s, h: w.g.h * s };
                x += w.g.w * s + gap;
            }
            y += rh + gap;
        }
    }
    function mcAppAll(fn) { mc.everything.filter(w => w.app === mc.appId).forEach(fn); }

    Window {
        id: mc
        property string mode: ""            // "mission" or "app"
        property string appId: ""
        property bool shown: false
        property real t: 0                  // 0: where the windows are; 1: spread out
        property var everything: []
        property var wins: []
        property var mins: []
        property string hot: ""             // the window under the pointer (uuid)
        property bool zoom: false           // the hot window shown big enough to read
        Timer { id: mcZoomTimer; interval: 700; onTriggered: if (mc.hot !== "" && mc.dragging === "") mc.zoom = true }
        property string dragging: ""
        property point dragPos: Qt.point(-1, -1)
        readonly property real barTop: 16
        // the workspaces bar: a row of names until the pointer (or a dragged window) reaches it
        property bool barPinned: false      // tests: as if the pointer were there
        readonly property bool barOpen: barPinned || barHover.hovered || (dragging !== "" && dragPos.y >= 0 && dragPos.y < barTop + thumbH + 60)
        property real barK: barOpen ? 1 : 0
        Behavior on barK { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        readonly property real thumbH: Math.round(height * 0.105)
        readonly property real thumbW: Math.round(thumbH * width / height)
        function layout() {
            const cur = vdi.currentDesktop;
            everything = root.allWindows();
            const here = everything.filter(w => root.onDesktop(w, cur));
            const gap = Math.round(width * 0.025);
            if (mode === "mission") {
                const list = here.filter(w => !w.minimized);
                list.sort((a, b) => a.appName.localeCompare(b.appName) || a.ix.row - b.ix.row);   // an app's windows together
                const top = barTop + 46;          // under the bar's names: the grown bar passes over them
                root.packWindows(list, width * 0.05, top, width * 0.9, height - top - 60, gap, 0.8);
                wins = list; mins = [];
            } else {
                const mine = everything.filter(w => w.app === appId);
                // every window of the app on this workspace, hidden or not: in Haiku, hidden is
                // where a stack's windows live (macOS keeps minimized ones in a strip instead)
                const list = mine.filter(w => root.onDesktop(w, cur));
                list.sort((p, q) => (p.minimized ? 1 : 0) - (q.minimized ? 1 : 0) || p.ix.row - q.ix.row);
                root.packWindows(list, width * 0.03, 78, width * 0.94, height - 78 - 40, Math.round(gap * 0.7), 0.9);
                wins = list; mins = [];
            }
        }
        function openMission() { mode = "mission"; appId = ""; start(); }
        function openApp(id) { if (!id) return; mode = "app"; appId = id; start(); }
        function start() {
            bigView.shown = false; haikuMenu.visible = false;
            wallpaperSource.look();
            hot = ""; dragging = "";
            layout();
            shown = true;
            mcOut.stop(); mcIn.restart();
            mcKeys.forceActiveFocus();
        }
        function close() { if (shown) { mcIn.stop(); mcOut.restart(); } }
        function pick(w) { if (w && w.ix) allTasks.requestActivate(w.ix); close(); }
        function request(what) {
            if (shown && (what === mode || what === "expose" || what === "close")) { close(); return; }
            if (what === "mission") openMission();
            else if (what === "expose") {
                const a = root.allWindows().find(w => w.active);
                if (a) openApp(a.app);
            }
        }
        flags: Qt.FramelessWindowHint
        color: "transparent"
        visible: shown
        width: Screen.width; height: Screen.height
        LayerShell.Window.scope: "kdeskbar-mission-control"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityExclusive

        NumberAnimation { id: mcIn; target: mc; property: "t"; to: 1; duration: 320; easing.type: Easing.OutCubic }
        SequentialAnimation {
            id: mcOut
            NumberAnimation { target: mc; property: "t"; to: 0; duration: 260; easing.type: Easing.InOutCubic }
            ScriptAction { script: { mc.shown = false; mc.wins = []; mc.mins = []; } }
        }
        Item {
            id: mcKeys
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: { if (mc.zoom) mc.zoom = false; else mc.close(); }
            Keys.onSpacePressed: { mcZoomTimer.stop(); mc.zoom = !mc.zoom; }      // Quick Look
            Keys.onReturnPressed: { const w = mc.wins.find(x => x.uuid === mc.hot); if (w) mc.pick(w); }

            // the desktop picture, blurred and darkened, fading in over the real windows
            Image {
                id: mcWall
                anchors.fill: parent
                source: root.wallpaper ? "file://" + root.wallpaper : ""
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: Screen.width      // a 5K picture, loaded at the screen's size
                asynchronous: true
                visible: false
            }
            Rectangle {      // no picture: a deep gradient
                anchors.fill: parent
                visible: mcWall.status !== Image.Ready
                opacity: mc.t
                gradient: Gradient { GradientStop { position: 0; color: "#27324a" } GradientStop { position: 1; color: "#0e1220" } }
            }
            MultiEffect {
                anchors.fill: parent
                source: mcWall
                visible: mcWall.status === Image.Ready
                opacity: mc.t
                blurEnabled: true; blurMax: 64; blur: 0.75
                brightness: mc.mode === "app" ? -0.35 : -0.18
                saturation: -0.1
            }
            MouseArea { anchors.fill: parent; onClicked: mc.close() }

            // ---- Mission Control: the workspaces bar
            Item {
                id: barZone
                visible: mc.mode === "mission"
                z: 30
                width: parent.width
                height: mc.barTop + 30 + (mc.thumbH + 24) * mc.barK
                HoverHandler { id: barHover }
                Rectangle {      // grown: a darker strip behind it
                    width: parent.width; height: parent.height
                    color: "#000000"; opacity: 0.32 * mc.barK * mc.t
                }
            Row {
                id: spacesBar
                anchors.horizontalCenter: parent.horizontalCenter
                y: mc.barTop - (1 - mc.t) * 40
                opacity: mc.t
                spacing: Math.round(mc.thumbW * (0.3 - 0.12 * mc.barK))
                Repeater {
                    model: vdi.numberOfDesktops
                    delegate: Item {
                        id: th
                        required property int index
                        readonly property string did: String(vdi.desktopIds[index])
                        readonly property bool current: did === String(vdi.currentDesktop)
                        readonly property bool over: mc.dragging !== "" && contains(mapFromItem(null, mc.dragPos.x, mc.dragPos.y))
                        width: Math.max(thLabel.implicitWidth + 8, mc.thumbW * mc.barK)
                        height: mc.thumbH * mc.barK + 24
                        Rectangle {
                            id: thFrame
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: mc.thumbW; height: mc.thumbH
                            // grows out of its name
                            transformOrigin: Item.Top
                            scale: mc.barK * (th.over || thMouse.containsMouse ? 1.06 : 1)
                            opacity: mc.barK
                            radius: 6; clip: true
                            color: "#1b2030"
                            border.color: th.over ? "#5b9cf5" : th.current ? "#ffffff" : "#40ffffff"
                            border.width: th.over || th.current ? 3 : 1
                            Image {
                                anchors { fill: parent; margins: 1 }
                                source: mcWall.source; fillMode: Image.PreserveAspectCrop
                                sourceSize.width: mc.thumbW * 2
                            }
                            Repeater {      // its windows, in miniature and live (the active one on top)
                                model: mc.everything.filter(w => !w.minimized && root.onDesktop(w, th.did))
                                                     .sort((p, q) => (p.active ? 1 : 0) - (q.active ? 1 : 0))
                                delegate: Item {
                                    required property var modelData
                                    readonly property real k: mc.thumbW / mc.width
                                    x: modelData.g.x * k; y: modelData.g.y * k
                                    width: modelData.g.w * k; height: modelData.g.h * k
                                    Rectangle {      // a hint of shadow
                                        x: 1; y: 2; width: parent.width; height: parent.height
                                        radius: 2; color: "#000000"; opacity: 0.35
                                    }
                                    LivePreview {
                                        anchors.fill: parent
                                        uuid: modelData.uuid
                                        live: mc.shown && mc.barK > 0      // streams only while the bar is grown
                                        icon: modelData.icon
                                    }
                                }
                            }
                        }
                        Text {
                            id: thLabel
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: mc.thumbH * mc.barK + 5
                            text: vdi.desktopNames[th.index] || ("Desktop " + (th.index + 1))
                            color: "#ffffff"; font.pixelSize: 12; font.bold: th.current
                            style: Text.Raised; styleColor: "#80000000"
                        }
                        MouseArea {
                            id: thMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: { root.switchDesktop(th.index + 1); mc.close(); }
                        }
                        Rectangle {      // hover: remove this workspace
                            visible: thMouse.containsMouse && vdi.numberOfDesktops > 1 && mc.dragging === "" && mc.barK > 0.95
                            x: -8; y: -8; width: 20; height: 20; radius: 10
                            color: "#e6e6e6"; border.color: "#555555"
                            Text { anchors.centerIn: parent; text: "\u00d7"; font.pixelSize: 14; font.bold: true; color: "#333333" }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: { vdi.requestRemoveDesktop(th.index); Qt.callLater(mc.layout); }
                            }
                        }
                    }
                }
                Item {      // a new workspace (drop a window here to move it there)
                    id: addSpace
                    readonly property bool over: mc.dragging !== "" && contains(mapFromItem(null, mc.dragPos.x, mc.dragPos.y))
                    width: Math.round(mc.thumbH * 0.8) * mc.barK; height: mc.thumbH * mc.barK
                    opacity: mc.barK
                    visible: mc.barK > 0.02
                    Rectangle {
                        anchors.fill: parent; radius: 10
                        color: addSpace.over || addMouse.containsMouse ? "#55ffffff" : "#26ffffff"
                        border.color: addSpace.over ? "#5b9cf5" : "#40ffffff"; border.width: addSpace.over ? 3 : 1
                        Text { anchors.centerIn: parent; text: "+"; color: "#ffffff"; font.pixelSize: 34; font.weight: Font.Light }
                    }
                    MouseArea {
                        id: addMouse; anchors.fill: parent; hoverEnabled: true
                        onClicked: { vdi.requestCreateDesktop(vdi.numberOfDesktops); Qt.callLater(mc.layout); }
                    }
                }
            }

            }
            // ---- App Exposé: the app, and its windows' buttons
            Row {
                visible: mc.mode === "app"
                anchors.horizontalCenter: parent.horizontalCenter
                y: 26
                opacity: mc.t
                spacing: 12
                Kirigami.Icon { width: 36; height: 36; source: (mc.wins[0] || mc.mins[0] || {}).icon }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (mc.wins[0] || mc.mins[0] || {}).appName || ""
                    color: "#ffffff"; font.pixelSize: 22; font.bold: true
                }
                Item { width: 18; height: 1 }
                Repeater {
                    model: [{ t: "Hide All", a: () => root.mcAppAll(w => { if (!w.minimized) allTasks.requestToggleMinimized(w.ix); }) },
                            { t: "Reveal All", a: () => root.mcAppAll(w => { if (w.minimized) allTasks.requestToggleMinimized(w.ix); }) },
                            { t: "Close All", a: () => root.mcAppAll(w => allTasks.requestClose(w.ix)) }]
                    delegate: Rectangle {
                        required property var modelData
                        anchors.verticalCenter: parent.verticalCenter
                        width: bt.implicitWidth + 26; height: 28; radius: 14
                        color: bm.pressed ? "#66ffffff" : bm.containsMouse ? "#44ffffff" : "#2affffff"
                        border.color: "#50ffffff"
                        Text { id: bt; anchors.centerIn: parent; text: modelData.t; font.pixelSize: 13; color: "#ffffff" }
                        MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; onClicked: { modelData.a(); mc.close(); } }
                    }
                }
            }
            Rectangle {      // App Exposé: minimized windows sit below a line
                visible: mc.mode === "app" && mc.mins.length > 0
                x: parent.width * 0.1; width: parent.width * 0.8; y: parent.height * 0.77; height: 1
                color: "#55ffffff"; opacity: mc.t
            }

            // ---- the windows
            Repeater { model: mc.wins.length; delegate: MissionCard { required property int index; w: mc.wins[index]; fromDock: !!mc.wins[index].minimized } }
            Repeater { model: mc.mins.length; delegate: MissionCard { required property int index; w: mc.mins[index]; fromDock: true } }
        }
    }
    // a window in Mission Control or App Exposé
    component MissionCard: Item {
        id: card
        property var w: ({})
        property bool fromDock: false        // minimized: comes up from the bottom edge
        readonly property bool hot: mc.hot !== "" && mc.hot === w.uuid
        readonly property bool dragged: mc.dragging !== "" && mc.dragging === w.uuid
        readonly property var a: fromDock ? { x: mc.width / 2 - 60, y: mc.height + 20, w: 120, h: 80 } : w.g
        readonly property var b: w.t || a
        property real dx: 0
        property real dy: 0
        readonly property real k: mc.t
        readonly property bool overBar: dragged && mc.dragPos.y < mc.barTop + mc.thumbH + 30
        x: a.x + (b.x - a.x) * k + dx
        y: a.y + (b.y - a.y) * k + dy
        width: a.w + (b.w - a.w) * k
        height: a.h + (b.h - a.h) * k
        z: dragged ? 20 : zoomed ? 15 : hot ? 10 : 1
        // zoomed: up to its real size, at most most of the screen, kept on screen
        readonly property bool zoomed: hot && mc.zoom && !dragged && k > 0.95
        readonly property real zs: Math.max(1, Math.min(w.g ? w.g.w / Math.max(1, width) : 1,
                                                    mc.width * 0.8 / Math.max(1, width), mc.height * 0.82 / Math.max(1, height)))
        readonly property real zx: { const cx = x + width / 2, hw = width * zs / 2;
                                     return Math.max(hw + 10, Math.min(mc.width - hw - 10, cx)) - cx; }
        readonly property real zy: { const cy = y + height / 2, hh = height * zs / 2;
                                     return Math.max(hh + 10, Math.min(mc.height - hh - 10, cy)) - cy; }
        transform: Translate { x: card.zoomed ? card.zx : 0; y: card.zoomed ? card.zy : 0
                               Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                               Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } } }
        scale: overBar ? Math.min(1, mc.thumbW / Math.max(1, width)) * 1.4 : zoomed ? zs : (hot && !dragged ? 1.02 : 1)
        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        Rectangle {      // shadow
            x: 0; y: 8; width: parent.width; height: parent.height; radius: 8
            color: "#000000"; opacity: 0.35 * card.k
        }
        Rectangle {      // the pointer's window: a blue outline, as on macOS
            anchors { fill: parent; margins: -4 }
            radius: 8; color: "transparent"
            border.color: "#5b9cf5"; border.width: 4
            visible: card.hot && card.k > 0.95
        }
        LivePreview {
            anchors.fill: parent
            uuid: card.w.uuid || ""; live: mc.shown
            icon: card.w.icon; minimized: !!card.w.minimized
            sourceSize: card.w.g ? Qt.size(card.w.g.w, card.w.g.h) : Qt.size(0, 0)
        }
        Rectangle {      // a hidden window says so
            visible: !!card.w.minimized && card.k > 0.9
            anchors { right: parent.right; top: parent.top; margins: 8 }
            transformOrigin: Item.TopRight; scale: 1 / card.scale      // badges keep their size when zoomed
            width: hidTag.implicitWidth + 16; height: 20; radius: 10
            color: "#c0202024"
            Text { id: hidTag; anchors.centerIn: parent; text: "Hidden"; color: "#e8e8e8"; font.pixelSize: 11 }
        }
        Kirigami.Icon {      // the app's icon on the window's lower edge
            readonly property real sz: Math.max(28, Math.min(52, card.height * 0.28))
            width: sz; height: sz
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - sz * 0.62
            source: card.w.icon
            opacity: card.zoomed ? 0 : card.k
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }
        Rectangle {      // its title, under it, while the pointer is on it
            visible: card.hot && card.k > 0.95 && !card.dragged
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height + 22 / card.scale
            transformOrigin: Item.Top; scale: 1 / card.scale
            width: Math.min(Math.max(card.width * card.scale, 220), mcTitle.implicitWidth + 24); height: 26; radius: 13
            color: "#d01e1e22"
            Text {
                id: mcTitle
                anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter
                text: card.w.title || ""; elide: Text.ElideRight
                color: "#ffffff"; font.pixelSize: 13
            }
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            property point p0
            property bool moved: false
            onEntered: { mc.hot = card.w.uuid; mc.zoom = false; mcZoomTimer.restart(); }
            onExited: if (mc.hot === card.w.uuid) { mc.hot = ""; mc.zoom = false; mcZoomTimer.stop(); }
            onPressed: (m) => { p0 = Qt.point(m.x, m.y); moved = false; }
            onPositionChanged: (m) => {
                if (!pressed || mc.mode !== "mission") return;
                if (!moved && Math.hypot(m.x - p0.x, m.y - p0.y) < 8) return;
                moved = true;
                mc.dragging = card.w.uuid;
                card.dx += m.x - p0.x; card.dy += m.y - p0.y;
                mc.dragPos = card.mapToItem(null, m.x, m.y);
            }
            onReleased: {
                if (!moved) return;
                // dropped on a workspace: the window goes there
                const bar = spacesBar;
                let target = "";
                for (let i = 0; i < bar.children.length; ++i) {
                    const c = bar.children[i];
                    if (c.over === true) target = c === addSpace ? "+" : String(c.did || "");
                }
                if (target === "+") {
                    const ix = card.w.ix;
                    vdi.requestCreateDesktop(vdi.numberOfDesktops);
                    mcMoveLater.ix = ix; mcMoveLater.restart();
                } else if (target) {
                    allTasks.requestVirtualDesktops(card.w.ix, [target]);
                }
                mc.dragging = ""; mc.dragPos = Qt.point(-1, -1);
                card.dx = 0; card.dy = 0;
                if (target) Qt.callLater(mc.layout);
            }
            onClicked: if (!moved) mc.pick(card.w)
        }
    }
    Timer {      // a window dropped on "+": once the new workspace exists, move it there
        id: mcMoveLater
        property var ix
        interval: 300
        onTriggered: { allTasks.requestVirtualDesktops(ix, [String(vdi.desktopIds[vdi.numberOfDesktops - 1])]); mc.layout(); }
    }

    // ---- the big preview, centered on the screen -----------------------------------
    // Hover a tab (after a pause): its window, live, drawn as a Haiku window. On a stack it is
    // the stack: the front window on a pile of the others, like photos. Scroll (over the tab or
    // the pile) to deal through them. Click the top window to bring it back; click anywhere
    // else, or leave it a moment, and it just goes to the front of the stack, unrevealed.
    component PreviewCard: Item {
        id: pc
        property var info: ({})
        property bool live: true
        property bool showTab: true
        TabFace {
            id: pcTab
            visible: pc.showTab
            width: Math.min(parent.width * 0.7, pcText.implicitWidth + 64); height: 30
            color: root.activeTab; active: true
            Kirigami.Icon { id: pcIcon; x: 8; anchors.verticalCenter: parent.verticalCenter; width: 18; height: 18; source: pc.info.icon }
            Text {
                id: pcText
                anchors { left: pcIcon.right; leftMargin: 8; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                text: (pc.info.title || "") + (bigView.mode === "stack" && pc.showTab ? "   " + (bigView.at + 1) + " / " + bigView.items.length : "")
                elide: Text.ElideRight; font.bold: true; font.pixelSize: 14; color: "#000000"
            }
        }
        Rectangle { x: 5; y: 34; width: pcFrame.width; height: pcFrame.height; color: "#000000"; opacity: 0.3 }
        Rectangle {
            id: pcFrame
            y: 29
            width: parent.width - 5; height: parent.height - 33
            color: "#e0e0e0"; border.color: "#7a7a7a"
            LivePreview {
                anchors { fill: parent; margins: 4 }
                uuid: pc.info.uuid || ""; live: pc.live
                icon: pc.info.icon; minimized: !!pc.info.minimized
                Speaker {
                    visible: pc.showTab && snd.playing || snd.paused || snd.muted
                    anchors { right: parent.right; bottom: parent.bottom; margins: 12 }
                    width: 36; height: 36
                    pid: pc.info.pid || 0; appName: pc.info.appName || ""; launcher: pc.info.launcher || ""
                }
            }
        }
    }
    Window {
        id: bigView
        property string mode: ""            // "hover" (one window) or "stack"
        property var items: []
        property int at: 0
        property string key: ""
        property int dir: 0
        property int row: -1
        property Item owner: null
        property bool overMe: false
        property bool shown: false
        readonly property var it: items[at] || ({})
        readonly property bool full: mode === "stack"       // a stack catches clicks all over the screen
        readonly property int cardW: Math.round(Math.min(Screen.width * 0.5, 1050))
        readonly property int cardH: Math.round((cardW - 16) * 0.625) + 40
        function showWindow(ownerItem, row, child) {
            mode = "hover"; owner = ownerItem; key = "";
            items = [root.windowInfo({ row: row, child: child, idx: root.windowIndex(row, child) })];
            at = 0; dir = 0; shown = true; deal.restart();
        }
        function openStack(row, k, from) {
            if (shown && mode === "stack" && key === k) return;
            shown = false;
            mode = "stack"; owner = null; key = k; bigView.row = row; items = root.previewItems(row);
            at = Math.min(from, Math.max(0, items.length - 1)); dir = 0;
            if (!items.length) return;
            shown = true; deal.restart(); idle.restart();
        }
        function step(row, k, from, d) {
            if (!shown || mode !== "stack" || key !== k) openStack(row, k, from);
            if (!items.length) return;
            dir = d;
            at = ((at + d) % items.length + items.length) % items.length;
            deal.restart(); idle.restart();
        }
        function commit() { if (mode === "stack" && key) root.setFront(key, at); shown = false; }
        function reveal() {
            const w = it;
            if (w && w.idx) { tasks.requestActivate(w.idx); root.frontFromPick(w); }
            shown = false;
        }
        function hideHover() { if (mode === "hover") shown = false; }
        function maybeClose() { closeBig.restart(); }
        onShownChanged: if (!shown) { items = []; key = ""; mode = ""; idle.stop(); }

        flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
        color: "transparent"
        width: full ? Screen.width : cardW
        height: full ? Screen.height - root.railH : cardH
        visible: shown
        LayerShell.Window.scope: "kdeskbar-preview"
        function spread() { const r = row; commit(); root.appExpose(r); }
        function deal1(d) {
            if (!items.length) return;
            dir = d; at = ((at + d) % items.length + items.length) % items.length;
            deal.restart(); idle.restart();
        }
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: full ? ((root.atTop ? LayerShell.Window.AnchorBottom : LayerShell.Window.AnchorTop) | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight)
                                        : LayerShell.Window.AnchorNone
        LayerShell.Window.exclusionZone: -1
        // the preview takes the keyboard while it is up: Esc dismisses it; on a pile the arrows
        // deal and Enter reveals
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityExclusive
        Item {
            id: pileKeys
            focus: true
            Keys.onPressed: (ev) => {
                if (bigView.mode !== "stack") {
                    if (ev.key === Qt.Key_Escape) { bigView.shown = false; ev.accepted = true; }
                    return;
                }
                ev.accepted = true;
                if (ev.key === Qt.Key_Escape) bigView.commit();
                else if (ev.key === Qt.Key_Right || ev.key === Qt.Key_Down || ev.key === Qt.Key_Tab) bigView.deal1(1);
                else if (ev.key === Qt.Key_Left || ev.key === Qt.Key_Up || ev.key === Qt.Key_Backtab) bigView.deal1(-1);
                else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) bigView.reveal();
                else ev.accepted = false;
            }
        }
        onVisibleChanged: if (visible) pileKeys.forceActiveFocus()

        // a stack: anywhere off the pile dismisses it; the wheel deals; moving keeps it open
        MouseArea {
            anchors.fill: parent
            enabled: bigView.full
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            onClicked: (m) => {
                if (m.button === Qt.MiddleButton || (m.button === Qt.RightButton && (m.modifiers & Qt.ControlModifier))) bigView.spread();
                else if (m.button === Qt.LeftButton) bigView.commit();
            }
            onPositionChanged: idle.restart()
            property real acc: 0
            onWheel: (w) => {
                acc += w.angleDelta.y;
                if (Math.abs(acc) < 120) return;
                const d = acc < 0 ? 1 : -1; acc = 0;
                bigView.dir = d;
                bigView.at = ((bigView.at + d) % bigView.items.length + bigView.items.length) % bigView.items.length;
                deal.restart(); idle.restart();
            }
        }
        Item {
            id: pile
            width: bigView.cardW - 8; height: bigView.cardH - 8
            anchors.centerIn: parent
            // the windows underneath, fanned like a stack of photos
            Repeater {
                model: bigView.mode === "stack" ? Math.min(2, bigView.items.length - 1) : 0
                delegate: PreviewCard {
                    required property int index
                    readonly property int k: 2 - index          // farthest first
                    width: pile.width; height: pile.height
                    info: bigView.items[(bigView.at + k) % bigView.items.length] || ({})
                    showTab: false
                    live: bigView.shown
                    rotation: k === 2 ? -5 : 3.5
                    x: k === 2 ? -26 : 22; y: k === 2 ? 14 : -10
                    opacity: 0.9
                }
            }
            PreviewCard {
                id: topCard
                width: pile.width; height: pile.height
                info: bigView.it
                live: bigView.shown
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    onClicked: (m) => {
                        if (m.button === Qt.MiddleButton || (m.button === Qt.RightButton && (m.modifiers & Qt.ControlModifier))) bigView.spread();
                        else if (m.button === Qt.LeftButton) bigView.reveal();
                    }
                    onPositionChanged: idle.restart()
                    onWheel: (w) => { w.accepted = false; }     // the window-wide area deals
                }
                HoverHandler { onHoveredChanged: { bigView.overMe = hovered; if (!hovered) bigView.maybeClose(); } }
            }
        }
        ParallelAnimation {
            id: deal
            NumberAnimation { target: topCard; property: "x"; from: 90 * bigView.dir; to: 0; duration: 220; easing.type: Easing.OutCubic }
            NumberAnimation { target: topCard; property: "rotation"; from: 4 * bigView.dir; to: 0; duration: 220; easing.type: Easing.OutCubic }
            NumberAnimation { target: pile; property: "opacity"; from: bigView.dir === 0 ? 0 : 1; to: 1; duration: 180 }
            NumberAnimation { target: pile; property: "scale"; from: bigView.dir === 0 ? 0.92 : 1; to: 1; duration: 200; easing.type: Easing.OutCubic }
        }
    }
    // a stack left alone for a moment goes back to the rail, its front tab the one you dealt to
    Timer { id: idle; interval: 1800; onTriggered: bigView.commit() }
    Timer {
        id: closeBig; interval: 400
        onTriggered: if (bigView.mode === "hover" && !bigView.overMe && !(bigView.owner && bigView.owner.hovering)) bigView.shown = false
    }
    // ---- one Haiku tab ---------------------------------------------------------
    component HaikuTab: Item {
        id: tab
        property string title: ""
        property var icon
        property bool active: false
        property bool minimized: false
        property bool attention: false
        property bool hovered: false
        property int stackN: 0                      // > 1: a stack of that many windows (drawn as up to three tabs)
        property int pid: 0
        property string appName: ""
        property string launcher: ""
        property real jobProgress: -1               // downloads, copies
        property real mediaProgress: -1             // the window's track or video
        readonly property int layers: stackN > 1 ? Math.min(stackN, 3) - 1 : 0
        readonly property color base: attention ? root.attentionTab : active ? root.activeTab
                                     : minimized ? root.hiddenTab
                                     : hovered ? Qt.lighter(root.inactiveTab, 1.03) : root.inactiveTab
        width: root.tabW
        height: root.railH

        // the windows behind, each a step further from the screen edge
        Repeater {
            model: tab.layers
            delegate: TabFace {
                required property int index
                readonly property int k: tab.layers - index        // farthest first
                x: 3 * k
                y: face.y + (root.atTop ? 2 * k : -2 * k)
                width: face.width; height: face.height
                color: root.tint(root.inactiveTab, 1.06 + 0.03 * k)
                hasBevel: false
            }
        }
        TabFace {
            id: face
            width: parent.width - 3 * tab.layers
            height: root.tabH - 2 * tab.layers
            y: root.atTop ? 2 : root.railH - 2 - height
            color: tab.base
            active: tab.active

            // job progress fills the tab from the left; media progress runs along its edge
            Rectangle {
                visible: tab.jobProgress >= 0
                x: 1; y: 1; height: parent.height - 2
                width: Math.round((parent.width - 2) * Math.max(0, Math.min(1, tab.jobProgress)))
                color: Qt.rgba(0.31, 0.49, 0.91, 0.35)
            }
            Rectangle {
                visible: tab.mediaProgress >= 0
                x: 1; height: 2
                y: root.atTop ? 1 : parent.height - 3
                width: Math.round((parent.width - 2) * Math.max(0, Math.min(1, tab.mediaProgress)))
                color: tab.active ? "#7a5c00" : "#555555"
            }

            Kirigami.Icon {
                id: ic
                x: Math.round(root.tabH * 0.28); anchors.verticalCenter: parent.verticalCenter
                width: Math.min(root.tabIcon, parent.height - 4); height: width
                source: tab.icon
                opacity: tab.minimized ? 0.5 : 1
            }
            Speaker {
                id: tabSpeaker
                anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                width: Math.min(root.tabIcon, parent.height - 4) + 2; height: width
                pid: tab.pid; appName: tab.appName; launcher: tab.launcher
            }
            // how many windows are in the stack
            Rectangle {
                id: badge
                visible: tab.stackN > 1
                anchors { right: tabSpeaker.visible ? tabSpeaker.left : parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                height: Math.round(parent.height * 0.62); width: Math.max(height, countText.implicitWidth + 8)
                radius: height / 2
                color: Qt.rgba(0, 0, 0, tab.active ? 0.18 : 0.12)
                Text {
                    id: countText
                    anchors.centerIn: parent
                    text: tab.stackN
                    font.pixelSize: Math.max(9, Math.round(root.tabFont * 0.85)); font.bold: true
                    color: tab.active ? "#000000" : "#505050"
                }
            }
            Text {
                anchors { left: ic.right; leftMargin: Math.round(root.tabH * 0.25)
                          right: badge.visible ? badge.left : tabSpeaker.visible ? tabSpeaker.left : parent.right
                          rightMargin: 6; verticalCenter: parent.verticalCenter }
                text: tab.title
                elide: Text.ElideRight
                font.pixelSize: root.tabFont
                font.bold: true
                color: tab.minimized ? "#8a8a8a" : tab.active ? "#000000" : "#505050"
            }
            // the pulse before something happens (preview, raise under a dragged file)
            Rectangle {
                id: glow
                anchors.fill: parent
                color: "#ffffff"
                opacity: 0
            }
        }
        function pulse() { pulseAnim.restart(); }
        SequentialAnimation {
            id: pulseAnim
            NumberAnimation { target: glow; property: "opacity"; from: 0; to: 0.55; duration: 160; easing.type: Easing.OutQuad }
            NumberAnimation { target: glow; property: "opacity"; to: 0; duration: 320; easing.type: Easing.InQuad }
        }
    }
    // the tab body, painted like org.haiku.decoration's paintTab, but closed on all four sides
    component TabFace: Rectangle {
        id: tf
        property bool active: false
        property bool hasBevel: true
        readonly property color dark: root.tint(color, active ? 1.4 : 1.35)
        gradient: Gradient {
            GradientStop { position: 0; color: root.tint(tf.color, tf.active ? 0.45 : 0.6) }
            GradientStop { position: 1; color: tf.color }
        }
        border.color: dark
        Rectangle { visible: tf.hasBevel; x: 1; y: 1; width: parent.width - 2; height: 1; color: root.tint(tf.color, 0.2) }
        Rectangle { visible: tf.hasBevel; x: 1; y: 1; width: 1; height: parent.height - 2; color: root.tint(tf.color, 0.2) }
        Rectangle { visible: tf.hasBevel; x: parent.width - 2; y: 2; width: 1; height: parent.height - 3; color: root.tint(tf.color, 1.12) }
        Rectangle { visible: tf.hasBevel; x: 2; y: parent.height - 2; width: parent.width - 4; height: 1; color: root.tint(tf.color, 1.12) }
    }

    fullRepresentation: Item {
        id: rail
        Layout.fillWidth: root.fillMode && !root.dockMode
        Layout.preferredWidth: root.dockMode ? macDock.width : lead.width + (root.fillMode ? 400 : root.tabsWidth)
        Layout.minimumWidth: root.dockMode ? macDock.width : lead.width + 120
        Layout.maximumWidth: root.dockMode ? macDock.width : -1
        MacDock { id: macDock; visible: root.dockMode }
        MouseArea {      // an empty part of the rail: right-click for the rail's menu
            anchors.fill: parent
            z: -1
            enabled: !root.dockMode
            acceptedButtons: Qt.RightButton
            onClicked: root.openRailMenu(rail)
        }
        Layout.fillHeight: true
        onHeightChanged: if (height >= 16) root.railH = Math.round(height)
        Component.onCompleted: { root.appRep = appRep; root.tabsArea = tabsArea; root.lead = lead; root.railItem = rail; root.scheduleRelayout(); }

        Row {
            id: lead
            visible: !root.dockMode
            height: parent.height
            spacing: Math.round(root.railH * 0.33)
            leftPadding: 6

            WorkspaceIcon {
                id: wsIcon
                visible: Plasmoid.configuration.showWorkspaces && vdi.numberOfDesktops > 1
                anchors.verticalCenter: parent.verticalCenter
            }
            Dock { id: dock; anchors.verticalCenter: parent.verticalCenter }
        }

        // ---- window tabs ----
        Item {
            id: tabsArea
            anchors { left: lead.right; leftMargin: Math.round(root.railH * 0.33); right: parent.right; top: parent.top; bottom: parent.bottom }
            clip: true
            visible: !root.dockMode
            onWidthChanged: root.scheduleRelayout()

            Row {
                spacing: root.gap
                height: parent.height
                Repeater {
                    id: appRep
                    model: tasks
                    onItemAdded: root.scheduleRelayout()
                    onItemRemoved: root.scheduleRelayout()
                    delegate: Row {
                        id: app
                        required property int index
                        required property var model
                        readonly property bool multi: !!model.IsGroupParent
                        readonly property int childCount: model.ChildCount || 0
                        readonly property string appKey: model.AppId || model.AppName || ("row" + index)
                        readonly property bool isStack: multi && !!root.stacked[appKey]
                        readonly property int front: Math.min(Math.max(0, root.stackFront[appKey] || 0), Math.max(0, childCount - 1))
                        spacing: root.gap
                        height: parent.height
                        onChildCountChanged: root.scheduleRelayout()
                        onMultiChanged: root.scheduleRelayout()

                        // an app with one window: its row is the window
                        HaikuTab {
                            id: single
                            visible: !app.multi
                            title: app.model.display || app.model.AppName || ""
                            icon: app.model.decoration
                            active: !!app.model.IsActive
                            minimized: !!app.model.IsMinimized
                            attention: !!app.model.IsDemandingAttention
                            hovered: singleMa.containsMouse
                            pid: app.model.AppPid || 0
                            appName: app.model.AppName || ""
                            launcher: String(app.model.LauncherUrlWithoutIcon || "")
                            jobProgress: root.progressOf(launcher)
                            mediaProgress: root.mediaOf(pid, appName, launcher, root.playersRev, mediaTick.n)
                            TabMouse {
                                id: singleMa
                                tab: single
                                idx: root.appIndex(app.index); row: app.index; child: -1
                                isActive: single.active; isMinimized: single.minimized
                            }
                        }

                        // an app with several windows: a tab per window, or one stack
                        DelegateModel {
                            id: windows
                            model: tasks
                            rootIndex: tasks.makeModelIndex(app.index)
                            delegate: HaikuTab {
                                id: wt
                                required property int index
                                required property var model
                                visible: !app.isStack || index === app.front
                                stackN: app.isStack ? app.childCount : 0
                                title: model.display || ""
                                icon: model.decoration
                                active: !!model.IsActive
                                minimized: !!model.IsMinimized
                                attention: !!model.IsDemandingAttention
                                hovered: wtMa.containsMouse
                                pid: model.AppPid || 0
                                appName: model.AppName || ""
                                launcher: String(model.LauncherUrlWithoutIcon || "")
                                jobProgress: root.progressOf(launcher)
                                mediaProgress: root.mediaOf(pid, appName, launcher, root.playersRev, mediaTick.n)
                                onActiveChanged: if (active) root.setFront(app.appKey, index)
                                Component.onCompleted: if (active) root.setFront(app.appKey, index)
                                TabMouse {
                                    id: wtMa
                                    tab: wt
                                    idx: root.windowIndex(app.index, wt.index); row: app.index; child: wt.index
                                    isActive: wt.active; isMinimized: wt.minimized
                                    stackKey: app.isStack ? app.appKey : ""
                                    stackFront: app.front
                                    childCount: app.childCount
                                }
                            }
                        }
                        Repeater { model: app.multi ? windows : null }
                    }
                }
            }
        }
        Connections {   // scripted testing, see main.xml
            target: Plasmoid.configuration
            // from kdeskbar-ctl (the trackpad gestures): "mission,<stamp>" or "expose,<stamp>"
            function onRequestChanged() {
                const what = String(Plasmoid.configuration.request || "").split(",")[0];
                if (what) mc.request(what);
            }
            function onTestHookChanged() {
                const h = String(Plasmoid.configuration.testHook || "");
                if (!h) return;
                const [what, arg] = h.split(":");
                const row = Number(arg || 0);
                const it = appRep.itemAt(row);
                let anchor = tabsArea;
                if (it) for (let c = 0; c < it.children.length; ++c) if (it.children[c].visible && it.children[c].width > 0) { anchor = it.children[c]; break; }
                if (what === "expose") bigView.showWindow(anchor, row, -1);
                else if (what === "appexpose") root.appExpose(row);
                else if (what === "menu") root.openTabMenu(anchor, row, -1);
                else if (what === "railmenu") root.openRailMenu(wsIcon);
                else if (what === "dockmenu") root.openDockSettings(macDock);
                else if (what === "shuffle" && it) bigView.step(row, it.appKey, it.front, 1);
                else if (what === "stack" && it) bigView.openStack(row, it.appKey, it.front);
                else if (what === "reveal") bigView.reveal();
                else if (what === "workspaces") wsGrow.open(wsIcon);
                else if (what === "mag") dock.magTest(Number(arg || 0));
                else if (what === "docklaunch") { const i = Number(arg); root.launch(i); root.macBounce = root.launcherUrl(i); macBounceAnim.restart(); }
                else if (what === "dockmag") { root.macOriginX = macDock.mapToGlobal(0, 0).x - Screen.virtualX; root.macMouse = Number(arg || 0); root.macHover = arg !== "off"; }
                else if (what === "favs") dock.cycle("favorites", Number(arg || 1));
                else if (what === "running") dock.cycle("running", Number(arg || 1));
                else if (what === "mission") { mc.barPinned = false; mc.request("mission"); }
                else if (what === "mczoom") { const w = mc.wins[row]; if (w) { mc.hot = w.uuid; mc.zoom = true; } }
                else if (what === "missionbar") { mc.barPinned = true; mc.openMission(); }
                else if (what === "close") { mc.shown = false; mc.t = 0; bigView.shown = false; wsGrow.shown = false; haikuMenu.visible = false; root.magOn = false; }
            }
        }
    }
    // media progress for a window whose player is playing (or paused) a track with a length
    QtObject { id: mediaTick; property int n: 0 }
    Timer { interval: 1000; repeat: true; running: players.count > 0; onTriggered: mediaTick.n++ }
    function mediaOf(pid, appName, launcher, rev, tick) {
        const p = playerFor(pid, appName, launcher);
        if (!p || !(p.length > 0) || p.playbackStatus === Mpris.PlaybackStatus.Stopped) return -1;
        return Math.max(0, Math.min(1, p.position / p.length));
    }

    // mouse handling shared by every tab
    component TabMouse: MouseArea {
        id: tm
        property Item tab
        property var idx
        property int row: -1
        property int child: -1
        property bool isActive: false
        property bool isMinimized: false
        property int childCount: 1
        property string stackKey: ""            // set when this tab fronts a stack
        property int stackFront: 0
        property real wheelAcc: 0
        readonly property bool hovering: containsMouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        drag.target: dragProxy
        drag.threshold: 8
        property bool held: false
        onPressed: { hoverTimer.stop(); held = false; }
        // press and hold (touch has no hover): a stack's pile, a tab's preview
        pressAndHoldInterval: 550
        onPressAndHold: (mouse) => {
            if (mouse.button !== Qt.LeftButton) return;
            held = true;
            if (tm.stackKey) bigView.openStack(tm.row, tm.stackKey, tm.stackFront);
            else bigView.showWindow(tm, tm.row, tm.child);
        }
        onClicked: (mouse) => {
            if (tm.held) { tm.held = false; return; }
            bigView.hideHover();
            // middle-click, or Ctrl + right-click: App Exposé; right-click: the menu;
            // left-click on a stack: the pile's top window, or with no pile showing, the front window
            const expose = mouse.button === Qt.MiddleButton
                || (mouse.button === Qt.RightButton && (mouse.modifiers & Qt.ControlModifier));
            if (expose) { bigView.commit(); root.appExpose(tm.row); return; }
            if (mouse.button === Qt.RightButton) {
                bigView.commit();
                root.openTabMenu(tm.tab, tm.row, tm.stackKey ? -1 : tm.child);
                return;
            }
            if (tm.stackKey && bigView.shown && bigView.mode === "stack" && bigView.key === tm.stackKey) { bigView.reveal(); return; }
            if (bigView.shown && bigView.mode === "stack") bigView.commit();
            if (tm.stackKey) tasks.requestActivate(root.windowIndex(tm.row, tm.stackFront));   // a stack: its front window
            else root.activateOrMinimize(tm.idx, tm.isActive, tm.isMinimized);
        }
        // hover: wait, pulse, then show the live preview (all of a stack's windows)
        onContainsMouseChanged: {
            if (containsMouse) {
                if (!tm.stackKey && bigView.shown && bigView.mode === "hover" && bigView.owner !== tm) { bigView.showWindow(tm, tm.row, tm.child); return; }
                hoverTimer.restart();
            } else {
                hoverTimer.stop();
                if (bigView.owner === tm) bigView.maybeClose();
            }
        }
        Timer {
            id: hoverTimer
            interval: Plasmoid.configuration.hoverDelay
            onTriggered: {
                if (!tm.containsMouse || (bigView.shown && bigView.mode === "stack") || haikuMenu.visible) return;
                tm.tab.pulse();
                openLater.restart();
            }
        }
        Timer {
            id: openLater; interval: 260
            onTriggered: {
                if (!tm.containsMouse) return;
                if (tm.stackKey) bigView.openStack(tm.row, tm.stackKey, tm.stackFront);   // the stack, as a pile
                else bigView.showWindow(tm, tm.row, tm.child);
            }
        }
        // a stack: the wheel shuffles through its windows' previews
        onWheel: (w) => {
            if (!tm.stackKey) { w.accepted = false; return; }
            hoverTimer.stop();
            tm.wheelAcc += w.angleDelta.y;
            if (Math.abs(tm.wheelAcc) < 120) return;
            const d = tm.wheelAcc < 0 ? 1 : -1;
            tm.wheelAcc = 0;
            bigView.step(tm.row, tm.stackKey, tm.stackFront, d);
        }
        // drag the tab onto the workspaces icon to move its window
        Item {
            id: dragProxy
            Drag.active: tm.drag.active
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.MoveAction
            Drag.mimeData: ({ [root.windowMime]: tm.row + "," + (tm.stackKey ? "all" : tm.child) })
            Drag.onDragFinished: { dragProxy.x = 0; dragProxy.y = 0; }
        }
        // a file dragged over the tab: pulse, then bring the window forward to drop into
        DropArea {
            anchors.fill: parent
            onEntered: (ev) => { if (!ev.keys || ev.keys.indexOf(root.windowMime) < 0) { tm.tab.pulse(); raiseTimer.restart(); } }
            onExited: raiseTimer.stop()
            onDropped: (ev) => { raiseTimer.stop(); if (ev.hasUrls) tasks.requestOpenUrls(root.appIndex(tm.row), ev.urls); }
            Timer { id: raiseTimer; interval: 650; onTriggered: tasks.requestActivate(tm.idx) }
        }
    }
}
