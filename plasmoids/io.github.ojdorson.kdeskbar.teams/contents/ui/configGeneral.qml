import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_style: style.currentIndex
    property alias cfg_showWindows: showWindows.checked
    property alias cfg_oneClick: oneClick.checked
    property alias cfg_allWorkspaces: allWorkspaces.checked
    property alias cfg_sortAlphabetically: sortAlphabetically.checked

    Kirigami.FormLayout {
        QQC2.ComboBox {
            id: style
            Kirigami.FormData.label: "Show running apps as:"
            model: ["A list, like Haiku", "A row of small icons"]
        }
        QQC2.CheckBox {
            id: showWindows
            Kirigami.FormData.label: "Applications:"
            text: "List windows under apps that have more than one"
            enabled: style.currentIndex === 0
        }
        QQC2.CheckBox { id: oneClick; text: "One click brings forward an app with a single window" }
        QQC2.CheckBox { id: allWorkspaces; text: "Include windows on other workspaces" }
        QQC2.CheckBox { id: sortAlphabetically; text: "Sort apps alphabetically" }
    }
}
