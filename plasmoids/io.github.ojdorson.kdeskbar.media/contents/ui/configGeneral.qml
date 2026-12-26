import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_style: style.currentIndex
    property int cfg_styleDefault: 0

    Kirigami.FormLayout {
        QQC2.ComboBox {
            id: style
            Kirigami.FormData.label: "Show what's playing as:"
            model: ["Automatic (strip in the Deskbar, tab in the Tab Rail)", "A strip with a level meter",
                    "A single icon that swells with the sound", "A tab", "A live preview"]
        }
    }
}
