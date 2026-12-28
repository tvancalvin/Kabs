// Collections & Playlists management page (opened from the drawer).
// Lists collections and playlists for the current library, parses the
// different JSON shapes the server returns, and lets the user create,
// rename, delete, remove books, reorder playlist items, and start a
// playlist queue through Api.playerEngine.playBookQueue().
import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../components"

Kirigami.ScrollablePage {
    id: root

    background: Rectangle { color: Theme.bg }
    Kirigami.Theme.backgroundColor: Theme.bg
    Kirigami.Theme.alternateBackgroundColor: Theme.surfaceAlt
    Kirigami.Theme.textColor: Theme.text
    Kirigami.Theme.disabledTextColor: Theme.iconDim
    Kirigami.Theme.highlightColor: Theme.accent
    Kirigami.Theme.highlightedTextColor: Theme.accentText

    title: qsTr("Collections & Playlists")

    property string libraryId: ""
    property var collectionsModel: []
    property var playlistsModel: []
    property string statusMessage: ""

    header: KabsHeader {
        headerTitle: qsTr("Collections & Playlists")
        showBack: true

        KabsHeaderButton {
            iconName: "view-refresh"
            text: qsTr("Refresh")
            showText: false
            onClicked: root.reload()
        }
    }

    function reload() {
        root.libraryId = (Api.currentLibraryId !== undefined && Api.currentLibraryId !== null)
            ? String(Api.currentLibraryId) : ""
        Api.fetchPlaylists()
        if (root.libraryId !== "")
            Api.fetchCollections(root.libraryId)
    }

    function parseBook(raw) {
        if (raw === null || raw === undefined)
            return { bookId: "", title: "", author: "" }
        if (typeof raw === "string")
            return { bookId: raw, title: raw, author: "" }
        var li = raw.libraryItem || raw
        var media = li.media || raw.media || {}
        var meta = media.metadata || {}
        var id = raw.libraryItemId || li.id || raw.id || ""
        var title = meta.title || raw.title || raw.name || li.title || id
        var author = ""
        if (typeof meta.author === "string") author = meta.author
        if (!author && typeof meta.authorName === "string") author = meta.authorName
        if (!author && meta.authors && meta.authors.length) {
            var an = []
            for (var ai = 0; ai < meta.authors.length; ++ai) {
                var a = meta.authors[ai]
                an.push(typeof a === "object" ? (a.name || "") : String(a))
            }
            author = an.join(", ")
        }
        if (!author && typeof raw.author === "string") author = raw.author
        if (!author && typeof li.author === "string") author = li.author
        return { bookId: id, title: title, author: author }
    }

    function parseCollection(c) {
        var rawBooks = c.books || c.items || []
        var books = []
        for (var i = 0; i < rawBooks.length; ++i) {
            var b = parseBook(rawBooks[i])
            if (b.bookId !== "")
                books.push(b)
        }
        return {
            id: c.id || "",
            name: c.name || qsTr("Collection"),
            books: books
        }
    }

    function parsePlaylist(p) {
        var rawItems = p.items || []
        var items = []
        for (var i = 0; i < rawItems.length; ++i) {
            var it = rawItems[i] || {}
            var b = parseBook(it.libraryItem || it)
            if (b.bookId === "" && it.libraryItemId)
                b.bookId = it.libraryItemId
            if (b.title === "" || b.title === b.bookId)
                b.title = it.title || it.name || b.title
            if (b.bookId !== "" || b.title !== "")
                items.push({
                    bookId: b.bookId,
                    title: b.title || qsTr("(unknown)"),
                    author: b.author || "",
                    episodeId: it.episodeId || ""
                })
        }
        return {
            id: p.id || "",
            name: p.name || qsTr("Playlist"),
            items: items
        }
    }

    function openBook(bookId, title, author) {
        if (!bookId)
            return
        pageStack.push(Qt.resolvedUrl("BookDetailPage.qml"), {
            bookId: bookId,
            libraryId: root.libraryId,
            bookName: title,
            bookAuthor: author
        })
    }

    function openNameDialog(action, targetId, initialText, dialogTitle) {
        nameDialog.action = action
        nameDialog.targetId = targetId || ""
        nameDialog.dialogTitle = dialogTitle
        nameField.text = initialText || ""
        nameDialog.open()
    }

    function openDeleteDialog(kind, targetId, targetName) {
        confirmDialog.kind = kind
        confirmDialog.targetId = targetId
        confirmDialog.targetName = targetName
        confirmDialog.open()
    }

    function submitName() {
        var name = nameField.text.trim()
        if (name === "") {
            root.statusMessage = qsTr("Enter a name first.")
            return
        }
        switch (nameDialog.action) {
        case "newCollection":
            if (root.libraryId === "") {
                root.statusMessage = qsTr("Open a library first.")
                return
            }
            Api.createCollection(root.libraryId, name)
            root.statusMessage = qsTr("Creating collection...")
            break
        case "newPlaylist":
            if (root.libraryId === "") {
                root.statusMessage = qsTr("Open a library first.")
                return
            }
            Api.createPlaylist(root.libraryId, name)
            root.statusMessage = qsTr("Creating playlist...")
            break
        case "renameCollection":
            Api.renameCollection(nameDialog.targetId, name)
            root.statusMessage = qsTr("Renaming collection...")
            break
        case "renamePlaylist":
            Api.renamePlaylist(nameDialog.targetId, name)
            root.statusMessage = qsTr("Renaming playlist...")
            break
        }
    }

    function submitDelete() {
        if (confirmDialog.kind === "collection")
            Api.deleteCollection(confirmDialog.targetId)
        else
            Api.deletePlaylist(confirmDialog.targetId)
        root.statusMessage = qsTr("Deleting...")
    }

    function playPlaylist(playlist, startIndex) {
        var queue = []
        for (var i = 0; i < playlist.items.length; ++i) {
            var it = playlist.items[i]
            if (it.bookId === "")
                continue
            queue.push({
                bookId: it.bookId,
                title: it.title,
                author: it.author,
                startAt: 0
            })
        }
        if (queue.length === 0) {
            root.statusMessage = qsTr("This playlist has no playable books.")
            return
        }
        var index = Math.max(0, Math.min(startIndex || 0, queue.length - 1))
        if (Api.playerEngine && Api.playerEngine.playBookQueue) {
            Api.playerEngine.playBookQueue(queue, index)
            root.statusMessage = qsTr("Playing playlist queue.")
        } else {
            root.statusMessage = qsTr("Playback engine is not ready.")
        }
    }

    ColumnLayout {
        width: root.width
        spacing: Kirigami.Units.smallSpacing

        Item { height: Kirigami.Units.smallSpacing; Layout.fillWidth: true }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.smallSpacing

            Controls.Button {
                text: qsTr("New collection")
                icon.name: "list-add"
                onClicked: root.openNameDialog("newCollection", "", "",
                    qsTr("New collection"))
            }

            Controls.Button {
                text: qsTr("New playlist")
                icon.name: "list-add"
                onClicked: root.openNameDialog("newPlaylist", "", "",
                    qsTr("New playlist"))
            }

            Item { Layout.fillWidth: true }
        }

        Controls.Label {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            text: root.statusMessage
            color: Theme.textDim
            wrapMode: Text.Wrap
            visible: text.length > 0
        }

        // ─── Collections ────────────────────────────────────────────
        Kirigami.Heading {
            text: qsTr("Collections")
            level: 3
            leftPadding: Kirigami.Units.largeSpacing
            topPadding: Kirigami.Units.mediumSpacing
            color: Theme.text
        }

        Controls.Label {
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            text: qsTr("No collections yet.")
            color: Theme.textDim
            visible: root.collectionsModel.length === 0
        }

        Repeater {
            model: root.collectionsModel

            delegate: Rectangle {
                id: collectionCard
                property string collectionId: modelData.id
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                implicitHeight: collectionColumn.implicitHeight + Kirigami.Units.largeSpacing * 2
                color: Theme.surface
                border.color: Theme.border
                radius: 8

                ColumnLayout {
                    id: collectionColumn
                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.largeSpacing
                    spacing: Kirigami.Units.smallSpacing

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        Controls.Label {
                            text: modelData.name
                            color: Theme.text
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Controls.Label {
                            text: qsTr("%1 books").arg(modelData.books.length)
                            color: Theme.textMuted
                        }

                        Controls.Button {
                            text: qsTr("Rename")
                            icon.name: "edit-rename"
                            onClicked: root.openNameDialog("renameCollection",
                                modelData.id, modelData.name,
                                qsTr("Rename collection"))
                        }

                        Controls.Button {
                            text: qsTr("Delete")
                            icon.name: "edit-delete"
                            onClicked: root.openDeleteDialog("collection",
                                modelData.id, modelData.name)
                        }
                    }

                    Controls.Label {
                        visible: modelData.books.length === 0
                        text: qsTr("No books in this collection.")
                        color: Theme.textMuted
                    }

                    Repeater {
                        model: modelData.books

                        delegate: RowLayout {
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing

                            Controls.Label {
                                text: modelData.title
                                color: Theme.text
                                elide: Text.ElideRight
                                Layout.fillWidth: true

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.openBook(modelData.bookId,
                                        modelData.title, modelData.author)
                                }
                            }

                            Controls.Label {
                                text: modelData.author
                                color: Theme.textMuted
                                elide: Text.ElideRight
                                Layout.maximumWidth: collectionColumn.width * 0.3
                                visible: text.length > 0
                            }

                            Controls.Button {
                                text: qsTr("Remove")
                                icon.name: "list-remove"
                                onClicked: {
                                    Api.removeFromCollection(collectionCard.collectionId, modelData.bookId)
                                }
                            }
                        }
                    }
                }
            }
        }

        // ─── Playlists ──────────────────────────────────────────────
        Kirigami.Heading {
            text: qsTr("Playlists")
            level: 3
            leftPadding: Kirigami.Units.largeSpacing
            topPadding: Kirigami.Units.mediumSpacing
            color: Theme.text
        }

        Controls.Label {
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            text: qsTr("No playlists yet.")
            color: Theme.textDim
            visible: root.playlistsModel.length === 0
        }

        Repeater {
            model: root.playlistsModel

            delegate: Rectangle {
                id: playlistCard
                property var playlistData: modelData
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                implicitHeight: playlistColumn.implicitHeight + Kirigami.Units.largeSpacing * 2
                color: Theme.surface
                border.color: Theme.border
                radius: 8

                ColumnLayout {
                    id: playlistColumn
                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.largeSpacing
                    spacing: Kirigami.Units.smallSpacing

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        Controls.Label {
                            text: playlistCard.playlistData.name
                            color: Theme.text
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Controls.Label {
                            text: qsTr("%1 items").arg(playlistCard.playlistData.items.length)
                            color: Theme.textMuted
                        }

                        Controls.Button {
                            text: qsTr("Play all")
                            icon.name: "media-playback-start"
                            enabled: playlistCard.playlistData.items.length > 0
                            onClicked: root.playPlaylist(playlistCard.playlistData, 0)
                        }

                        Controls.Button {
                            text: qsTr("Rename")
                            icon.name: "edit-rename"
                            onClicked: root.openNameDialog("renamePlaylist",
                                playlistCard.playlistData.id,
                                playlistCard.playlistData.name,
                                qsTr("Rename playlist"))
                        }

                        Controls.Button {
                            text: qsTr("Delete")
                            icon.name: "edit-delete"
                            onClicked: root.openDeleteDialog("playlist",
                                playlistCard.playlistData.id,
                                playlistCard.playlistData.name)
                        }
                    }

                    Controls.Label {
                        visible: playlistCard.playlistData.items.length === 0
                        text: qsTr("No items in this playlist.")
                        color: Theme.textMuted
                    }

                    Repeater {
                        model: playlistCard.playlistData.items

                        delegate: RowLayout {
                            id: playlistItemRow
                            property int itemIndex: index
                            property var playlistRef: playlistCard.playlistData
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing

                            Controls.Label {
                                text: (index + 1) + "."
                                color: Theme.textMuted
                            }

                            Controls.Label {
                                text: modelData.title
                                color: Theme.text
                                elide: Text.ElideRight
                                Layout.fillWidth: true

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.openBook(modelData.bookId,
                                        modelData.title, modelData.author)
                                }
                            }

                            Controls.Label {
                                text: modelData.author
                                color: Theme.textMuted
                                elide: Text.ElideRight
                                Layout.maximumWidth: playlistColumn.width * 0.25
                                visible: text.length > 0
                            }

                            Controls.Button {
                                text: qsTr("Play")
                                icon.name: "media-playback-start"
                                enabled: modelData.bookId !== ""
                                onClicked: root.playPlaylist(playlistItemRow.playlistRef,
                                    playlistItemRow.itemIndex)
                            }

                            Controls.Button {
                                text: qsTr("Up")
                                icon.name: "go-up"
                                enabled: index > 0
                                onClicked: Api.movePlaylistItem(
                                    playlistItemRow.playlistRef.id, index, index - 1)
                            }

                            Controls.Button {
                                text: qsTr("Down")
                                icon.name: "go-down"
                                enabled: index < playlistItemRow.playlistRef.items.length - 1
                                onClicked: Api.movePlaylistItem(
                                    playlistItemRow.playlistRef.id, index, index + 1)
                            }

                            Controls.Button {
                                text: qsTr("Remove")
                                icon.name: "list-remove"
                                onClicked: Api.removeFromPlaylist(
                                    playlistItemRow.playlistRef.id, index)
                            }
                        }
                    }
                }
            }
        }

        Item { height: Kirigami.Units.largeSpacing; Layout.fillWidth: true }
    }

    Controls.Dialog {
        id: nameDialog
        property string action: ""
        property string targetId: ""
        property string dialogTitle: ""
        title: dialogTitle
        modal: true
        anchors.centerIn: parent
        standardButtons: Controls.Dialog.Ok | Controls.Dialog.Cancel
        width: Math.min(parent ? parent.width - Kirigami.Units.largeSpacing * 4 : 420,
                        Kirigami.Units.gridUnit * 24)

        onAccepted: root.submitName()

        contentItem: Controls.TextField {
            id: nameField
            placeholderText: qsTr("Name")
            selectByMouse: true
            onAccepted: {
                nameDialog.accept()
            }
        }
    }

    Controls.Dialog {
        id: confirmDialog
        property string kind: "collection"
        property string targetId: ""
        property string targetName: ""
        title: confirmDialog.kind === "collection" ? qsTr("Delete collection")
                                   : qsTr("Delete playlist")
        modal: true
        anchors.centerIn: parent
        standardButtons: Controls.Dialog.Ok | Controls.Dialog.Cancel
        width: Math.min(parent ? parent.width - Kirigami.Units.largeSpacing * 4 : 420,
                        Kirigami.Units.gridUnit * 24)

        onAccepted: root.submitDelete()

        contentItem: Controls.Label {
            text: confirmDialog.kind === "collection"
                ? qsTr("Delete the collection \"%1\"? Books stay in the library.").arg(confirmDialog.targetName)
                : qsTr("Delete the playlist \"%1\"?").arg(confirmDialog.targetName)
            color: Theme.text
            wrapMode: Text.Wrap
        }
    }

    Connections {
        target: Api
        function onPlaylistsFetched(playlists) {
            var out = []
            for (var i = 0; i < playlists.length; ++i)
                out.push(root.parsePlaylist(playlists[i]))
            root.playlistsModel = out
        }
        function onCollectionsFetched(collections) {
            var out = []
            for (var i = 0; i < collections.length; ++i)
                out.push(root.parseCollection(collections[i]))
            out.sort(function(a, b) { return a.name.localeCompare(b.name) })
            root.collectionsModel = out
        }
        function onLibraryMutationFinished(action, ok, message) {
            root.statusMessage = ok
                ? qsTr("Done: %1").arg(action)
                : qsTr("Error: %1").arg(message)
            root.reload()
        }
        function onRequestError(message) {
            if (root.statusMessage === "")
                root.statusMessage = qsTr("Error: %1").arg(message)
        }
    }

    Component.onCompleted: root.reload()
}
