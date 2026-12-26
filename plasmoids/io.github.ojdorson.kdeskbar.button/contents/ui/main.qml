import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.kicker as Kicker
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.workspace.dbus as DBus
import org.kde.milou as Milou
import org.kde.layershell as LayerShell

PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    readonly property real aspect: 198 / 46
    // in a horizontal panel (the Tab Rail capsule) the button takes its size from the panel height
    readonly property bool horizontal: Plasmoid.formFactor === PlasmaCore.Types.Horizontal
    readonly property int rowHeight: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 3
    readonly property int menuWidth: Kirigami.Units.gridUnit * 14

    // While the menu is open, ask the panel to stay out: a panel set to dodge or
    // auto-hide slides in whenever one of its widgets needs attention.
    property bool holdPanel: false
    Plasmoid.status: (rootMenu.visible || holdPanel) ? PlasmaCore.Types.RequiresAttentionStatus
                                                  : PlasmaCore.Types.ActiveStatus

    // the menu level that receives keyboard input (deepest one the user is in)
    property var keyLevel: null

    Kicker.RootModel {
        id: rootModel
        autoPopulate: false
        appNameFormat: 0
        flat: false
        sorted: true
        showSeparators: true
        appletInterface: root
        showAllApps: false
        showRecentApps: Plasmoid.configuration.showRecent
        showRecentDocs: Plasmoid.configuration.showRecent
        showRecentFolders: Plasmoid.configuration.showRecent
        showPowerSession: true
        Component.onCompleted: refresh()
    }

    // ---- search (Plasma's KRunner search, as used by the Application Launcher)
    readonly property bool searchEnabled: Plasmoid.configuration.showSearch
    property string query: ""
    readonly property bool searching: searchEnabled && query.length > 0
    Milou.ResultsModel {
        id: results
        queryString: root.searching ? root.query : ""
        limit: 14
    }
    // after new results arrive, keep the first result selected so Enter runs it
    Timer {
        id: selectFirst
        interval: 120
        onTriggered: {
            if (!root.searching || !rootMenu.visible) return;
            const rs = rootMenu.selectableRows();
            if (rs.length && rs.indexOf(rootMenu.activeRow) < 0) rootMenu.select(rs[0]);
        }
    }
    onQueryChanged: { rootMenu.activeRow = null; selectFirst.restart(); }
    Connections {
        target: results
        function onModelReset() { selectFirst.restart(); }
        function onRowsInserted() { selectFirst.restart(); }
        function onRowsRemoved() { selectFirst.restart(); }
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => disconnectSource(source)
        function run(cmd) { connectSource(cmd); }
    }

    function closeAll() {
        rootMenu.closeChild();
        rootMenu.visible = false;
        layoutMenu.closeChild();
        layoutMenu.visible = false;
        root.keyLevel = null;
        root.query = "";
        if (searchField) searchField.text = "";
    }

    // a short beat so the Deskbar slides out first and the menu follows it
    Timer {
        id: openAfterPanel
        interval: 160
        onTriggered: { if (!rootMenu.visible) root.toggleMenu(false); root.holdPanel = false; }
    }

    Connections {
        target: Plasmoid.configuration
        // the Dock's leaf button: open the menu with its bottom-left corner at x,y
        function onOpenRequestChanged() {
            const p = String(Plasmoid.configuration.openRequest || "").split(",");
            if (p.length < 3) return;
            if (Number(p[0]) < 0) {      // no place given (Launchpad, from the pinch gesture): from the button
                if (p[3] === "layout") root.toggleLayoutMenu(); else root.toggleMenu(false);
                return;
            }
            const m = p[3] === "layout" ? layoutMenu : rootMenu;     // right-click on the Dock's leaf
            if (m.visible) { root.closeAll(); return; }
            root.closeAll();
            root.menuAt = Qt.point(Number(p[0]), Number(p[1]));
            root.placing = m;
            m.visualParent = null;
            m.activeRow = null;
            m.visible = true;
            placeAt.restart();
            root.keyLevel = m;
            m.requestActivate();
            if (m === rootMenu && root.searchEnabled) searchField.forceActiveFocus();
            else m.focusCatcher.forceActiveFocus();
        }
        function onTestHookChanged() {
            const h = Plasmoid.configuration.testHook;
            if (h === "menu") root.toggleMenu(false);
            else if (h === "layout") root.toggleLayoutMenu();
            else root.closeAll();
        }
    }
    property point menuAt: Qt.point(-1, -1)      // set while the menu is opened from the Dock
    property var placing: null
    Timer {      // once it has its size: bottom-left corner at the Dock's leaf
        id: placeAt; interval: 1
        onTriggered: { root.placing.x = root.menuAt.x; root.placing.y = root.menuAt.y - root.placing.height; }
    }
    // right- or middle-click on the button: the Deskbar Layout menu
    function toggleLayoutMenu() {
        if (layoutMenu.visible) { closeAll(); return; }
        closeAll();
        root.menuAt = Qt.point(-1, -1);
        layoutMenu.visualParent = root.fullRepresentationItem;
        layoutMenu.activeRow = null;
        layoutMenu.visible = true;
        root.keyLevel = layoutMenu;
        layoutMenu.requestActivate();
        layoutMenu.focusCatcher.forceActiveFocus();
    }
    function toggleMenu(waitForPanel) {
        if (rootMenu.visible) {
            closeAll();
        } else if (waitForPanel) {
            root.holdPanel = true;
            openAfterPanel.restart();
        } else {
            root.menuAt = Qt.point(-1, -1);
            rootMenu.visualParent = root.fullRepresentationItem;   // the button's slot: the round button's own window has no screen position
            rootMenu.activeRow = null;
            rootMenu.visible = true;
            root.keyLevel = rootMenu;
            rootMenu.requestActivate();
            if (root.searchEnabled) searchField.forceActiveFocus();
            else rootMenu.focusCatcher.forceActiveFocus();
            selectFirst.restart();
        }
    }

    // ---- keyboard handling (all keys arrive at the top-level window) -------
    function handleKey(event) {
        const lvl = root.keyLevel || rootMenu;
        const k = event.key;
        if (k === Qt.Key_Down) { lvl.step(1); }
        else if (k === Qt.Key_Up) { lvl.step(-1); }
        else if (k === Qt.Key_Home) { lvl.select(lvl.selectableRows()[0]); }
        else if (k === Qt.Key_End) { const rs = lvl.selectableRows(); lvl.select(rs[rs.length - 1]); }
        else if ((k === Qt.Key_Left || k === Qt.Key_Right) && root.searching && lvl === rootMenu) { return; }
        else if (k === Qt.Key_Left) {
            if (lvl.activeRow && lvl.activeRow.hasChildren) lvl.activeRow.enterSubmenu();
        }
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            if (!lvl.activeRow && root.searching && lvl === rootMenu) lvl.step(1);
            if (lvl.activeRow) {
                if (lvl.activeRow.hasChildren) lvl.activeRow.enterSubmenu();
                else lvl.activeRow.clicked();
            }
        }
        else if (k === Qt.Key_Right || k === Qt.Key_Escape) {
            if (lvl.parentMenu) {
                const parentLvl = lvl.parentMenu;
                parentLvl.closeChild();
                root.keyLevel = parentLvl;
            } else if (k === Qt.Key_Escape) {
                root.closeAll();
            }
        }
        else if (event.text.length === 1 && event.text.trim().length === 1) {
            if (root.searchEnabled && lvl === rootMenu) {
                searchField.forceActiveFocus();
                searchField.insert(searchField.cursorPosition, event.text);
            } else {
                lvl.jumpToLetter(event.text);
            }
        }
        else { return; }
        event.accepted = true;
    }

    Connections {
        target: Plasmoid
        function onActivated() { root.toggleMenu(true); }
    }

    // ---- one row of a menu ------------------------------------------------
    component MenuRow: Item {
        id: row
        property var menu: null
        property int modelIndex: -1
        property string label: ""
        property var iconSource: null
        property bool bold: false
        property bool hasChildren: false
        property var childModel: null          // a fixed submenu, instead of the app menu's own
        property bool separator: false
        property string detail: ""
        readonly property bool isMenuRow: true
        readonly property bool highlighted: menu !== null && menu.activeRow === row
        signal clicked()

        // open this row's submenu and move the keyboard into it
        function enterSubmenu() {
            if (!hasChildren || !menu) return;
            menu.openChild(row, modelIndex, childModel);
            if (menu.child) {
                root.keyLevel = menu.child;
                menu.child.select(menu.child.selectableRows()[0]);
            }
        }

        width: root.menuWidth
        height: separator ? Kirigami.Units.smallSpacing * 2 + 1 : root.rowHeight

        Rectangle {
            visible: row.separator
            anchors.verticalCenter: parent.verticalCenter
            x: Kirigami.Units.smallSpacing; width: parent.width - 2 * x; height: 1
            color: Kirigami.Theme.disabledTextColor
            opacity: 0.6
        }
        Rectangle {
            visible: !row.separator && row.highlighted
            anchors.fill: parent
            color: Kirigami.Theme.highlightColor
            opacity: 0.35
        }
        RowLayout {
            visible: !row.separator
            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.smallSpacing * 2
            anchors.rightMargin: Kirigami.Units.smallSpacing * 2
            spacing: Kirigami.Units.smallSpacing * 2
            Kirigami.Icon {
                source: row.iconSource
                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                Layout.preferredHeight: Kirigami.Units.iconSizes.small
            }
            PlasmaComponents.Label {
                text: row.label
                font.bold: row.bold
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
            PlasmaComponents.Label {
                visible: row.detail.length > 0
                text: row.detail
                font: Kirigami.Theme.smallFont
                opacity: 0.7
                elide: Text.ElideRight
                Layout.maximumWidth: root.menuWidth * 0.38
            }
            Kirigami.Icon {
                visible: row.hasChildren
                source: "arrow-left"      // submenus cascade to the left (Deskbar is on the right)
                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                Layout.preferredHeight: Kirigami.Units.iconSizes.small
            }
        }
        MouseArea {
            enabled: !row.separator
            anchors.fill: parent
            hoverEnabled: true
            onEntered: {
                if (!row.menu) return;
                row.menu.activeRow = row;
                root.keyLevel = row.menu;
                if (row.hasChildren) row.menu.openChild(row, row.modelIndex, row.childModel);
                else row.menu.closeChild();
            }
            onClicked: {
                if (row.hasChildren) { if (row.menu) row.menu.openChild(row, row.modelIndex, row.childModel); return; }
                row.clicked();
            }
        }
    }

    // ---- a menu window (top level or submenu) -----------------------------
    component MenuDialog: PlasmaCore.Dialog {
        id: dlg
        property var srcModel: null
        property var child: null
        property var parentMenu: null
        property var activeRow: null
        property bool isRoot: false
        property alias focusCatcher: catcher
        default property alias extraRows: header.data

        visible: false
        location: PlasmaCore.Types.RightEdge      // place it to the left of visualParent
        type: PlasmaCore.Dialog.PopupMenu
        backgroundHints: PlasmaCore.Dialog.NoBackground
        flags: isRoot ? Qt.WindowStaysOnTopHint : (Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus)
        hideOnWindowDeactivate: isRoot

        function closeChild() {
            if (child) { child.closeChild(); child.visible = false; child.destroy(); child = null; }
        }
        function openChild(rowItem, index, fixedModel) {
            if (child && child.visualParent === rowItem) return;   // already open
            closeChild();
            child = subMenuComp.createObject(root, { srcModel: fixedModel || dlg.srcModel.modelForRow(index),
                                                     visualParent: rowItem, parentMenu: dlg });
            child.visible = true;
        }
        // all selectable rows in display order: fixed rows first, then the model's rows
        function selectableRows() {
            const out = [];
            const take = (items) => { for (let i = 0; i < items.length; ++i) {
                const it = items[i];
                if (it && it.isMenuRow && !it.separator && it.visible) out.push(it);
            } };
            take(header.children);
            for (let i = 0; i < col.children.length; ++i) {
                const c = col.children[i];
                if (c && c.isMenuRow) take([c]);
                else if (c && c.visible && c.children) take(c.children);   // a search-result group
            }
            return out;
        }
        function select(r) {
            if (!r) return;
            activeRow = r;
            if (!r.hasChildren) closeChild();
        }
        function step(dir) {
            const rs = selectableRows();
            if (!rs.length) return;
            let i = rs.indexOf(activeRow);
            i = (i < 0) ? (dir > 0 ? 0 : rs.length - 1) : (i + dir + rs.length) % rs.length;
            select(rs[i]);
        }
        function jumpToLetter(ch) {
            const rs = selectableRows();
            const c = ch.toLowerCase();
            const start = Math.max(0, rs.indexOf(activeRow));
            for (let n = 1; n <= rs.length; ++n) {
                const r = rs[(start + n) % rs.length];
                if (r.label.toLowerCase().startsWith(c)) { select(r); return; }
            }
        }
        onVisibleChanged: if (!visible) { closeChild(); activeRow = null; }

        mainItem: Item {
            id: catcher
            // frame = 1 px dark border round the rows, flush against the Deskbar so the
            // menu comes out of the button; a hard shadow along the bottom only.
            // Sizes come from the rows, never from the window's current size.
            readonly property int shadow: 3
            readonly property int frameH: col.implicitHeight + 2
            // the round button hangs below the capsule: the root menu starts under it
            readonly property int topGap: (dlg.isRoot && root.roundShown && root.menuAt.x < 0) ? Math.max(0, root.roundD + 3 - root.capsuleH) : 0
            width: root.menuWidth + 2
            height: topGap + col.implicitHeight + 2 + shadow
            implicitWidth: root.menuWidth + 2
            implicitHeight: topGap + col.implicitHeight + 2 + shadow
            Layout.minimumWidth: root.menuWidth + 2
            Layout.minimumHeight: topGap + col.implicitHeight + 2 + shadow
            Layout.maximumHeight: topGap + col.implicitHeight + 2 + shadow
            Layout.preferredHeight: topGap + col.implicitHeight + 2 + shadow
            MouseArea {   // the see-through strip beside the button: a click there closes the menu
                width: parent.width; height: catcher.topGap
                onClicked: root.closeAll()
            }
            // focus is given explicitly when the menu opens
            Keys.onPressed: (event) => root.handleKey(event)

            Rectangle {   // a hard Haiku shadow, rounded like the menu
                x: catcher.shadow; y: catcher.topGap + catcher.shadow
                width: root.menuWidth + 2 - catcher.shadow; height: catcher.frameH
                radius: root.menuRadius
                color: "#000000"; opacity: 0.26
            }
            Rectangle {   // the menu itself: Haiku gray, softly lit from the top left, as in Dano
                y: catcher.topGap
                width: root.menuWidth + 2; height: catcher.frameH
                radius: root.menuRadius
                border.color: "#5e5e5e"
                border.width: 1
                gradient: Gradient {
                    GradientStop { position: 0; color: "#ececec" }
                    GradientStop { position: 1; color: "#dadada" }
                }
                Rectangle {   // inner bevel: light top and left
                    x: 1; y: 1; width: parent.width - 2; height: parent.height - 2
                    radius: Math.max(0, root.menuRadius - 1)
                    color: "transparent"; border.color: "#ffffff"; opacity: 0.8
                }
                Rectangle {   // and a faint yellow line along the top, Haiku's accent
                    x: root.menuRadius; y: 1; width: parent.width - 2 * root.menuRadius; height: 1
                    color: "#ffcb00"; opacity: 0.55
                }
            }

            Column {
                id: col
                x: 1; y: catcher.topGap + 1
                width: root.menuWidth
                Column { id: header; width: parent.width }
                Repeater {
                    model: dlg.srcModel
                    delegate: MenuRow {
                        id: r
                        required property int index
                        required property var model
                        visible: !(dlg.isRoot && root.searching)
                        menu: dlg
                        modelIndex: index
                        label: model.display || ""
                        iconSource: model.decoration
                        hasChildren: !!model.hasChildren
                        separator: !!model.isSeparator
                        onClicked: {
                            dlg.srcModel.trigger(index, "", null);
                            root.closeAll();
                        }
                    }
                }
                // search results, grouped under small category headings
                Repeater {
                    id: resultsRep
                    model: dlg.isRoot ? results : null
                    delegate: Column {
                        id: hit
                        required property int index
                        required property var model
                        readonly property string cat: model.category || ""
                        // items are created in order, so the previous one already exists
                        readonly property bool firstOfCat: {
                            const prev = index > 0 ? resultsRep.itemAt(index - 1) : null;
                            return !prev || prev.cat !== cat;
                        }
                        visible: root.searching
                        width: root.menuWidth
                        PlasmaComponents.Label {
                            visible: hit.firstOfCat
                            text: hit.cat.toUpperCase()
                            font.pixelSize: Kirigami.Theme.smallFont.pixelSize * 0.9
                            font.letterSpacing: 1
                            opacity: 0.65
                            leftPadding: Kirigami.Units.smallSpacing * 2
                            topPadding: Kirigami.Units.smallSpacing
                            height: implicitHeight + Kirigami.Units.smallSpacing
                        }
                        MenuRow {
                            menu: dlg
                            label: hit.model.display || ""
                            detail: hit.model.subtext || ""
                            iconSource: hit.model.decoration
                            onClicked: { results.run(results.index(hit.index, 0)); root.closeAll(); }
                        }
                    }
                }
                PlasmaComponents.Label {
                    visible: dlg.isRoot && root.searching && resultsRep.count === 0 && !results.querying
                    text: "No matches"
                    opacity: 0.7
                    padding: Kirigami.Units.smallSpacing * 2
                }
            }
        }
    }

    Component { id: subMenuComp; MenuDialog {} }
    readonly property int menuRadius: 6

    // ---- Deskbar Layout submenu: runs apply-layout.sh outside plasmashell, which it restarts
    ListModel {
        id: layoutModel
        ListElement { display: "Tab Rail at the Bottom"; decoration: "view-split-top-bottom"; layout: "rail bottom" }
        ListElement { display: "Tab Rail at the Top"; decoration: "view-split-top-bottom"; layout: "rail top" }
        ListElement { display: "Modern Deskbar"; decoration: "view-split-left-right"; layout: "modern" }
        ListElement { display: "Classic Deskbar"; decoration: "view-split-left-right"; layout: "classic" }
        function trigger(index) { root.applyLayout(get(index).layout); }
    }
    ListModel {
        id: sizeModel
        ListElement { display: "Window-Tab Height"; decoration: "zoom-original"; layout: "--capsule tab" }
        ListElement { display: "125%"; decoration: "zoom-in"; layout: "--capsule 125" }
        ListElement { display: "150%"; decoration: "zoom-in"; layout: "--capsule 150" }
        function trigger(index) { root.applyLayout(get(index).layout); }
    }
    ListModel {
        id: modeModel
        ListElement { display: "Stays on Top"; decoration: "window-keep-above"; layout: "--capsule-mode ontop" }
        ListElement { display: "Steps Aside for Windows"; decoration: "window-keep-below"; layout: "--capsule-mode below" }
        ListElement { display: "Hides, Returns at the Top"; decoration: "view-hidden"; layout: "--capsule-mode autoraise" }
        function trigger(index) { root.applyLayout(get(index).layout); }
    }
    function applyLayout(args) {
        if (!args) return;
        root.closeAll();
        exec.run("systemd-run --user --collect --quiet " + root.helper("apply-layout.sh") + " " + args);
    }

    // right-click (or middle-click) on the button
    MenuDialog {
        id: layoutMenu
        isRoot: true
        location: root.horizontal ? PlasmaCore.Types.TopEdge : PlasmaCore.Types.RightEdge
        srcModel: null
        MenuRow { menu: layoutMenu; label: "Capsule Size"; iconSource: "zoom-in"; hasChildren: true; childModel: sizeModel; enabled: root.horizontal }
        MenuRow { menu: layoutMenu; label: "Capsule Behavior"; iconSource: "window-keep-above"; hasChildren: true; childModel: modeModel; enabled: root.horizontal }
        MenuRow { menu: layoutMenu; label: "Deskbar Layout"; iconSource: "preferences-desktop"; hasChildren: true; childModel: layoutModel }
        MenuRow { menu: layoutMenu; separator: true }
        MenuRow {   // the click no longer reaches Plasma's own menu, so its settings are here
            menu: layoutMenu; label: "Button Settings\u2026"; iconSource: "configure"
            onClicked: { root.closeAll(); Plasmoid.internalAction("configure").trigger(); }
        }
    }
    MenuDialog {
        id: rootMenu
        isRoot: true
        // capsule: drop down from the top-right corner; Deskbar: open to the left
        location: root.horizontal ? PlasmaCore.Types.TopEdge : PlasmaCore.Types.RightEdge
        srcModel: rootModel
        Item {
            visible: root.searchEnabled
            width: root.menuWidth
            height: searchField.implicitHeight + Kirigami.Units.smallSpacing * 3
            PlasmaComponents.TextField {
                id: searchField
                anchors.fill: parent
                anchors.margins: Kirigami.Units.smallSpacing * 1.5
                placeholderText: "Search apps, files, settings\u2026"
                onTextChanged: root.query = text.trim()
                Keys.onPressed: (event) => {
                    const k = event.key;
                    if (k === Qt.Key_Up || k === Qt.Key_Down || k === Qt.Key_Return || k === Qt.Key_Enter
                            || k === Qt.Key_Escape || ((k === Qt.Key_Left || k === Qt.Key_Right) && text.length === 0)) {
                        if (k === Qt.Key_Escape && text.length > 0) { text = ""; event.accepted = true; return; }
                        root.handleKey(event);
                    }
                }
            }
        }
        MenuRow {
            menu: rootMenu
            visible: !root.searching
            label: "About This System"; iconSource: "help-about"; bold: true
            onClicked: { root.closeAll(); exec.run("kinfocenter"); }
        }
        MenuRow {
            menu: rootMenu
            visible: !root.searchEnabled
            label: "Find\u2026"; iconSource: "search"
            onClicked: {
                root.closeAll();
                DBus.SessionBus.asyncCall({ service: "org.kde.krunner", path: "/App",
                                            iface: "org.kde.krunner.App", member: "display", arguments: [] });
            }
        }
        MenuRow { menu: rootMenu; separator: true; visible: !root.searching }
    }

    // ---- the round logo button (Tab Rail capsule) ---------------------------
    // It is a little bigger than the capsule, so it lives in its own see-through window in the
    // top-right corner, over the capsule's end; the capsule keeps a slot for it.
    readonly property bool roundMode: horizontal && Plasmoid.configuration.roundButton
    property int capsuleH: 26
    readonly property int roundD: Math.round(capsuleH * 1.42)
    property bool roundShown: false
    // KDeskbar's helper programs: beside the widgets (share/kdeskbar), or in the user's or the
    // system's data folder. A shell expression that names the program.
    readonly property string helperDir: String(Qt.resolvedUrl("../../../../../kdeskbar")).replace("file://", "")
    function helper(name) {
        return "\"$(for d in '" + helperDir + "' \"${XDG_DATA_HOME:-$HOME/.local/share}/kdeskbar\" /usr/local/share/kdeskbar /usr/share/kdeskbar; "
             + "do [ -x \"$d/" + name + "\" ] && { echo \"$d/" + name + "\"; break; }; done)\"";
    }
    // the distribution's logo (kdeskbar-logo): its icon for the round button, and its wordmark,
    // if it has one, for the wide button; without one the wide button holds the round one
    property string logoIcon: "start-here-kde"
    property string wideLogo: ""
    P5Support.DataSource {
        id: logoSource
        engine: "executable"
        connectedSources: []
        onNewData: (src, data) => {
            disconnectSource(src);
            try {
                const o = JSON.parse(String(data.stdout || "{}"));
                if (o.icon) root.logoIcon = o.icon;
                root.wideLogo = o.wide ? "file://" + o.wide : "";
            } catch (e) { }
        }
        Component.onCompleted: connectSource(root.helper("kdeskbar-logo"))
    }

    component RoundFace: Item {
        id: rf
        property bool down: false
        // Haiku bevel: light from the top left, a darker rim at the bottom right
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            border.color: "#6e6e6e"
            gradient: Gradient {
                GradientStop { position: 0; color: rf.down ? "#c8c8c8" : "#fbfbfb" }
                GradientStop { position: 1; color: rf.down ? "#e6e6e6" : "#cfcfcf" }
            }
        }
        Rectangle {
            anchors { fill: parent; margins: 2 }
            radius: width / 2
            color: "transparent"
            border.color: rf.down ? "#9a9a9a" : "#ffffff"
            opacity: 0.8
        }
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Math.round(parent.width * 0.66); height: width
            source: root.logoIcon
        }
    }

    Window {
        id: roundWin
        flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
        color: "transparent"
        width: root.roundD + 6
        height: root.roundD + 6
        // a layer-shell window keeps the size it was first shown with: show it again when it changes
        property bool remap: false
        visible: root.roundMode && root.fullRepresentationItem !== null && !remap
        onWidthChanged: if (visible) { remap = true; Qt.callLater(() => remap = false); }
        onVisibleChanged: root.roundShown = visible
        LayerShell.Window.scope: "kdeskbar-leaf-button"
        LayerShell.Window.layer: LayerShell.Window.LayerTop
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorRight
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        RoundFace {
            id: roundFace
            x: 2; y: 1
            width: root.roundD; height: root.roundD
            down: roundMouse.pressed || rootMenu.visible
            MouseArea {
                id: roundMouse
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: (m) => { if (m.button === Qt.LeftButton) root.toggleMenu(false); else root.toggleLayoutMenu(); }
            }
        }
    }

    // ---- the button: wide in the Deskbar, round in the Tab Rail's capsule ------
    fullRepresentation: Item {
        id: btn
        readonly property int hWidth: root.roundMode ? root.roundD + 2 : Math.round(height * root.aspect)
        onHeightChanged: if (root.horizontal && height > 10) root.capsuleH = Math.round(height)
        Layout.fillWidth: !root.horizontal
        Layout.fillHeight: root.horizontal
        Layout.minimumWidth: root.horizontal ? hWidth : 64
        Layout.preferredWidth: root.horizontal ? hWidth : -1
        Layout.maximumWidth: root.horizontal ? hWidth : -1
        Layout.minimumHeight: root.horizontal ? -1 : Math.round(width / root.aspect)
        Layout.preferredHeight: root.horizontal ? -1 : Math.round(width / root.aspect)
        Layout.maximumHeight: root.horizontal ? -1 : Math.round(width / root.aspect)

        Rectangle {      // a Haiku bevel: light from the top left
            anchors.fill: parent
            visible: !root.roundMode && root.wideLogo !== ""
            border.color: "#707070"
            gradient: Gradient {
                GradientStop { position: 0; color: "#efefef" }
                GradientStop { position: 1; color: "#d2d2d2" }
            }
            Rectangle { x: 1; y: 1; width: parent.width - 2; height: 1; color: "#ffffff" }
            Rectangle { x: 1; y: 1; width: 1; height: parent.height - 2; color: "#ffffff" }
            Rectangle { x: 1; y: parent.height - 2; width: parent.width - 2; height: 1; color: "#989898" }
            Rectangle { x: parent.width - 2; y: 1; width: 1; height: parent.height - 2; color: "#989898" }
            Image {      // the distribution's wordmark
                anchors { fill: parent; margins: Math.round(parent.height * 0.16) }
                source: root.wideLogo
                sourceSize.height: height * 2
                fillMode: Image.PreserveAspectFit
                smooth: true; mipmap: true
            }
        }
        RoundFace {      // no wordmark: the round button, in the wide button's place
            visible: !root.roundMode && root.wideLogo === ""
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height) - 2; height: width
            down: mouse.pressed || rootMenu.visible
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            visible: !root.roundMode && root.wideLogo !== ""
            color: "black"
            opacity: (mouse.pressed || rootMenu.visible) ? 0.18 : 0
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: (m) => { if (m.button === Qt.LeftButton) root.toggleMenu(false); else root.toggleLayoutMenu(); }
        }
    }
}
