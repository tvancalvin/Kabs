import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Item {
    id: root

    property string coverId: ""
    property string imageUrl: ""
    property bool isPerson: false
    property string title: ""
    property string subtitle: ""
    property string iconName: ""
    property string unnamedText: qsTr("(unnamed)")
    property real cardWidth: 152

    signal clicked()

    width: cardWidth
    height: column.implicitHeight

    ColumnLayout {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Kirigami.Units.smallSpacing

        Rectangle {
            id: coverBox
            Layout.fillWidth: true
            Layout.preferredHeight: root.cardWidth
            radius: 10
            color: Theme.coverBg
            clip: true

            Image {
                id: coverImg
                anchors.fill: parent
                source: root.imageUrl.length > 0
                    ? root.imageUrl
                    : (root.coverId ? Api.coverUrl(root.coverId) : "")
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: Math.round(root.cardWidth * 2)
                sourceSize.height: Math.round(root.cardWidth * 2)
                visible: status === Image.Ready
            }

            Kirigami.Icon {
                anchors.centerIn: parent
                visible: coverImg.status !== Image.Ready
                source: root.isPerson
                    ? "user-identity"
                    : (root.iconName.length > 0 ? root.iconName : "media-optical")
                implicitWidth: root.isPerson
                    ? Math.round(root.cardWidth * 0.6)
                    : Kirigami.Units.iconSizes.large
                implicitHeight: root.isPerson
                    ? Math.round(root.cardWidth * 0.6)
                    : Kirigami.Units.iconSizes.large
                opacity: 0.4
                color: Theme.iconDim
            }

            Rectangle {
                anchors.fill: parent
                color: "#ffffff"
                opacity: mouseArea.containsMouse ? 0.08 : 0
                Behavior on opacity { NumberAnimation { duration: 120 } }
            }
        }

        Controls.Label {
            text: root.title || root.unnamedText
            color: Theme.text
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            maximumLineCount: 2
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Controls.Label {
            text: root.subtitle || ""
            visible: text.length > 0
            color: Theme.textDim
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
}
