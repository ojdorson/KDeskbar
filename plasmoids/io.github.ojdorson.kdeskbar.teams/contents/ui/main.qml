import QtQuick
import QtQuick.Layouts
import QtQml.Models
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

// Haiku Deskbar "teams": running apps, with their windows listed underneath
// (list style) or folded into a row of icons (icon style). Tabs for the Tab
// Rail come next and reuse the same model and actions.
PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    readonly property int style: Plasmoid.configuration.style          // 0 list, 1 icons
    readonly property int rowHeight: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 3
    readonly property int childHeight: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 2
    readonly property color ink: "#1e1e1e"
    property var collapsed: ({})   // appKey -> true when the user has folded that app's windows away

    TaskManager.VirtualDesktopInfo { id: vdi }
    TaskManager.ActivityInfo { id: activityInfo }

    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupApplications
        groupInline: false
        groupingWindowTasksThreshold: -1
        sortMode: Plasmoid.configuration.sortAlphabetically ? TaskManager.TasksModel.SortAlpha
                                                             : TaskManager.TasksModel.SortManual
        separateLaunchers: true
        hideActivatedLaunchers: true
        launchInPlace: false
        filterHidden: false               // on Wayland "hidden" means minimized; keep them listed
        filterByVirtualDesktop: !Plasmoid.configuration.allWorkspaces
        virtualDesktop: vdi.currentDesktop
        filterByActivity: true
        activity: activityInfo.currentActivity
    }

    // ---- shared actions ------------------------------------------------------
    function appIndex(row) { return tasks.makeModelIndex(row); }
    function windowIndex(row, child) { return tasks.makeModelIndex(row, child); }

    // Haiku: clicking the front window hides it; anything else brings it forward
    function activateOrMinimize(idx, isActive, isMinimized) {
        if (isActive && !isMinimized) tasks.requestToggleMinimized(idx);
        else tasks.requestActivate(idx);
    }
    function toggleCollapsed(key) {
        const c = Object.assign({}, root.collapsed);
        c[key] = !c[key];
        root.collapsed = c;
    }
    function isOnOtherWorkspace(onAll, desktops) {
        if (onAll || !desktops) return false;
        return desktops.indexOf(vdi.currentDesktop) < 0;
    }

    Component { id: menuItemComp; PlasmaExtras.MenuItem {} }
    Component { id: separatorComp; PlasmaExtras.MenuItem { separator: true } }
    Component {
        id: menuComp
        PlasmaExtras.Menu {
            placement: PlasmaExtras.Menu.LeftPosedTopAlignedPopup   // open to the left, like the leaf menu
            onStatusChanged: if (status === PlasmaExtras.Menu.Closed) Qt.callLater(destroy)
        }
    }
    function addItem(menu, text, icon, action) {
        const it = menuItemComp.createObject(menu, { text: text, icon: icon });
        it.clicked.connect(action);
        menu.addMenuItem(it);
        return it;
    }

    // the Haiku window menu: one entry per window of the app
    function openWindowMenu(row, visualParent, childCount) {
        const menu = menuComp.createObject(visualParent, { visualParent: visualParent });
        for (let c = 0; c < childCount; ++c) {
            const idx = windowIndex(row, c);
            const title = tasks.data(idx, Qt.DisplayRole) || "Window";
            addItem(menu, title, tasks.data(idx, Qt.DecorationRole), () => tasks.requestActivate(idx));
        }
        menu.addMenuItem(separatorComp.createObject(menu));
        addItem(menu, "New Window", "window-new", () => tasks.requestNewInstance(appIndex(row)));
        menu.openRelative();
    }

    function openAppMenu(row, visualParent, multi, childCount, minimized) {
        const idx = appIndex(row);
        const menu = menuComp.createObject(visualParent, { visualParent: visualParent });
        addItem(menu, "New Window", "window-new", () => tasks.requestNewInstance(idx));
        menu.addMenuItem(separatorComp.createObject(menu));
        if (multi) {
            addItem(menu, "Show All Windows", "window", () => {
                for (let c = 0; c < childCount; ++c) tasks.requestActivate(windowIndex(row, c));
            });
            addItem(menu, "Close All Windows", "window-close", () => {
                for (let c = childCount - 1; c >= 0; --c) tasks.requestClose(windowIndex(row, c));
            });
        } else {
            addItem(menu, minimized ? "Show" : "Hide", minimized ? "window" : "window-minimize",
                    () => tasks.requestToggleMinimized(idx));
            addItem(menu, "Close", "window-close", () => tasks.requestClose(idx));
        }
        menu.openRelative();
    }

    function openWindowContextMenu(idx, visualParent, minimized) {
        const menu = menuComp.createObject(visualParent, { visualParent: visualParent });
        addItem(menu, minimized ? "Show" : "Hide", minimized ? "window" : "window-minimize",
                () => tasks.requestToggleMinimized(idx));
        addItem(menu, "Zoom", "window-maximize", () => tasks.requestToggleMaximized(idx));
        menu.addMenuItem(separatorComp.createObject(menu));
        addItem(menu, "Close", "window-close", () => tasks.requestClose(idx));
        menu.openRelative();
    }

    // ---- list style: one window row ------------------------------------------
    component WindowRow: Item {
        id: win
        required property int index
        required property var model
        property int appRow: -1
        readonly property var idx: root.windowIndex(appRow, index)
        readonly property bool other: root.isOnOtherWorkspace(model.IsOnAllVirtualDesktops, model.VirtualDesktops)
        width: parent ? parent.width : 0
        height: root.childHeight

        Rectangle {
            anchors.fill: parent
            color: winMouse.containsMouse ? Qt.rgba(0, 0, 0, 0.06) : "transparent"
        }
        // speedlines (window on another workspace), tiny tab, title
        Column {
            id: speed
            visible: win.other
            x: Kirigami.Units.gridUnit * 1.6 - 9
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Repeater { model: 3; Rectangle { width: 6; height: 1; color: root.ink } }
        }
        Rectangle {
            id: tab
            x: Kirigami.Units.gridUnit * 1.6
            anchors.verticalCenter: parent.verticalCenter
            width: 10; height: 7
            color: win.model.IsDemandingAttention ? "#ff8a00"
                 : win.model.IsMinimized ? "#8a8a8a"
                 : win.model.IsActive ? "#ffcb00" : "#eeeeee"
            border.color: "#555555"
            border.width: 1
        }
        PlasmaComponents.Label {
            anchors.left: tab.right
            anchors.leftMargin: Kirigami.Units.smallSpacing * 1.5
            anchors.right: parent.right
            anchors.rightMargin: Kirigami.Units.smallSpacing * 2
            anchors.verticalCenter: parent.verticalCenter
            text: win.model.display || ""
            elide: Text.ElideRight
            font: Kirigami.Theme.smallFont
            color: root.ink
            opacity: win.model.IsMinimized ? 0.6 : 1
        }
        MouseArea {
            id: winMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton) root.openWindowContextMenu(win.idx, win, !!win.model.IsMinimized);
                else root.activateOrMinimize(win.idx, !!win.model.IsActive, !!win.model.IsMinimized);
            }
        }
    }

    // ---- list style: one app with its windows ---------------------------------
    component AppEntry: Column {
        id: app
        required property int index
        required property var model
        readonly property bool multi: !!model.IsGroupParent
        readonly property int childCount: model.ChildCount || 0
        readonly property string appKey: model.AppId || model.AppName || ("row" + index)
        readonly property bool canExpand: multi && Plasmoid.configuration.showWindows
        readonly property bool expanded: canExpand && !root.collapsed[appKey]
        width: parent ? parent.width : 0

        Item {
            id: appRow
            width: app.width
            height: root.rowHeight

            Rectangle { width: parent.width; height: 1; color: Qt.rgba(0, 0, 0, 0.18) }
            Rectangle {
                anchors.fill: parent
                anchors.topMargin: 1
                color: drop.containsDrag ? Qt.rgba(0.2, 0.4, 0.8, 0.25)
                     : app.model.IsActive ? Qt.rgba(0, 0, 0, 0.10)
                     : appMouse.containsMouse ? Qt.rgba(0, 0, 0, 0.05) : "transparent"
            }
            // expander triangle, icon, name, window count: placed explicitly
            Canvas {
                id: tri
                visible: app.canExpand
                x: Kirigami.Units.smallSpacing + 1
                anchors.verticalCenter: parent.verticalCenter
                width: 8; height: 8
                property bool open: app.expanded
                onOpenChanged: requestPaint()
                onPaint: {
                    const g = getContext("2d");
                    g.reset();
                    g.fillStyle = "#333333";
                    g.beginPath();
                    if (open) { g.moveTo(0, 1); g.lineTo(8, 1); g.lineTo(4, 7); }
                    else      { g.moveTo(1, 0); g.lineTo(7, 4); g.lineTo(1, 8); }
                    g.closePath();
                    g.fill();
                }
            }
            Kirigami.Icon {
                id: appIcon
                x: Kirigami.Units.smallSpacing * 2 + 10
                anchors.verticalCenter: parent.verticalCenter
                width: Kirigami.Units.iconSizes.small
                height: width
                source: app.model.decoration
                opacity: app.model.IsStartup ? 0.5 : 1
            }
            PlasmaComponents.Label {
                id: countLabel
                visible: app.multi && !app.expanded
                anchors.right: parent.right
                anchors.rightMargin: Kirigami.Units.smallSpacing * 2
                anchors.verticalCenter: parent.verticalCenter
                text: app.childCount
                font: Kirigami.Theme.smallFont
                color: root.ink
                opacity: 0.7
            }
            PlasmaComponents.Label {
                anchors.left: appIcon.right
                anchors.leftMargin: Kirigami.Units.smallSpacing * 1.5
                anchors.right: countLabel.visible ? countLabel.left : parent.right
                anchors.rightMargin: Kirigami.Units.smallSpacing * 2
                anchors.verticalCenter: parent.verticalCenter
                text: app.model.AppName || app.model.display || ""
                elide: Text.ElideRight
                color: root.ink
                font.bold: !!app.model.IsActive
                font.italic: !!app.model.IsStartup
            }
            MouseArea {
                id: appMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                onClicked: (mouse) => {
                    const idx = root.appIndex(app.index);
                    if (mouse.button === Qt.MiddleButton) { tasks.requestNewInstance(idx); return; }
                    if (mouse.button === Qt.RightButton) {
                        root.openAppMenu(app.index, appRow, app.multi, app.childCount, !!app.model.IsMinimized);
                        return;
                    }
                    if (app.canExpand && mouse.x < Kirigami.Units.gridUnit * 1.2) { root.toggleCollapsed(app.appKey); return; }
                    if (!app.multi && Plasmoid.configuration.oneClick)
                        root.activateOrMinimize(idx, !!app.model.IsActive, !!app.model.IsMinimized);
                    else if (app.multi)
                        root.openWindowMenu(app.index, appRow, app.childCount);
                    else
                        root.openAppMenu(app.index, appRow, false, 0, !!app.model.IsMinimized);
                }
            }
            // drop a file on an app to open it there, as in BeOS
            DropArea {
                id: drop
                anchors.fill: parent
                onDropped: (ev) => { if (ev.hasUrls) tasks.requestOpenUrls(root.appIndex(app.index), ev.urls); }
            }
        }

        DelegateModel {
            id: windows
            model: tasks
            rootIndex: tasks.makeModelIndex(app.index)
            delegate: WindowRow { appRow: app.index }
        }
        Repeater { model: app.expanded ? windows : null }
    }

    // ---- icon style: one app as a small button --------------------------------
    component AppIcon: Item {
        id: ic
        required property int index
        required property var model
        readonly property bool multi: !!model.IsGroupParent
        readonly property int childCount: model.ChildCount || 0
        width: Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing * 2
        height: width

        // pressed-in bevel for the front app
        Rectangle {
            anchors.fill: parent
            visible: !!ic.model.IsActive || icMouse.containsMouse || icDrop.containsDrag
            color: ic.model.IsActive ? Qt.rgba(0, 0, 0, 0.13) : Qt.rgba(0, 0, 0, 0.06)
            Rectangle { width: parent.width; height: 1; color: "#7a7a7a"; visible: !!ic.model.IsActive }
            Rectangle { width: 1; height: parent.height; color: "#7a7a7a"; visible: !!ic.model.IsActive }
        }
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Kirigami.Units.iconSizes.smallMedium
            height: width
            source: ic.model.decoration
            opacity: ic.model.IsMinimized && !ic.multi ? 0.55 : 1
        }
        Rectangle {
            visible: ic.multi
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: badge.implicitWidth + 6; height: badge.implicitHeight
            color: "#f0f0f0"
            border.color: "#555555"
            PlasmaComponents.Label { id: badge; anchors.centerIn: parent; text: ic.childCount; font.pixelSize: 9; color: root.ink }
        }
        PlasmaCore.ToolTipArea {
            anchors.fill: parent
            mainText: ic.model.AppName || ic.model.display || ""
            subText: ic.multi ? ic.childCount + " windows" : (ic.model.display || "")
        }
        MouseArea {
            id: icMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            onClicked: (mouse) => {
                const idx = root.appIndex(ic.index);
                if (mouse.button === Qt.MiddleButton) { tasks.requestNewInstance(idx); return; }
                if (mouse.button === Qt.RightButton) { root.openAppMenu(ic.index, ic, ic.multi, ic.childCount, !!ic.model.IsMinimized); return; }
                if (!ic.multi && Plasmoid.configuration.oneClick)
                    root.activateOrMinimize(idx, !!ic.model.IsActive, !!ic.model.IsMinimized);
                else if (ic.multi)
                    root.openWindowMenu(ic.index, ic, ic.childCount);
                else
                    root.openAppMenu(ic.index, ic, false, 0, !!ic.model.IsMinimized);
            }
        }
        DropArea {
            id: icDrop
            anchors.fill: parent
            onDropped: (ev) => { if (ev.hasUrls) tasks.requestOpenUrls(root.appIndex(ic.index), ev.urls); }
        }
    }

    fullRepresentation: Item {
        id: rep
        Layout.fillWidth: true
        Layout.minimumWidth: Kirigami.Units.gridUnit * 6
        readonly property real contentHeight: root.style === 1 ? iconFlow.implicitHeight + Kirigami.Units.smallSpacing * 2
                                                                : list.implicitHeight
        Layout.preferredHeight: Math.max(contentHeight, 1)
        Layout.minimumHeight: Layout.preferredHeight
        Layout.maximumHeight: Layout.preferredHeight

        Column {
            id: list
            visible: root.style !== 1
            width: parent.width
            Repeater {
                model: root.style !== 1 ? tasks : null
                delegate: AppEntry {}
            }
            Rectangle { width: parent.width; height: 1; color: Qt.rgba(0, 0, 0, 0.18); visible: tasks.count > 0 }
        }

        Flow {
            id: iconFlow
            visible: root.style === 1
            x: Kirigami.Units.smallSpacing * 2
            y: Kirigami.Units.smallSpacing
            width: parent.width - 2 * x
            spacing: 2
            Repeater {
                model: root.style === 1 ? tasks : null
                delegate: AppIcon {}
            }
        }
    }
}
