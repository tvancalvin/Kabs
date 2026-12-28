import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Controls.Button {
    id: root

    property string iconName: ""
    property bool showText: true
    property bool danger: false

    implicitHeight: 36
    icon.name: root.iconName
    background: Rectangle {
        radius: 18
        color: root.danger && root.hovered
            ? "#e81123"
            : (root.hovered ? Theme.hover : "transparent")
    }
    contentItem: RowLayout {
        spacing: Kirigami.Units.smallSpacing

        Kirigami.Icon {
            source: root.iconName
            color: root.enabled ? Theme.text : Theme.iconDim
            implicitWidth: 18
            implicitHeight: 18
        }

        Controls.Label {
            visible: root.showText && root.text.length > 0
            text: root.text
            color: root.enabled ? Theme.text : Theme.iconDim
            font.weight: Font.DemiBold
        }
    }

    Controls.ToolTip.visible: hovered && text.length > 0
    Controls.ToolTip.text: text
}
