import QtQuick
import QtQuick.Controls 2.15 as Controls

Controls.ProgressBar {
    id: root

    implicitHeight: 6
    padding: 0

    background: Rectangle {
        implicitHeight: 6
        radius: 3
        color: Theme.track
    }

    contentItem: Item {
        Rectangle {
            height: parent.height
            width: root.visualPosition * parent.width
            radius: 3
            color: Theme.accent
        }
    }
}
