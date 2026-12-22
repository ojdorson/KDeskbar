import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.ksysguard.sensors as Sensors
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    property bool showDate: false
    property date now: new Date()

    Timer { interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.now = new Date() }

    Sensors.Sensor { id: cpuCount; sensorId: "cpu/all/coreCount" }
    Sensors.Sensor { id: mem; sensorId: "memory/physical/usedPercent"; updateRateLimit: 1000 }

    TaskManager.VirtualDesktopInfo { id: desktops }

    function switchDesktop(n) {   // n is 1-based, as KWin counts
        exec.run("dbus-send --session --type=method_call --dest=org.kde.KWin /KWin org.kde.KWin.setCurrentDesktop int32:" + n);
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => disconnectSource(source)
        function run(cmd) { connectSource(cmd); }
    }

    fullRepresentation: Item {
        id: shelf
        Layout.fillWidth: true
        Layout.minimumWidth: 120
        Layout.preferredHeight: 26
        Layout.minimumHeight: 26
        Layout.maximumHeight: 26

        // recessed shelf: dark top/left edge, white bottom/right edge, darker fill
        Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#b8b8b8" }
        Rectangle { x: 2; y: 2; width: parent.width - 4; height: 1; color: "#7a7a7a" }
        Rectangle { x: 2; y: 2; width: 1; height: parent.height - 4; color: "#7a7a7a" }
        Rectangle { x: 2; y: parent.height - 3; width: parent.width - 4; height: 1; color: "#ffffff" }
        Rectangle { x: parent.width - 3; y: 2; width: 1; height: parent.height - 4; color: "#ffffff" }

        // ProcessController-style meter: one bar per CPU, then memory
        Row {
            id: meter
            visible: Plasmoid.configuration.showMeter
            width: visible ? implicitWidth : 0
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            height: parent.height - 10
            spacing: 1

            Repeater {
                model: Math.max(1, Math.round(cpuCount.value || 1))
                delegate: Rectangle {
                    id: bar
                    required property int index
                    width: 3; height: meter.height
                    color: "#5a5a5a"
                    Sensors.Sensor { id: cpu; sensorId: "cpu/cpu" + bar.index + "/usage"; updateRateLimit: 1000 }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Math.round(parent.height * Math.min(100, Math.max(0, cpu.value || 0)) / 100)
                        color: (cpu.value || 0) > 75 ? "#e03c28" : "#3cb43c"
                    }
                }
            }
            Item { width: 3; height: 1 }
            Rectangle {
                width: 5; height: meter.height
                color: "#5a5a5a"
                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: Math.round(parent.height * Math.min(100, Math.max(0, mem.value || 0)) / 100)
                    color: "#3c64c8"
                }
            }
        }
        MouseArea {
            anchors.fill: meter
            enabled: meter.visible
            cursorShape: Qt.PointingHandCursor
            onClicked: exec.run("plasma-systemmonitor")
        }

        // workspaces: one small icon, a grid with the current workspace lit.
        // Click = next, right-click = previous, scroll = either; wraps around.
        Item {
            id: wsMap
            visible: Plasmoid.configuration.showWorkspaces && desktops.numberOfDesktops > 1
            readonly property int count: desktops.numberOfDesktops
            readonly property int cols: Math.ceil(Math.sqrt(count))
            readonly property int rows: Math.ceil(count / cols)
            readonly property int current: desktops.desktopIds.indexOf(desktops.currentDesktop)
            anchors.left: meter.right
            anchors.leftMargin: meter.visible ? 8 : 6
            anchors.verticalCenter: parent.verticalCenter
            width: cols * 7 + 3
            height: rows * 5 + 3
            Rectangle {
                anchors.fill: parent
                color: wsMouse.containsMouse ? "#9fb6b6" : "#8aa0a0"
                border.color: "#333333"
                border.width: 1
            }
            Grid {
                x: 2; y: 2
                columns: wsMap.cols
                spacing: 1
                Repeater {
                    model: wsMap.count
                    delegate: Rectangle {
                        required property int index
                        width: 6; height: 4
                        color: index === wsMap.current ? "#336699" : "transparent"
                    }
                }
            }
            function step(dir) {
                const n = wsMap.count;
                if (n < 2) return;
                root.switchDesktop(((wsMap.current + dir) % n + n) % n + 1);
            }
            MouseArea {
                id: wsMouse
                anchors.fill: parent
                anchors.margins: -3
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: (mouse) => wsMap.step(mouse.button === Qt.RightButton ? -1 : 1)
                onWheel: (wheel) => wsMap.step(wheel.angleDelta.y < 0 ? 1 : -1)
            }
            PlasmaCore.ToolTipArea {
                anchors.fill: parent
                mainText: desktops.desktopNames[wsMap.current] || ("Workspace " + (wsMap.current + 1))
                subText: "Click for next, right-click for previous"
            }
        }

        Text {
            id: clock
            visible: Plasmoid.configuration.showClock
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            font.bold: true
            font.pixelSize: 13
            color: "#000000"
            text: root.showDate
                  ? Qt.formatDate(root.now, Qt.locale().dateFormat(Locale.ShortFormat))
                  : Qt.formatTime(root.now, Qt.locale().timeFormat(Locale.ShortFormat))
        }
        MouseArea {
            anchors.fill: clock
            anchors.margins: -4
            onClicked: root.showDate = !root.showDate
        }
    }
}
