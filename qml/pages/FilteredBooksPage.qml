import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../components"
import "../js/BookUtils.js" as U

Kirigami.ScrollablePage {
    background: Rectangle { color: Theme.bg }
    Kirigami.Theme.backgroundColor: Theme.bg
    Kirigami.Theme.alternateBackgroundColor: Theme.surfaceAlt
    Kirigami.Theme.textColor: Theme.text
    Kirigami.Theme.disabledTextColor: Theme.iconDim
    Kirigami.Theme.highlightColor: Theme.accent
    Kirigami.Theme.highlightedTextColor: Theme.accentText
    id: root

    property string filterName: ""
    property string filterLibraryId: ""
    property var books: []
    property var seriesNumbers: []

    title: filterName

    header: ColumnLayout {
        spacing: 0

        KabsHeader {
            Layout.fillWidth: true
            headerTitle: root.filterName
            showBack: true
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.topMargin: Kirigami.Units.smallSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing

            Item {
                Layout.fillWidth: true
                implicitHeight: allButton.implicitHeight

                Controls.Button {
                    id: allButton
                    anchors.fill: parent
                    text: qsTr("Cache all")
                    icon.name: "document-save"
                    enabled: filteredModel.count > 0
                    onClicked: cacheBooks(false)
                }
            }

            Item {
                Layout.fillWidth: true
                implicitHeight: allButton.implicitHeight

                Controls.Button {
                    id: unfinishedButton
                    anchors.fill: parent
                    text: qsTr("Cache unfinished")
                    icon.name: "document-save"
                    enabled: filteredModel.count > 0
                    onClicked: cacheBooks(true)
                }
            }
        }
    }

    GridView {
        id: filteredGrid
        clip: true
        cellWidth: AppSettings.compactMode ? 138 : 180
        cellHeight: AppSettings.compactMode ? 240 : 306
        boundsBehavior: Flickable.StopAtBounds
        model: ListModel { id: filteredModel }

        delegate: Item {
            width: filteredGrid.cellWidth
            height: filteredGrid.cellHeight
            StreamCard {
                x: (parent.width - width) / 2
                y: 8
                cardWidth: AppSettings.compactMode ? 112 : 152
                bookId: model.id
                bookName: (model.number ? model.number + "  " : "") + model.name
                bookAuthor: model.author
                isEbook: model.isEbook
                trackCount: model.trackCount || 0
                progressText: model.progressText || ""
                progressDuration: model.progressDuration || 0
                progressPages: model.progressPages || 0
                isFinished: model.isFinished || false
                onFinishedToggled: toggleFinished(model.id)
                onClicked: pageStack.push(Qt.resolvedUrl("BookDetailPage.qml"), {
                    bookId: model.id, libraryId: root.filterLibraryId,
                    bookName: model.name, bookAuthor: model.author
                })
            }
        }

        Kirigami.PlaceholderMessage {
            anchors.centerIn: parent
            visible: filteredModel.count === 0
            text: qsTr("No books")
        }
    }

    Component.onCompleted: {
        var progressMap = {}
        var up = Api.userProgress()
        for (var j = 0; j < up.length; ++j)
            progressMap[up[j].libraryItemId] = up[j]

        for (var i = 0; i < books.length; ++i) {
            var item = books[i]
            var media = item.media || {}
            var metadata = media.metadata || {}
            var an = U.extractAuthorName(item)
            var isEbook = U.isEbook(item)
            var trkCount = isEbook ? 1
                : ((media.audioFiles || []).length || 1)
            var pi = U.progressInfo(item, progressMap)
            filteredModel.append({
                id: item.id,
                name: metadata.title || item.id,
                author: an,
                number: seriesNumbers.length > i ? seriesNumbers[i] : "",
                isEbook: isEbook,
                trackCount: trkCount,
                progressDuration: pi.progressDuration,
                progressPages: pi.progressPages,
                progressText: pi.progressText,
                isFinished: U.isFinished(item, progressMap)
            })
        }
    }

    function toggleFinished(itemId) {
        var progressMap = {}
        var up = Api.userProgress()
        for (var i = 0; i < up.length; ++i)
            progressMap[up[i].libraryItemId] = up[i]
        for (var j = 0; j < root.books.length; ++j) {
            var item = root.books[j]
            if (item.id === itemId) {
                U.setFinished(Api, item, progressMap, !U.isFinished(item, progressMap))
                return
            }
        }
    }

    function cacheBooks(unfinishedOnly) {
        var progressMap = {}
        if (unfinishedOnly) {
            var up = Api.userProgress()
            for (var i = 0; i < up.length; ++i)
                progressMap[up[i].libraryItemId] = up[i]
        }
        for (var i = 0; i < root.books.length; ++i) {
            var item = root.books[i]
            if (unfinishedOnly && U.isFinished(item, progressMap))
                continue
            var tc = U.itemTrackCount(item)
            if (tc > 0 && Api.itemCacheProgress(item.id) < 1.0)
                Api.cacheItem(item.id, tc)
        }
    }
}
