import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_showClock: showClock.checked
    property alias cfg_showMeter: showMeter.checked
    property alias cfg_showWorkspaces: showWorkspaces.checked

    Kirigami.FormLayout {
        QQC2.CheckBox { id: showClock; Kirigami.FormData.label: "Shelf:"; text: "Clock" }
        QQC2.CheckBox { id: showMeter; text: "CPU and memory meter" }
        QQC2.CheckBox { id: showWorkspaces; text: "Workspaces icon (when there's more than one)" }
    }
}
