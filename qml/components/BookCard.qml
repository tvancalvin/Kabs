import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Rectangle {
    id: root

    property string bookId: ""
    property string bookName: ""
    property string bookAuthor: ""
    property string bookSeries: ""
    property string bookNumber: ""
    property bool isEbook: false
    property string progressText: ""
    property real progressDuration: 0
    property real progressPages: 0
    property double cacheProgress: 0.0
    property int trackCount: 0
    property bool isCaching: false

    signal clicked()

    implicitHeight: 104
    radius: 10
    color: cardMouse.containsMouse ? Theme.buttonBg : Theme.surface
    border.width: 1
    border.color: Theme.border
    Behavior on color { ColorAnimation { duration: 120 } }

    onBookIdChanged: {
        isCaching = false
        cacheProgress = bookId
            ? Api.itemCacheProgress(bookId) : 0.0
    }

    Connections {
        target: Api
        function onMediaCacheItemProgress(itemId, progress) {
            if (itemId === bookId) {
                cacheProgress = progress
                isCaching = progress < 1.0
            }
        }
        function onMediaCacheTrackCached(itemId) {
            if (itemId === bookId)
                cacheProgress =
                    Api.itemCacheProgress(bookId)
        }
        function onMediaCacheItemCached(itemId) {
            if (itemId === bookId) {
                cacheProgress = 1.0
                isCaching = false
            }
        }
        function onMediaCacheCleared() {
            cacheProgress = 0.0
            isCaching = false
        }
        function onMediaCacheDownloadError(itemId) {
            if (itemId === bookId) {
                isCaching = false
                cacheProgress =
                    Api.itemCacheProgress(bookId)
            }
        }
        function onMediaCacheCoverCached(itemId) {
            if (itemId === bookId)
                coverImg.source = Api.coverUrl(bookId)
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.mediumSpacing
        anchors.rightMargin: Kirigami.Units.mediumSpacing
        spacing: Kirigami.Units.mediumSpacing

        Rectangle {
            Layout.preferredWidth: 56
            Layout.preferredHeight: 84
            Layout.alignment: Qt.AlignVCenter
            radius: 6
            color: Theme.coverBg
            clip: true

            Image {
                id: coverImg
                anchors.fill: parent
                source: root.bookId ? Api.coverUrl(root.bookId) : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: 112
                visible: status === Image.Ready
            }
            Kirigami.Icon {
                anchors.centerIn: parent
                source: root.isEbook ? "x-office-document" : "audio-x-generic"
                color: Theme.iconDim
                visible: coverImg.status !== Image.Ready
                implicitWidth: 24
                implicitHeight: 24
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 2

            Controls.Label {
                text: (root.bookNumber ? root.bookNumber + "  " : "") + (root.bookName || qsTr("(untitled)"))
                color: Theme.text
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Controls.Label {
                text: root.bookAuthor || qsTr("Unknown author")
                color: Theme.textMuted
                elide: Text.ElideRight
                Layout.fillWidth: true
                font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
            }

            Controls.Label {
                text: root.bookSeries || ""
                color: Theme.textFaint
                elide: Text.ElideRight
                Layout.fillWidth: true
                visible: text.length > 0
                font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
                font.italic: true
            }

            Controls.Label {
                text: root.progressText || ""
                color: Theme.accent
                elide: Text.ElideRight
                Layout.fillWidth: true
                font.pointSize: Kirigami.Theme.defaultFont.pointSize - 2
                visible: root.progressDuration > 0 || root.progressPages > 0
            }
        }

        Controls.ToolButton {
            Layout.alignment: Qt.AlignVCenter
            icon.name: root.cacheProgress >= 1.0
                ? "dialog-ok"
                : "document-save"
            icon.color: root.cacheProgress >= 1.0 ? Theme.accent : Theme.textMuted
            implicitWidth: 36
            implicitHeight: 36
            enabled: !root.isCaching && root.cacheProgress < 1.0
            onClicked: {
                if (root.trackCount > 0) {
                    root.isCaching = true
                    Api.cacheItem(root.bookId, root.trackCount)
                }
            }
        }
    }

    MouseArea {
        id: cardMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
