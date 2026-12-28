// Author details page: shows the author photo, description, and all books
// by that author. Author data comes from Api.fetchAuthor(authorId); the
// server does not return the book list on that endpoint, so the page also
// fetches the current library's items and filters them by author name.
// Books open BookDetailPage when clicked.
import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../components"
import "../js/BookUtils.js" as U

Kirigami.ScrollablePage {
    id: page
    background: Rectangle { color: Theme.bg }
    Kirigami.Theme.backgroundColor: Theme.bg
    Kirigami.Theme.alternateBackgroundColor: Theme.surfaceAlt
    Kirigami.Theme.textColor: Theme.text
    Kirigami.Theme.disabledTextColor: Theme.iconDim
    Kirigami.Theme.highlightColor: Theme.accent
    Kirigami.Theme.highlightedTextColor: Theme.accentText

    property string authorId: ""
    property string authorName: ""
    property string description: ""
    property string photoUrl: ""
    property string errorMessage: ""
    property bool loading: false
    property bool libraryLoaded: false

    title: authorName || qsTr("Author")

    header: KabsHeader {
        headerTitle: page.authorName || qsTr("Author")
        showBack: true
    }

    ListModel { id: booksModel }

    function applyAuthor(map) {
        if (!map)
            return
        var a = (map.author && typeof map.author === "object") ? map.author : map
        authorName = a.name || map.name || authorName
        description = a.description || map.description || ""
        if (authorId !== "") {
            photoUrl = Api.authorImageUrl(authorId)
        } else {
            var img = a.imagePath || map.imagePath || a.image || map.image || ""
            if (String(img).indexOf("http") === 0 || String(img).indexOf("file:") === 0)
                photoUrl = img
            else
                photoUrl = ""
        }

        var arr = map.books || a.books || map.libraryItems || []
        if (arr.length > 0) {
            booksModel.clear()
            appendBooks(arr)
        }
    }

    function appendBooks(arr) {
        for (var i = 0; i < arr.length; ++i) {
            var b = arr[i] || {}
            var media = b.media || {}
            var md = media.metadata || {}
            var id = b.id || b.libraryItemId || ""
            if (id === "")
                continue
            var prog = b.userMediaProgress || b.progress || media.progress || {}
            var pct = ""
            if (prog && prog.progress !== undefined && prog.progress > 0)
                pct = Math.round(prog.progress * 100) + "%"
            var an = md.authorName || U.extractAuthorName(b) || authorName
            booksModel.append({
                bookId: id,
                name: md.title || b.title || qsTr("(untitled)"),
                author: an,
                isEbook: U.isEbook(b),
                progressText: pct,
                isFinished: prog.isFinished || false
            })
        }
    }

    function loadLibraryBooks(items) {
        if (!items || items.length === 0 || authorName === "")
            return
        for (var i = 0; i < items.length; ++i) {
            var b = items[i] || {}
            var media = b.media || {}
            var md = media.metadata || {}
            var an = md.authorName || U.extractAuthorName(b) || ""
            var names = md.authors || []
            var match = an === authorName
            if (!match && names && names.length) {
                for (var j = 0; j < names.length; ++j) {
                    var n = names[j]
                    if (typeof n === "object") n = n.name || ""
                    if (String(n).indexOf(authorName) >= 0
                        || authorName.indexOf(String(n)) >= 0) {
                        match = true
                        break
                    }
                }
            }
            if (!match && an !== "" && (String(an).indexOf(authorName) >= 0
                                        || authorName.indexOf(String(an)) >= 0))
                match = true
            if (match)
                appendBooks([b])
        }
        libraryLoaded = true
    }

    Connections {
        target: Api
        function onAuthorFetched(map) {
            page.loading = false
            page.applyAuthor(map)
        }
        function onAuthorFetchError(message) {
            page.loading = false
            page.errorMessage = message || qsTr("Could not load author.")
        }
        function onLibraryItemsFetched(items) {
            page.loadLibraryBooks(items)
        }
    }

    Component.onCompleted: {
        if (authorId !== "") {
            loading = true
            errorMessage = ""
            Api.fetchAuthor(authorId)
        }
        if (Api.currentLibraryId !== "") {
            Api.fetchLibraryItems(Api.currentLibraryId)
        }
    }

    ColumnLayout {
        width: parent.width
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing

            Rectangle {
                Layout.preferredWidth: 148
                Layout.preferredHeight: 148
                Layout.alignment: Qt.AlignTop
                radius: 74
                color: Theme.surface
                clip: true

                Image {
                    id: photo
                    anchors.fill: parent
                    source: page.photoUrl
                    sourceSize.width: 296
                    sourceSize.height: 296
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: status === Image.Ready
                }
                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: "user-identity"
                    width: 56
                    height: 56
                    color: Theme.iconDim
                    visible: photo.status !== Image.Ready
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Kirigami.Units.smallSpacing

                Kirigami.Heading {
                    level: 1
                    text: page.authorName || qsTr("Author")
                    color: Theme.text
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }

                Controls.Label {
                    text: qsTr("Loading...")
                    visible: page.loading
                    color: Theme.textDim
                }

                Controls.Label {
                    text: page.errorMessage
                    visible: page.errorMessage !== ""
                    color: Theme.danger
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }

                Controls.Label {
                    text: page.description
                    visible: page.description !== ""
                    color: Theme.textDim
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
            }
        }

        Controls.Label {
            visible: !page.loading && booksModel.count === 0
            text: qsTr("No author details available.")
            color: Theme.textDim
            Layout.fillWidth: true
        }

        GridView {
            id: booksGrid
            visible: booksModel.count > 0
            Layout.fillWidth: true
            Layout.preferredHeight: contentHeight
            implicitHeight: contentHeight
            cellWidth: AppSettings.compactMode ? 138 : 180
            cellHeight: AppSettings.compactMode ? 240 : 306
            boundsBehavior: Flickable.StopAtBounds
            interactive: false
            model: booksModel

            delegate: Item {
                width: booksGrid.cellWidth
                height: booksGrid.cellHeight

                StreamCard {
                    x: (parent.width - width) / 2
                    y: 8
                    cardWidth: AppSettings.compactMode ? 112 : 152
                    bookId: model.bookId
                    bookName: model.name
                    bookAuthor: model.author
                    isEbook: model.isEbook
                    progressText: model.progressText || ""
                    isFinished: model.isFinished || false
                    onClicked: {
                        pageStack.push(Qt.resolvedUrl("BookDetailPage.qml"), {
                            bookId: model.bookId,
                            libraryId: Api.currentLibraryId || "",
                            bookName: model.name,
                            bookAuthor: model.author
                        })
                    }
                }
            }
        }
    }
}
