import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Controls.Slider {
    id: root

    implicitHeight: 14
    Layout.fillWidth: true
    Layout.leftMargin: Kirigami.Units.largeSpacing
    Layout.rightMargin: Kirigami.Units.largeSpacing

    background: Rectangle {
        height: 4
        color: Theme.track
        radius: 2
        anchors.verticalCenter: parent.verticalCenter
        Rectangle {
            width: parent.width * (root.visualPosition)
            height: parent.height
            color: Theme.accent
            radius: 2
        }
    }

    handle: Rectangle {
        x: root.visualPosition * (root.width - width)
        y: (root.height - height) / 2
        implicitWidth: 12
        implicitHeight: 12
        radius: 6
        color: "#ffffff"
        border.color: Theme.accent
        border.width: 2
        visible: root.enabled
    }
}
