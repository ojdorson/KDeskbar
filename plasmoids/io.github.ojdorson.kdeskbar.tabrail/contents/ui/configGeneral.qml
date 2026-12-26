import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_showWorkspaces: workspaces.checked
    property alias cfg_hoverDelay: delay.value
    property alias cfg_workspaceZoom: wsZoom.value
    Kirigami.FormLayout {
        QQC2.CheckBox { id: workspaces; Kirigami.FormData.label: "Workspaces:"; text: "Show the workspaces icon" }
        QQC2.SpinBox { id: wsZoom; Kirigami.FormData.label: "Workspaces icon grows to (\u00d7):"; from: 2; to: 12 }
        QQC2.SpinBox { id: delay; Kirigami.FormData.label: "Tab preview delay (ms):"; from: 150; to: 2000; stepSize: 50 }
        QQC2.Label {
            text: "Tabs, workspaces and the Dock follow the rail's height:\nset it with the panel's own size handle, or\napply-layout.sh rail bottom|top --height N"
            opacity: 0.7
        }
    }
}
