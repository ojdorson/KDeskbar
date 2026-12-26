import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_showSearch: showSearch.checked
    property alias cfg_showRecent: showRecent.checked
    property alias cfg_roundButton: roundButton.checked

    Kirigami.FormLayout {
        QQC2.CheckBox {
            id: showSearch
            Kirigami.FormData.label: "Menu:"
            text: "Search field at the top"
        }
        QQC2.CheckBox {
            id: showRecent
            text: "Recent documents, folders and apps"
        }
        QQC2.CheckBox {
            id: roundButton
            Kirigami.FormData.label: "In the Tab Rail capsule:"
            text: "Round logo button, a little bigger than the capsule"
        }
    }
}
