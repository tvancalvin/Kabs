import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Rectangle {
    id: root

    property string title: ""
    property string subtitle: ""
    property string unnamedText: qsTr("(unnamed)")
    property string iconName: ""

    signal activated()

    implicitWidth: 240
    implicitHeight: 84
    radius: 10
    color: hover.hovered ? Theme.hover : Theme.surface
    border.width: 1
    border.color: hover.hovered ? Theme.borderStrong : Theme.border
    Behavior on color { ColorAnimation { duration: 120 } }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.largeSpacing
        anchors.rightMargin: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.mediumSpacing

        Rectangle {
            visible: root.iconName.length > 0
            implicitWidth: 36
            implicitHeight: 36
            radius: 18
            color: Theme.accentSoft

            Kirigami.Icon {
                anchors.centerIn: parent
                source: root.iconName
                color: Theme.accent
                implicitWidth: 18
                implicitHeight: 18
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Controls.Label {
                text: root.title || root.unnamedText
                color: Theme.text
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Controls.Label {
                text: root.subtitle
                color: Theme.textMuted
                font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }

        Kirigami.Icon {
            source: "go-next"
            color: Theme.iconFaint
            implicitWidth: 16
            implicitHeight: 16
        }
    }

    HoverHandler { id: hover }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.activated()
    }
}
