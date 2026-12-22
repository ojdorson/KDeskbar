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

PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    readonly property real aspect: 198 / 46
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

    function toggleMenu(waitForPanel) {
        if (rootMenu.visible) {
            closeAll();
        } else if (waitForPanel) {
            root.holdPanel = true;
            openAfterPanel.restart();
        } else {
            rootMenu.visualParent = root.fullRepresentationItem;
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
        property bool separator: false
        property string detail: ""
        readonly property bool isMenuRow: true
        readonly property bool highlighted: menu !== null && menu.activeRow === row
        signal clicked()

        // open this row's submenu and move the keyboard into it
        function enterSubmenu() {
            if (!hasChildren || !menu) return;
            menu.openChild(row, modelIndex);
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
                if (row.hasChildren) row.menu.openChild(row, row.modelIndex);
                else row.menu.closeChild();
            }
            onClicked: {
                if (row.hasChildren) { if (row.menu) row.menu.openChild(row, row.modelIndex); return; }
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
        function openChild(rowItem, index) {
            if (child && child.visualParent === rowItem) return;   // already open
            closeChild();
            child = subMenuComp.createObject(root, { srcModel: dlg.srcModel.modelForRow(index),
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
            width: root.menuWidth + 2
            height: col.implicitHeight + 2 + shadow
            implicitWidth: root.menuWidth + 2
            implicitHeight: col.implicitHeight + 2 + shadow
            Layout.minimumWidth: root.menuWidth + 2
            Layout.minimumHeight: col.implicitHeight + 2 + shadow
            Layout.maximumHeight: col.implicitHeight + 2 + shadow
            Layout.preferredHeight: col.implicitHeight + 2 + shadow
            // focus is given explicitly when the menu opens
            Keys.onPressed: (event) => root.handleKey(event)

            Rectangle {   // shadow, bottom edge only (the right edge meets the Deskbar)
                x: catcher.shadow; y: catcher.frameH
                width: root.menuWidth + 2 - catcher.shadow; height: catcher.shadow
                color: "#000000"; opacity: 0.28
            }
            Rectangle {   // the menu itself
                width: root.menuWidth + 2; height: catcher.frameH
                color: "#e2e2e2"
                border.color: "#5e5e5e"
                border.width: 1
            }

            Column {
                id: col
                x: 1; y: 1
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

    MenuDialog {
        id: rootMenu
        isRoot: true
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

    // ---- the FEDORA button ------------------------------------------------
    fullRepresentation: Item {
        id: btn
        Layout.fillWidth: true
        Layout.minimumWidth: 64
        Layout.minimumHeight: Math.round(width / root.aspect)
        Layout.preferredHeight: Math.round(width / root.aspect)
        Layout.maximumHeight: Math.round(width / root.aspect)

        Image {
            anchors.fill: parent
            source: Qt.resolvedUrl("../images/fedora-button.svg")
            sourceSize.width: width
            sourceSize.height: height
            fillMode: Image.PreserveAspectFit
            smooth: true
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            color: "black"
            opacity: (mouse.pressed || rootMenu.visible) ? 0.18 : 0
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            onClicked: root.toggleMenu(false)
        }
    }
}
