import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.kicker as Kicker
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.workspace.dbus as DBus

PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    readonly property real aspect: 198 / 46
    readonly property int rowHeight: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 3
    readonly property int menuWidth: Kirigami.Units.gridUnit * 14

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
        showRecentApps: true
        showRecentDocs: true
        showRecentFolders: true
        showPowerSession: true
        Component.onCompleted: refresh()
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
    }

    function toggleMenu() {
        if (rootMenu.visible) {
            closeAll();
        } else {
            rootMenu.visualParent = root.fullRepresentationItem;
            rootMenu.activeRow = null;
            rootMenu.visible = true;
            root.keyLevel = rootMenu;
            rootMenu.requestActivate();
            rootMenu.focusCatcher.forceActiveFocus();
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
        else if (k === Qt.Key_Left) {
            if (lvl.activeRow && lvl.activeRow.hasChildren) lvl.activeRow.enterSubmenu();
        }
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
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
            lvl.jumpToLetter(event.text);
        }
        else { return; }
        event.accepted = true;
    }

    Connections {
        target: Plasmoid
        function onActivated() { root.toggleMenu(); }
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
            take(col.children);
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
            width: root.menuWidth
            height: col.implicitHeight
            implicitWidth: root.menuWidth
            implicitHeight: col.implicitHeight
            Layout.minimumWidth: root.menuWidth
            Layout.minimumHeight: col.implicitHeight
            Layout.maximumHeight: col.implicitHeight
            Layout.preferredHeight: col.implicitHeight
            // focus is given explicitly when the menu opens
            Keys.onPressed: (event) => root.handleKey(event)

            Column {
                id: col
                width: root.menuWidth
                Column { id: header; width: parent.width }
                Repeater {
                    model: dlg.srcModel
                    delegate: MenuRow {
                        id: r
                        required property int index
                        required property var model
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
            }
        }
    }

    Component { id: subMenuComp; MenuDialog {} }

    MenuDialog {
        id: rootMenu
        isRoot: true
        srcModel: rootModel
        MenuRow {
            menu: rootMenu
            label: "About This System"; iconSource: "help-about"; bold: true
            onClicked: { root.closeAll(); exec.run("kinfocenter"); }
        }
        MenuRow {
            menu: rootMenu
            label: "Find\u2026"; iconSource: "search"
            onClicked: {
                root.closeAll();
                DBus.SessionBus.asyncCall({ service: "org.kde.krunner", path: "/App",
                                            iface: "org.kde.krunner.App", member: "display", arguments: [] });
            }
        }
        MenuRow { menu: rootMenu; separator: true }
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
            onClicked: root.toggleMenu()
        }
    }
}
