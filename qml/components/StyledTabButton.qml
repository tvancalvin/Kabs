import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Controls.TabButton {
    id: root

    property string iconName: ""

    implicitHeight: 36
    topPadding: 0
    bottomPadding: 0
    leftPadding: 16
    rightPadding: 16

    contentItem: Row {
        spacing: 6

        Kirigami.Icon {
            source: root.iconName
            visible: root.iconName.length > 0
            implicitWidth: 16
            implicitHeight: 16
            anchors.verticalCenter: parent.verticalCenter
            color: root.checked ? Theme.accentText : Theme.textDim
        }

        Controls.Label {
            text: root.text
            font.weight: root.checked ? Font.DemiBold : Font.Normal
            color: root.checked ? Theme.accentText : Theme.textDim
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    background: Rectangle {
        radius: height / 2
        color: root.checked
            ? Theme.accent
            : (root.hovered ? Theme.buttonBg : "transparent")
        Behavior on color { ColorAnimation { duration: 120 } }
    }
}
