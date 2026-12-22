import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_showSearch: showSearch.checked
    property alias cfg_showRecent: showRecent.checked

    Kirigami.FormLayout {
        QQC2.CheckBox {
            id: showSearch
            Kirigami.FormData.label: "Leaf menu:"
            text: "Search field at the top"
        }
        QQC2.CheckBox {
            id: showRecent
            text: "Recent documents, folders and apps"
        }
    }
}
