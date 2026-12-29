import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Controls.Slider {
    id: root

    // Optional chapter start times (seconds) and total duration (ms).
    // When set, small marks are drawn on the track for each chapter.
    property var chapterStarts: []
    property double durationMs: 0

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
        Item {
            id: chapterMarks
            anchors.fill: parent
            visible: root.durationMs > 0 && root.chapterStarts.length > 0
            Repeater {
                model: root.chapterStarts
                Rectangle {
                    readonly property real frac: modelData * 1000 / root.durationMs
                    visible: frac > 0.01 && frac < 0.99
                    x: Math.max(0, Math.min(chapterMarks.width - width, chapterMarks.width * frac))
                    width: 2
                    height: chapterMarks.height
                    color: Theme.bg
                    opacity: 0.85
                }
            }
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
