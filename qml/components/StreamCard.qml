import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Item {
    id: root

    property string bookId: ""
    property string bookName: ""
    property string bookAuthor: ""
    property bool isEbook: false
    property string progressText: ""
    property real progressDuration: 0
    property real progressPages: 0
    property int trackCount: 0
    property real cardWidth: 150
    property bool isFinished: false
    property bool selectionMode: false
    property bool selected: false

    signal clicked()
    signal finishedToggled()

    width: cardWidth
    height: column.implicitHeight

    readonly property bool squareCover: coverImg.status === Image.Ready
        && coverImg.implicitHeight > 0
        && (coverImg.implicitWidth / coverImg.implicitHeight) > 0.85
    readonly property real coverHeight: squareCover ? Math.round(cardWidth) : Math.round(cardWidth * 1.5)
    readonly property real progressFraction: {
        if (progressText && progressText.indexOf("%") >= 0) {
            var v = parseFloat(progressText)
            if (!isNaN(v))
                return Math.max(0, Math.min(1, v / 100))
        }
        if (progressDuration > 0 || progressPages > 0)
            return 1.0
        return 0.0
    }

    ColumnLayout {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Kirigami.Units.smallSpacing

        Rectangle {
            id: coverBox
            Layout.fillWidth: true
            Layout.preferredHeight: root.coverHeight
            radius: 10
            color: Theme.coverBg
            clip: true

            Image {
                id: coverImg
                anchors.fill: parent
                source: root.bookId ? Api.coverUrl(root.bookId) : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: Math.round(root.cardWidth * 2)
                visible: status === Image.Ready
            }

            Kirigami.Icon {
                anchors.centerIn: parent
                visible: coverImg.status !== Image.Ready
                source: root.isEbook ? "x-office-document" : "audio-x-generic"
                implicitWidth: Kirigami.Units.iconSizes.large
                implicitHeight: Kirigami.Units.iconSizes.large
                opacity: 0.4
                color: Theme.iconDim
            }

            Rectangle {
                anchors.fill: parent
                color: "#ffffff"
                opacity: mouseArea.containsMouse ? 0.08 : 0
                Behavior on opacity { NumberAnimation { duration: 120 } }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 4
                color: Theme.overlayTrack
                visible: root.progressFraction > 0

                Rectangle {
                    height: parent.height
                    width: parent.width * root.progressFraction
                    color: Theme.accent
                }
            }
        }

        Controls.Label {
            text: root.bookName || qsTr("(untitled)")
            color: Theme.text
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            maximumLineCount: 2
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Controls.Label {
            text: root.bookAuthor || qsTr("Unknown author")
            color: Theme.textMuted
            font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
            elide: Text.ElideRight
            Layout.fillWidth: true
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    Rectangle {
        id: selectBadge
        x: 6
        y: 6
        z: 4
        width: 28
        height: 28
        radius: width / 2
        visible: root.selectionMode && root.bookId !== ""
        color: root.selected ? Theme.accent : "#99000000"
        border.width: root.selected ? 0 : 2
        border.color: "#e6ffffff"

        Kirigami.Icon {
            anchors.centerIn: parent
            visible: root.selected
            source: "checkmark"
            color: Theme.accentText
            implicitWidth: 16
            implicitHeight: 16
        }
    }

    Rectangle {
        id: finishBadge
        x: root.width - width - 6
        y: 6
        z: 3
        width: 28
        height: 28
        radius: width / 2
        visible: root.bookId !== "" && !root.selectionMode
        color: root.isFinished
            ? Theme.accent
            : (finishMouse.containsMouse ? "#cc000000" : "#66000000")
        border.width: root.isFinished ? 0 : 1
        border.color: "#ccffffff"
        opacity: root.isFinished ? 1.0 : (finishMouse.containsMouse ? 0.95 : 0.5)
        Behavior on opacity { NumberAnimation { duration: 120 } }

        Kirigami.Icon {
            anchors.centerIn: parent
            visible: root.isFinished
            source: "checkmark"
            color: Theme.accentText
            implicitWidth: 16
            implicitHeight: 16
        }

        MouseArea {
            id: finishMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.finishedToggled()
            Controls.ToolTip.visible: containsMouse
            Controls.ToolTip.text: root.isFinished
                ? qsTr("Mark as not finished") : qsTr("Mark as finished")
        }
    }
}
