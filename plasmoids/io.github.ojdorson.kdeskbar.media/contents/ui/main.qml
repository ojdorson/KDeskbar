// Media strip (Concept B): what's playing, a live level meter, PipeWire's real latency.
// Styles: strip (Deskbar), icon (one small icon that swells with the sound), tab (Tab Rail).
// Every style: click = play/pause, wheel = output volume, right-click = audio options.
// The icon and tab show a live preview on hover. Takes no space while nothing is playing or paused.
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.private.mpris as Mpris
import org.kde.plasma.private.volume as PA
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import org.kde.pipewire as PipeWire

PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    // ---- style ----
    readonly property bool horizontal: Plasmoid.formFactor === PlasmaCore.Types.Horizontal
    readonly property bool atTop: Plasmoid.location === PlasmaCore.Types.TopEdge
    readonly property int styleSetting: Plasmoid.configuration.style      // 0 auto, 1 strip, 2 icon, 3 tab, 4 preview
    readonly property string style: styleSetting === 1 ? "strip" : styleSetting === 2 ? "icon"
                                  : styleSetting === 3 ? "tab" : styleSetting === 4 ? "preview"
                                  : (horizontal ? "tab" : "strip")
    // in the capsule or the Deskbar, the icon and the live preview are one click apart
    function setDeskbarStyle(st) { Plasmoid.configuration.style = st; Plasmoid.configuration.capsuleStyle = st; }

    // ---- player ----
    Mpris.Mpris2Model { id: mpris }
    readonly property var player: mpris.currentPlayer
    readonly property bool playing: !!player && player.playbackStatus === Mpris.PlaybackStatus.Playing
    readonly property bool active: !!player && (playing || player.playbackStatus === Mpris.PlaybackStatus.Paused)
    readonly property string title: player ? (player.track || player.identity || "") : ""
    readonly property string artist: player ? (player.artist || "") : ""
    readonly property real progress: (player && player.length > 0)
                                     ? Math.min(1, Math.max(0, player.position / player.length)) : -1
    readonly property string playerIcon: player ? (player.iconName || player.desktopEntry || "media-playback-start")
                                                : "media-playback-start"

    Plasmoid.status: active ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.PassiveStatus

    Timer {   // MPRIS positions are only fetched on request
        interval: 1000; repeat: true; running: root.playing
        onTriggered: if (root.player) root.player.updatePosition()
    }

    // ---- output: level, volume, devices ----
    readonly property var sink: PA.PreferredDevice.sink
    readonly property int normalVolume: 65536
    readonly property int volumePercent: sink ? Math.round(100 * sink.volume / normalVolume) : 0
    PA.VolumeMonitor { id: level; target: root.playing ? root.sink : null }
    PA.SinkModel { id: sinks }
    Instantiator {
        id: sinkList
        model: sinks
        delegate: QtObject { required property var model; readonly property var obj: model.PulseObject }
    }
    function changeVolume(steps) {
        if (!sink) return;
        const v = Math.max(0, Math.min(normalVolume, sink.volume + steps * normalVolume * 0.05));
        sink.volume = Math.round(v);
        if (steps > 0 && sink.muted) sink.muted = false;
    }

    // level history (newest last) and a smoothed "pulse" for the icon style.
    // The monitor reads after the output volume, so it uses auto-gain: each sample in dB
    // against a slowly decaying recent peak, over a 30 dB range.
    readonly property int historySize: 96
    property var levels: []
    property real peak: 0.002
    property real pulse: 0
    Timer {
        interval: 70; repeat: true; running: root.playing && root.active
        onTriggered: {
            const raw = Math.max(0, Math.min(1, level.volume || 0));
            root.peak = Math.max(raw, root.peak * 0.995, 0.002);
            const db = raw > 0 ? 20 * Math.log10(raw / root.peak) : -99;
            const v = Math.max(0, Math.min(1, (db + 30) / 30));
            const a = root.levels.slice(Math.max(0, root.levels.length - root.historySize + 1));
            a.push(v);
            root.levels = a;
            root.pulse = Math.max(v, root.pulse * 0.82);
        }
    }
    onPlayingChanged: if (!playing) pulse = 0

    // ---- real latency: the running PipeWire driver's quantum / rate ----
    property string latency: ""
    function parseLatency(out) {
        const lines = out.split("\n");
        let start = 0;
        for (let i = 0; i < lines.length; i++) if (/^S\s+ID\s+QUANT/.test(lines[i])) start = i + 1;  // last sample
        const want = root.sink ? root.sink.name : "";
        let best = null;
        for (let i = start; i < lines.length; i++) {
            const m = lines[i].match(/^R\s+\d+\s+(\d+)\s+(\d+)\s+.*?\s(\+ )?(\S+)\s*$/);
            if (!m || m[3] || +m[1] === 0 || +m[2] === 0) continue;   // running drivers only
            const ms = 1000 * (+m[1]) / (+m[2]);
            if (m[4] === want) { best = ms; break; }
            if (best === null) best = ms;
        }
        if (best === null) return "";
        return (best < 10 ? best.toFixed(1) : Math.round(best)) + " ms";
    }
    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            if (source.indexOf("pw-top") === 0) root.latency = root.parseLatency(data["stdout"] || "");
            disconnectSource(source);
        }
        function run(cmd) { connectSource(cmd); }
    }
    Timer {
        interval: 5000; repeat: true; triggeredOnStart: true; running: root.playing
        onTriggered: exec.run("pw-top -b -n 2")
    }

    // ---- the player's window, for the live preview ----
    TaskManager.TasksModel {
        id: windows
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterHidden: false
    }
    property string playerWindow: ""
    Timer { interval: 3000; repeat: true; triggeredOnStart: true; running: root.active; onTriggered: root.findPlayerWindow() }
    // only ever assign the final answer: clearing it first would restart the live stream
    function findPlayerWindow() {
        let found = "";
        if (player) {
            const pids = [player.instancePid, player.kdePid].filter(p => p > 0);
            for (let i = 0; i < windows.count && !found; ++i) {
                const idx = windows.makeModelIndex(i);
                if (pids.indexOf(windows.data(idx, TaskManager.AbstractTasksModel.AppPid)) < 0) continue;
                if (windows.data(idx, TaskManager.AbstractTasksModel.IsMinimized)) continue;
                const ids = windows.data(idx, TaskManager.AbstractTasksModel.WinIdList);
                if (ids && ids.length) found = String(ids[0]);
            }
        }
        if (found !== root.playerWindow) root.playerWindow = found;
    }

    // ---- right-click: audio options ----
    Component { id: menuItemComp; PlasmaExtras.MenuItem {} }
    Component { id: separatorComp; PlasmaExtras.MenuItem { separator: true } }
    Component {
        id: menuComp
        PlasmaExtras.Menu {
            placement: !root.horizontal ? PlasmaExtras.Menu.LeftPosedTopAlignedPopup
                     : root.atTop ? PlasmaExtras.Menu.BottomPosedLeftAlignedPopup
                                  : PlasmaExtras.Menu.TopPosedLeftAlignedPopup
            onStatusChanged: if (status === PlasmaExtras.Menu.Closed) Qt.callLater(destroy)
        }
    }
    function addItem(menu, text, icon, action, checked) {
        const it = menuItemComp.createObject(menu, { text: text, icon: icon });
        if (checked !== undefined) { it.checkable = true; it.checked = checked; }
        it.clicked.connect(action);
        menu.addMenuItem(it);
        return it;
    }
    function openMenu(visualParent) {
        const menu = menuComp.createObject(visualParent, { visualParent: visualParent });
        const p = root.player;
        if (p) {
            addItem(menu, root.playing ? "Pause" : "Play", root.playing ? "media-playback-pause" : "media-playback-start",
                    () => p.PlayPause());
            if (p.canGoPrevious) addItem(menu, "Previous", "media-skip-backward", () => p.Previous());
            if (p.canGoNext) addItem(menu, "Next", "media-skip-forward", () => p.Next());
            if (p.canRaise) addItem(menu, "Show " + (p.identity || "Player"), "window", () => p.Raise());
            menu.addMenuItem(separatorComp.createObject(menu));
        }
        if (root.sink) {
            const s = root.sink;
            addItem(menu, "Mute", "audio-volume-muted", () => { s.muted = !s.muted; }, !!s.muted);
        }
        if (sinkList.count > 1) {
            menu.addMenuItem(separatorComp.createObject(menu));
            for (let i = 0; i < sinkList.count; ++i) {
                const o = sinkList.objectAt(i) ? sinkList.objectAt(i).obj : null;
                if (!o) continue;
                addItem(menu, o.description || o.name, "audio-card", () => { o.default = true; }, !!o.default);
            }
        }
        menu.addMenuItem(separatorComp.createObject(menu));
        if (root.style === "icon" || root.style === "preview") {
            addItem(menu, "Show as Pulsing Icon", "audio-volume-high", () => root.setDeskbarStyle(2), root.style === "icon");
            addItem(menu, "Show as Live Preview", "video-display", () => root.setDeskbarStyle(4), root.style === "preview");
            menu.addMenuItem(separatorComp.createObject(menu));
        }
        if (root.style === "tab") {
            addItem(menu, "Picture in Picture: Off", "view-hidden", () => { Plasmoid.configuration.pip = 0; }, Plasmoid.configuration.pip === 0);
            addItem(menu, "Picture in Picture: Small", "view-preview", () => { Plasmoid.configuration.pip = 1; }, Plasmoid.configuration.pip === 1);
            addItem(menu, "Picture in Picture: Twice the Rail", "view-preview", () => { Plasmoid.configuration.pip = 2; }, Plasmoid.configuration.pip === 2);
            menu.addMenuItem(separatorComp.createObject(menu));
        }
        addItem(menu, "Sound Settings\u2026", "audio-volume-high", () => exec.run("kcmshell6 kcm_pulseaudio"));
        menu.openRelative();
    }

    // shared mouse handling
    component Controls: MouseArea {
        id: ctl
        property real acc: 0
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: (mouse) => {
            if (mouse.button === Qt.RightButton) root.openMenu(ctl);
            else if (mouse.button === Qt.MiddleButton) { if (root.player && root.player.canRaise) root.player.Raise(); }
            else if (root.player) root.player.PlayPause();
        }
        onWheel: (w) => {
            ctl.acc += w.angleDelta.y;
            while (Math.abs(ctl.acc) >= 120) { root.changeVolume(ctl.acc > 0 ? 1 : -1); ctl.acc -= (ctl.acc > 0 ? 120 : -120); }
        }
        onContainsMouseChanged: if (containsMouse) root.findPlayerWindow()
    }

    // a scrolling level meter: the newest `count` samples
    component Wave: Item {
        id: wave
        property int barW: 2
        property int gapW: 1
        property color on: "#ffb400"
        readonly property int count: Math.max(4, Math.floor((width + gapW) / (barW + gapW)))
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: wave.gapW
            Repeater {
                model: wave.count
                delegate: Rectangle {
                    required property int index
                    readonly property int off: wave.count - root.levels.length
                    readonly property real v: index >= off ? root.levels[index - off] : 0
                    width: wave.barW
                    height: Math.max(2, Math.round(v * wave.height))
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    color: root.playing ? wave.on : "#888888"
                }
            }
        }
    }

    // hover preview for the icon and tab styles
    component Preview: Item {
        implicitWidth: 300
        implicitHeight: col.implicitHeight
        Column {
            id: col
            width: parent.width
            spacing: 6
            Item {
                id: thumbBox
                width: parent.width
                height: (root.playerWindow || artImg.status === Image.Ready) ? 168 : 0
                visible: height > 0
                Rectangle { anchors.fill: parent; color: "#111111" }
                TaskManager.ScreencastingRequest { id: cast; uuid: root.playerWindow }
                PipeWire.PipeWireSourceItem {
                    id: live
                    anchors.fill: parent
                    visible: !!root.playerWindow && cast.nodeId > 0
                    nodeId: cast.nodeId
                }
                Image {
                    id: artImg
                    anchors.fill: parent
                    visible: !live.ready
                    source: root.player ? (root.player.artUrl || "") : ""
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                }
            }
            Text {
                width: parent.width; elide: Text.ElideRight
                text: root.title; font.bold: true; font.pixelSize: 13
                color: Kirigami.Theme.textColor
            }
            Text {
                width: parent.width; elide: Text.ElideRight
                visible: text !== ""
                text: [root.artist, root.player ? root.player.identity : ""].filter(s => s).join(" · ")
                font.pixelSize: 11; color: Kirigami.Theme.textColor; opacity: 0.75
            }
            Rectangle {
                width: parent.width; height: 44
                color: "#2b2b2b"; border.color: "#111111"
                Wave { anchors.fill: parent; anchors.margins: 6; barW: 2; gapW: 1 }
            }
            Rectangle {
                visible: root.progress >= 0
                width: parent.width; height: 3; color: "#555555"
                Rectangle { width: parent.width * Math.max(0, root.progress); height: parent.height; color: "#ffb400" }
            }
            Text {
                width: parent.width
                text: "Volume " + root.volumePercent + "%" + (root.sink && root.sink.muted ? " (muted)" : "")
                      + (root.latency ? " · latency " + root.latency : "")
                font.pixelSize: 10; font.family: "monospace"
                color: Kirigami.Theme.textColor; opacity: 0.7
            }
            Text {
                width: parent.width; wrapMode: Text.WordWrap
                text: "Click: play/pause · Scroll: volume · Right-click: audio options"
                font.pixelSize: 10; color: Kirigami.Theme.textColor; opacity: 0.55
            }
        }
    }

    fullRepresentation: Item {
        id: rep
        // size per style; nothing while nothing is playing or paused
        readonly property int stripH: 64
        Layout.fillWidth: !root.horizontal
        Layout.preferredWidth: !root.horizontal ? -1 : (!root.active ? 0 : root.style === "icon" ? 30
                                                        : root.style === "preview" ? Math.round(height * 16 / 9) + 4 : Math.round(height * 7))
        Layout.minimumWidth: !root.horizontal ? (root.active ? 30 : 0) : Layout.preferredWidth
        Layout.maximumWidth: !root.horizontal ? -1 : Layout.preferredWidth
        Layout.preferredHeight: root.horizontal ? -1 : (!root.active ? 0 : root.style === "strip" ? stripH
                                                        : root.style === "preview" ? Math.round(width * 9 / 16) + 4 : 32)
        Layout.minimumHeight: Layout.preferredHeight
        Layout.maximumHeight: Layout.preferredHeight
        Layout.fillHeight: root.horizontal
        visible: root.active

        Loader {
            anchors.fill: parent
            sourceComponent: root.style === "icon" ? iconStyle : root.style === "tab" ? tabStyle
                           : root.style === "preview" ? previewStyle : stripStyle
        }
    }

    // ---------------------------------------------------------------- strip
    Component {
        id: stripStyle
        Item {
            PlasmaCore.ToolTipArea {
                anchors.fill: parent
                mainText: root.title
                subText: [root.artist, root.player ? root.player.identity : "",
                          "volume " + root.volumePercent + "%",
                          root.latency ? "latency " + root.latency : ""].filter(s => s).join(" · ")
            }
            Rectangle {
                id: box
                anchors { fill: parent; leftMargin: 6; rightMargin: 6; topMargin: 2; bottomMargin: 6 }
                color: "#2b2b2b"
                border.color: "#111111"
                Controls { }   // under the buttons, so they keep their own clicks

                Text {
                    id: titleText
                    anchors { left: parent.left; leftMargin: 8; right: latencyText.left; rightMargin: 6; top: parent.top; topMargin: 6 }
                    text: root.title
                    color: "#eeeeee"
                    font.bold: true
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
                Text {
                    id: latencyText
                    anchors { right: parent.right; rightMargin: 8; baseline: titleText.baseline }
                    text: root.latency
                    color: "#bbbbbb"
                    font.family: "monospace"
                    font.pixelSize: 10
                }
                Wave {
                    id: bars
                    anchors { left: parent.left; leftMargin: 8; right: buttons.left; rightMargin: 8
                              top: titleText.bottom; topMargin: 6 }
                    height: 18
                }
                Rectangle {
                    visible: root.progress >= 0
                    anchors { left: bars.left; right: bars.right; top: bars.bottom; topMargin: 5 }
                    height: 2
                    color: "#555555"
                    Rectangle { width: parent.width * Math.max(0, root.progress); height: parent.height; color: "#ffb400" }
                }
                Row {
                    id: buttons
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: bars.verticalCenter }
                    spacing: 2
                    Btn {
                        shown: !!root.player && root.player.canGoPrevious
                        onActivated: root.player.Previous()
                        Shape {
                            anchors.fill: parent
                            ShapePath { fillColor: "#eeeeee"; strokeColor: "transparent"
                                startX: 12; startY: 1; PathLine { x: 4; y: 6 } PathLine { x: 12; y: 11 } PathLine { x: 12; y: 1 } }
                            ShapePath { fillColor: "#eeeeee"; strokeColor: "transparent"
                                startX: 1; startY: 1; PathLine { x: 3; y: 1 } PathLine { x: 3; y: 11 } PathLine { x: 1; y: 11 } }
                        }
                    }
                    Btn {
                        shown: !!root.player && (root.playing ? root.player.canPause : root.player.canPlay)
                        onActivated: root.player.PlayPause()
                        PlayPauseGlyph { anchors.fill: parent }
                    }
                    Btn {
                        shown: !!root.player && root.player.canGoNext
                        onActivated: root.player.Next()
                        Shape {
                            anchors.fill: parent
                            ShapePath { fillColor: "#eeeeee"; strokeColor: "transparent"
                                startX: 0; startY: 1; PathLine { x: 8; y: 6 } PathLine { x: 0; y: 11 } PathLine { x: 0; y: 1 } }
                            ShapePath { fillColor: "#eeeeee"; strokeColor: "transparent"
                                startX: 9; startY: 1; PathLine { x: 11; y: 1 } PathLine { x: 11; y: 11 } PathLine { x: 9; y: 11 } }
                        }
                    }
                }
            }
        }
    }

    component Btn: Item {
        id: btn
        property bool shown: true
        signal activated()
        default property alias content: holder.data
        visible: shown
        width: 18; height: 18
        Rectangle { anchors.fill: parent; color: ma.containsMouse ? "#444444" : "transparent"; radius: 2 }
        Item { id: holder; anchors.centerIn: parent; width: 12; height: 12 }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: btn.activated() }
    }
    component PlayPauseGlyph: Item {
        Rectangle { visible: root.playing; x: 2; y: 1; width: 3; height: 10; color: "#eeeeee" }
        Rectangle { visible: root.playing; x: 7; y: 1; width: 3; height: 10; color: "#eeeeee" }
        Shape {
            visible: !root.playing
            anchors.fill: parent
            ShapePath { fillColor: "#ffb400"; strokeColor: "transparent"
                startX: 2; startY: 0; PathLine { x: 12; y: 6 } PathLine { x: 2; y: 12 } PathLine { x: 2; y: 0 } }
        }
    }

    // ----------------------------------------------------------------- icon
    Component {
        id: iconStyle
        Item {
            // a soft swell behind the icon, following the sound
            Rectangle {
                anchors.centerIn: parent
                width: 22 + 10 * root.pulse; height: width; radius: width / 2
                color: "#ffb400"
                opacity: root.playing ? 0.15 + 0.45 * root.pulse : 0
                Behavior on width { NumberAnimation { duration: 90 } }
            }
            Kirigami.Icon {
                anchors.centerIn: parent
                width: 22; height: 22
                source: root.playerIcon
                scale: root.playing ? 1 + 0.18 * root.pulse : 0.92
                opacity: root.playing ? 1 : 0.6
                Behavior on scale { NumberAnimation { duration: 90 } }
            }
            Controls { id: iconMouse }
            PlasmaCore.ToolTipArea {
                anchors.fill: parent
                interactive: false
                mainItem: Preview { }
            }
        }
    }

    // ------------------------------------------------------------------ tab
    Component {
        id: tabStyle
        Item {
            id: tabItem
            Component.onCompleted: root.pipAnchor = tabItem
            Component.onDestruction: if (root.pipAnchor === tabItem) root.pipAnchor = null
            Rectangle {
                id: face
                x: 3; width: parent.width - 6
                height: parent.height - 4
                y: 2
                color: "#2b2b2b"
                border.color: "#111111"
                Rectangle { x: 1; y: 1; width: parent.width - 2; height: 1; color: "#4a4a4a" }
                Rectangle {     // where the track is
                    visible: root.progress >= 0
                    x: 1; height: 2; y: root.atTop ? 1 : parent.height - 3
                    width: Math.round((parent.width - 2) * Math.max(0, root.progress))
                    color: "#ffb400"
                }
                Kirigami.Icon {
                    id: tic
                    x: 6; anchors.verticalCenter: parent.verticalCenter
                    width: Math.round(face.height * 0.62); height: width
                    source: root.playerIcon
                    scale: root.playing ? 1 + 0.15 * root.pulse : 1
                }
                Text {
                    id: tt
                    anchors { left: tic.right; leftMargin: 6; right: tw.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    text: root.title
                    elide: Text.ElideRight
                    color: "#eeeeee"; font.bold: true; font.pixelSize: Math.max(11, Math.round(face.height * 0.45))
                }
                Wave {
                    id: tw
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    width: 54; height: Math.round(face.height * 0.55)
                }
            }
            Controls { }
            PlasmaCore.ToolTipArea {
                anchors.fill: parent
                interactive: false
                mainItem: Preview { }
            }
        }
    }

    // ---------------------------------------------------------- picture in picture
    // the bottom rail's media tab can float a tiny live picture above itself:
    // as tall as the rail, or twice that. Click it to bring the player forward.
    property Item pipAnchor: null
    PlasmaCore.Dialog {
        id: pip
        type: PlasmaCore.Dialog.Tooltip
        flags: Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
        location: Plasmoid.location
        hideOnWindowDeactivate: false
        visualParent: root.pipAnchor
        visible: root.style === "tab" && Plasmoid.configuration.pip > 0 && root.active
                 && !!root.playerWindow && !!root.pipAnchor
        mainItem: Item {
            readonly property int h: Math.round((root.pipAnchor ? root.pipAnchor.height : 30) * (Plasmoid.configuration.pip === 2 ? 2 : 1.4))
            width: Math.round(h * 16 / 9); height: h
            Rectangle { anchors.fill: parent; color: "#111111" }
            TaskManager.ScreencastingRequest { id: pipCast; uuid: pip.visible ? root.playerWindow : "" }
            PipeWire.PipeWireSourceItem { anchors.fill: parent; nodeId: pipCast.nodeId; visible: pipCast.nodeId > 0 }
            MouseArea { anchors.fill: parent; onClicked: if (root.player && root.player.canRaise) root.player.Raise() }
        }
    }

    // --------------------------------------------------------------- preview
    // the capsule's live picture of the player (or its cover art), with the sound under it;
    // hovering shows the bigger preview
    Component {
        id: previewStyle
        Item {
            Rectangle {
                id: pv
                anchors { fill: parent; margins: 2 }
                color: "#111111"
                border.color: "#555555"
                TaskManager.ScreencastingRequest { id: pvCast; uuid: root.playerWindow }
                PipeWire.PipeWireSourceItem {
                    id: pvLive
                    anchors { fill: parent; margins: 1 }
                    nodeId: pvCast.nodeId
                    visible: !!root.playerWindow && pvCast.nodeId > 0
                }
                Image {
                    anchors { fill: parent; margins: 1 }
                    visible: !pvLive.ready
                    source: root.player ? (root.player.artUrl || "") : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
                Wave {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 2 }
                    height: Math.round(parent.height * 0.3)
                    barW: 1; gapW: 1
                    opacity: 0.85
                }
                Rectangle {
                    visible: !root.playing
                    anchors.centerIn: parent
                    width: 14; height: 14; radius: 7; color: "#000000"; opacity: 0.6
                    PlayPauseGlyph { anchors.centerIn: parent; width: 12; height: 12 }
                }
            }
            Controls { }
            PlasmaCore.ToolTipArea {
                anchors.fill: parent
                interactive: false
                mainItem: Preview { }
            }
        }
    }
}
