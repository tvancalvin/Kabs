// Home page: library tabs, Continue Listening and shelves, book grid/list
// with filters, cover size control, bulk selection, and navigation to
// book details, authors, filtered lists, statistics, and collections.
// AppSettings.compactMode switches card sizes; the local library view state
// (filters, sort, list/grid, cover size, selected IDs) is kept on this page.
import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../components"
import "../js/BookUtils.js" as U
import "../js/HomePageModels.js" as Models

Kirigami.Page {
    background: Rectangle { color: Theme.bg }
    Kirigami.Theme.backgroundColor: Theme.bg
    Kirigami.Theme.alternateBackgroundColor: Theme.surfaceAlt
    Kirigami.Theme.textColor: Theme.text
    Kirigami.Theme.disabledTextColor: Theme.iconDim
    Kirigami.Theme.highlightColor: Theme.accent
    Kirigami.Theme.highlightedTextColor: Theme.accentText
    id: page
    title: qsTr("Kabs")

    property var allItems: []
    property string currentLibraryId: ""
    property bool isLoading: true
    property int pendingRequests: 0
    property bool searchVisible: false
    property bool isAudiobookLibrary: false
    property bool updatingLibraries: false
    property var progressMap: ({})
    property var personalizedEntities: []
    property var authorPhotoMap: ({})
    property string lastErrorMessage: ""
    property int librarySort: 0
    onLibrarySortChanged: { rebuildTimer.start(); saveViewState() }
    property string libraryFilterGenre: "All"
    property string libraryFilterTag: "All"
    property string libraryFilterLanguage: "All"
    property string libraryFilterNarrator: "All"
    property string libraryFilterStatus: "All"
    onLibraryFilterGenreChanged: { rebuildTimer.start(); saveViewState() }
    onLibraryFilterTagChanged: { rebuildTimer.start(); saveViewState() }
    onLibraryFilterLanguageChanged: { rebuildTimer.start(); saveViewState() }
    onLibraryFilterNarratorChanged: { rebuildTimer.start(); saveViewState() }
    onLibraryFilterStatusChanged: { rebuildTimer.start(); saveViewState() }
    property bool libraryListView: false
    onLibraryListViewChanged: saveViewState()
    property int coverSize: 1
    onCoverSizeChanged: saveViewState()
    // Saved view state restore (see loadViewState/saveViewState).
    property string _restoreLibraryId: ""
    property int _restoreContentTab: -1
    property bool _keepFiltersOnLoad: false
    property bool _viewStateReady: false
    property bool selectionMode: false
    property var selectedIds: ({})
    property int selectedCount: 0
    property string actionStatus: ""
    property bool isPodcastLibrary: false
    property var filterOptions: ({ genres: ["All"], tags: ["All"], languages: ["All"], narrators: ["All"] })

    // Precomputed search indexes (lowercased keys + display fields), rebuilt
    // when the library/models change rather than on every keystroke.
    property var searchBookIndex: []
    property var searchSeriesIndex: []
    property var searchAuthorIndex: []
    property var searchCollectionIndex: []
    property var searchPlaylistIndex: []
    onIsAudiobookLibraryChanged: rebuildContentTabModel()

    readonly property color accent: Theme.accent
    readonly property color surface: Theme.surface
    readonly property color textMain: Theme.text
    readonly property color textDim: Theme.textMuted

    header: KabsHeader {
        headerTitle: searchVisible ? qsTr("Search") : qsTr("Kabs")
        showBack: searchVisible
        popOnBack: false
        onBackRequested: searchVisible = false

        KabsHeaderButton {
            iconName: "edit-find"
            text: qsTr("Search")
            visible: !Api.offlineMode
            checkable: true
            checked: searchVisible
            onClicked: {
                searchVisible = !searchVisible
                if (searchVisible)
                    searchField.forceActiveFocus()
            }
        }
        KabsHeaderButton {
            iconName: "office-chart-bar"
            text: qsTr("Stats")
            visible: !searchVisible
            onClicked: pageStack.push(Qt.resolvedUrl("StatsPage.qml"))
        }
        KabsHeaderButton {
            iconName: "view-refresh"
            text: qsTr("Sync")
            visible: !Api.offlineMode
            enabled: pendingRequests === 0
            onClicked: forceSync()
        }
    }

    ListModel { id: libModel }
    ListModel { id: bookModel }
    ListModel { id: seriesModel }
    ListModel { id: authorModel }
    ListModel { id: playlistModel }
    ListModel { id: collectionsModel }
    ListModel { id: narratorModel }
    ListModel { id: inProgressBooksModel }
    ListModel { id: inProgressSeriesModel }
    ListModel { id: searchBooksModel }
    ListModel { id: searchSeriesModel }
    ListModel { id: searchAuthorsModel }
    ListModel { id: searchCollectionsModel }
    ListModel { id: searchPlaylistsModel }
    ListModel { id: contentTabModel }
    ListModel { id: cachedBooksModel }
    ListModel { id: recentlyAddedModel }
    ListModel { id: listenAgainModel }

    Timer {
        id: rebuildTimer
        interval: 1
        repeat: false
        onTriggered: rebuildModels()
    }

    // Debounce search input so fast typing does not run a full library
    // scan on every keystroke; the scan runs once after a short pause.
    Timer {
        id: searchTimer
        interval: 250
        repeat: false
        onTriggered: doSearch(searchField.text)
    }

    readonly property int compactGridCellWidth: AppSettings.compactMode ? 138 : 180
    readonly property int compactGridCellHeight: AppSettings.compactMode ? 240 : 306
    readonly property int compactGalleryCellHeight: AppSettings.compactMode ? 200 : 248
    readonly property int compactCardWidth: AppSettings.compactMode ? 112 : 152
    readonly property real coverScale: coverSize === 0 ? 0.82 : (coverSize === 2 ? 1.22 : 1.0)
    readonly property int libraryCardWidth: Math.max(72, Math.round(compactCardWidth * coverScale))
    readonly property int libraryCellWidth: Math.round(libraryCardWidth * (AppSettings.compactMode ? 1.232 : 1.184))
    readonly property int libraryCellHeight: Math.round(libraryCardWidth * (AppSettings.compactMode ? 2.14 : 2.014))

    function activateBook(id, name, author) {
        if (selectionMode) {
            toggleSelection(id)
        } else {
            openBook(id, name, author)
        }
    }

    function toggleSelection(id) {
        var copy = Object.assign({}, selectedIds)
        if (copy[id]) delete copy[id]
        else copy[id] = true
        selectedIds = copy
        selectedCount = Object.keys(copy).length
    }

    function clearSelection() {
        selectedIds = ({})
        selectedCount = 0
    }

    function selectedItemList() {
        var list = []
        for (var i = 0; i < allItems.length; ++i) {
            if (selectedIds[allItems[i].id] === true)
                list.push(allItems[i])
        }
        return list
    }

    function itemTrackCount(item) {
        var media = item.media || {}
        if (U.isEbook(item)) return 1
        return (media.audioFiles || []).length || 1
    }

    function markSelectedFinished() {
        var items = selectedItemList()
        if (items.length === 0) return
        var pm = Object.assign({}, progressMap)
        for (var i = 0; i < items.length; ++i) {
            U.setFinished(Api, items[i], progressMap, true)
            var p = Object.assign({}, pm[items[i].id] || {})
            p.isFinished = true
            pm[items[i].id] = p
        }
        progressMap = pm
        actionStatus = qsTr("Marked %n book(s) as finished.", "", items.length)
        selectionMode = false
        clearSelection()
        rebuildTimer.start()
    }

    function cacheSelected() {
        var items = selectedItemList()
        if (items.length === 0) return
        for (var i = 0; i < items.length; ++i)
            Api.cacheItem(items[i].id, itemTrackCount(items[i]))
        actionStatus = qsTr("Caching %n book(s) offline.", "", items.length)
        selectionMode = false
        clearSelection()
    }

    function openCollectionPicker() {
        if (selectedCount === 0) return
        Api.fetchCollections(currentLibraryId)
        collectionDialog.open()
    }

    function addSelectedToCollection(collectionId, collectionName) {
        var items = selectedItemList()
        if (items.length === 0 || !collectionId) return
        for (var i = 0; i < items.length; ++i)
            Api.addToCollection(collectionId, items[i].id)
        actionStatus = qsTr("Added %n book(s) to %1.", "", items.length).arg(collectionName || qsTr("collection"))
        collectionDialog.close()
        selectionMode = false
        clearSelection()
    }

    function clearLibraryFilters() {
        libraryFilterGenre = "All"
        libraryFilterTag = "All"
        libraryFilterLanguage = "All"
        libraryFilterNarrator = "All"
        libraryFilterStatus = "All"
    }

    // ── Saved view state ────────────────────────────────────────
    // The selected library tab, section tab, sort, filters, grid/list
    // choice, and cover size are saved to kabs.conf and restored when the
    // page opens again.
    function loadViewState() {
        var raw = AppSettings.homeState()
        if (!raw)
            return
        var s = null
        try { s = JSON.parse(raw) } catch (e) { s = null }
        if (!s)
            return
        if (typeof s.sort === "number") librarySort = s.sort
        if (typeof s.filterGenre === "string") libraryFilterGenre = s.filterGenre
        if (typeof s.filterTag === "string") libraryFilterTag = s.filterTag
        if (typeof s.filterLanguage === "string") libraryFilterLanguage = s.filterLanguage
        if (typeof s.filterNarrator === "string") libraryFilterNarrator = s.filterNarrator
        if (typeof s.filterStatus === "string") libraryFilterStatus = s.filterStatus
        if (typeof s.listView === "boolean") libraryListView = s.listView
        if (typeof s.coverSize === "number") coverSize = Math.max(0, Math.min(2, s.coverSize))
        if (typeof s.libraryId === "string") _restoreLibraryId = s.libraryId
        if (typeof s.contentTab === "number") _restoreContentTab = s.contentTab
    }

    function saveViewState() {
        if (!_viewStateReady)
            return
        AppSettings.saveHomeState(JSON.stringify({
            libraryId: currentLibraryId,
            contentTab: contentTabs.currentIndex,
            sort: librarySort,
            filterGenre: libraryFilterGenre,
            filterTag: libraryFilterTag,
            filterLanguage: libraryFilterLanguage,
            filterNarrator: libraryFilterNarrator,
            filterStatus: libraryFilterStatus,
            listView: libraryListView,
            coverSize: coverSize
        }))
    }

    function hasActiveLibraryFilters() {
        return libraryFilterGenre !== "All" || libraryFilterTag !== "All"
            || libraryFilterLanguage !== "All"
            || libraryFilterNarrator !== "All"
            || libraryFilterStatus !== "All"
    }

    function collectFilterOptions(entries) {
        var genres = {}, tags = {}, languages = {}, narrators = {}
        for (var i = 0; i < entries.length; ++i) {
            var e = entries[i]
            for (var gi = 0; gi < (e.genres || []).length; ++gi) {
                if (e.genres[gi]) genres[e.genres[gi]] = true
            }
            for (var ti = 0; ti < (e.tags || []).length; ++ti) {
                if (e.tags[ti]) tags[e.tags[ti]] = true
            }
            if (e.language) languages[e.language] = true
            for (var ni = 0; ni < (e.narrators || []).length; ++ni) {
                if (e.narrators[ni]) narrators[e.narrators[ni]] = true
            }
        }
        function keys(o) {
            var arr = Object.keys(o)
            arr.sort(function(a, b) { return a.localeCompare(b) })
            return ["All"].concat(arr)
        }
        return { genres: keys(genres), tags: keys(tags), languages: keys(languages), narrators: keys(narrators) }
    }

    function entryMatchesFilters(e) {
        if (libraryFilterGenre !== "All" && (e.genres || []).indexOf(libraryFilterGenre) < 0)
            return false
        if (libraryFilterTag !== "All" && (e.tags || []).indexOf(libraryFilterTag) < 0)
            return false
        if (libraryFilterLanguage !== "All" && e.language !== libraryFilterLanguage)
            return false
        if (libraryFilterNarrator !== "All" && (e.narrators || []).indexOf(libraryFilterNarrator) < 0)
            return false
        if (libraryFilterStatus === "Finished" && !e.isFinished)
            return false
        if (libraryFilterStatus === "Unfinished" && e.isFinished)
            return false
        return true
    }

    function formatDuration(seconds) {
        if (!seconds || seconds <= 0) return ""
        var total = Math.round(seconds)
        var h = Math.floor(total / 3600)
        var m = Math.floor((total % 3600) / 60)
        if (h > 0) return h + " h " + m + " min"
        return m + " min"
    }

    function openBook(id, name, author) {
        pageStack.push(Qt.resolvedUrl("BookDetailPage.qml"), {
            bookId: id,
            libraryId: currentLibraryId,
            bookName: name,
            bookAuthor: author
        })
    }

    Component {
        id: shelfBook
        StreamCard {
            bookId: model.id
            bookName: model.name
            bookAuthor: model.author
            isEbook: model.isEbook
            progressText: model.progressText || ""
            progressDuration: model.progressDuration || 0
            progressPages: model.progressPages || 0
            trackCount: model.trackCount || 0
            isFinished: model.isFinished || false
            cardWidth: AppSettings.compactMode ? 124 : 156
            onFinishedToggled: page.toggleItemFinished(model.id)
            onClicked: openBook(model.id, model.name, model.author)
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Controls.Label {
            Layout.fillWidth: true
            visible: Api.offlineMode
            text: qsTr("Offline mode — server unavailable. Showing cached books. Reconnecting automatically…")
            color: Theme.warning
            wrapMode: Text.Wrap
            leftPadding: Kirigami.Units.largeSpacing
            rightPadding: Kirigami.Units.largeSpacing
            topPadding: Kirigami.Units.smallSpacing
            bottomPadding: Kirigami.Units.smallSpacing
        }

        // Library pills
        Controls.TabBar {
            id: libraryTabs
            Layout.fillWidth: false
            Layout.preferredWidth: Math.min(360, page.width - Kirigami.Units.largeSpacing * 2)
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.topMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing
            visible: libModel.count > 0
            background: Rectangle { color: "transparent" }

            Repeater {
                model: libModel
                StyledTabButton { text: model.name || qsTr("Library") }
            }

            onCurrentIndexChanged: {
                if (updatingLibraries) return
                if (libraryTabs.currentIndex >= 0 && libraryTabs.currentIndex < libModel.count) {
                    var lib = libModel.get(libraryTabs.currentIndex)
                    loadLibrary(lib.id)
                }
            }
        }

        // Section pills
        Controls.TabBar {
            id: contentTabs
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.topMargin: Kirigami.Units.smallSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing
            visible: !searchVisible
            background: Rectangle { color: "transparent" }

            Repeater {
                model: contentTabModel
                StyledTabButton {
                    text: model.text
                    iconName: model.iconName
                }
            }

            onCurrentIndexChanged: saveViewState()
        }

        Controls.ProgressBar {
            Layout.fillWidth: true
            indeterminate: true
            visible: page.isLoading
            height: 3
        }

        Controls.Label {
            Layout.fillWidth: true
            visible: page.lastErrorMessage.length > 0 && !page.isLoading
            text: page.lastErrorMessage
            color: Theme.danger
            wrapMode: Text.Wrap
            leftPadding: Kirigami.Units.largeSpacing
            rightPadding: Kirigami.Units.largeSpacing
            topPadding: Kirigami.Units.smallSpacing
            bottomPadding: Kirigami.Units.smallSpacing
        }

        // ── Search ────────────────────────────────────────────────
        ColumnLayout {
            visible: searchVisible
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Kirigami.SearchField {
                id: searchField
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                Layout.topMargin: Kirigami.Units.smallSpacing
                placeholderText: qsTr("Search books, authors, series, collections, playlists...")
                onTextChanged: {
                    if (text.trim().length === 0) {
                        searchTimer.stop()
                        doSearch(text)
                    } else {
                        searchTimer.restart()
                    }
                }
            }

            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: searchResultsColumn.height
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                Column {
                    id: searchResultsColumn
                    width: parent.width
                    spacing: Kirigami.Units.smallSpacing

                    Controls.Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: searchField.text.trim().length === 0
                        text: qsTr("Start typing to search")
                        color: page.textDim
                        topPadding: Kirigami.Units.largeSpacing
                    }

                    Controls.Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: searchField.text.trim().length > 0
                                 && searchBooksModel.count === 0
                                 && searchSeriesModel.count === 0
                                 && searchAuthorsModel.count === 0
                                 && searchCollectionsModel.count === 0
                                 && searchPlaylistsModel.count === 0
                        text: qsTr("No results found")
                        color: page.textDim
                        topPadding: Kirigami.Units.largeSpacing
                    }

                    Kirigami.Heading {
                        text: qsTr("Books")
                        level: 3
                        visible: searchBooksModel.count > 0
                        topPadding: Kirigami.Units.largeSpacing
                        leftPadding: Kirigami.Units.largeSpacing
                        rightPadding: Kirigami.Units.largeSpacing
                        color: page.textMain
                    }

                    Flow {
                        width: parent.width
                        visible: searchBooksModel.count > 0
                        spacing: Kirigami.Units.largeSpacing
                        leftPadding: Kirigami.Units.largeSpacing
                        rightPadding: Kirigami.Units.largeSpacing

                        Repeater {
                            model: searchBooksModel
                            delegate: StreamCard {
                                bookId: model.id
                                bookName: model.name
                                bookAuthor: model.author
                                isEbook: model.isEbook
                                progressText: model.progressText || ""
                                isFinished: progressMap[model.id] ? progressMap[model.id].isFinished === true : false
                                cardWidth: 132
                                onFinishedToggled: page.toggleItemFinished(model.id)
                                onClicked: openBook(model.id, model.name, model.author)
                            }
                        }
                    }

                    Kirigami.Heading {
                        text: qsTr("Series")
                        level: 3
                        visible: searchSeriesModel.count > 0
                        topPadding: Kirigami.Units.largeSpacing
                        leftPadding: Kirigami.Units.largeSpacing
                        rightPadding: Kirigami.Units.largeSpacing
                        color: page.textMain
                    }

                    Flow {
                        width: parent.width
                        visible: searchSeriesModel.count > 0
                        spacing: Kirigami.Units.largeSpacing
                        leftPadding: Kirigami.Units.largeSpacing
                        rightPadding: Kirigami.Units.largeSpacing

                        Repeater {
                            model: searchSeriesModel
                            delegate: GalleryCard {
                                coverId: model.coverId || ""
                                iconName: "view-list-tree"
                                title: model.name
                                subtitle: qsTr("%n book(s)", "", model.count)
                                unnamedText: qsTr("(unnamed series)")
                                cardWidth: 132
                                onClicked: {
                                    var res = seriesBooks(model.name)
                                    pageStack.push(Qt.resolvedUrl("FilteredBooksPage.qml"), {
                                        filterName: model.name,
                                        books: res.books,
                                        seriesNumbers: res.numbers,
                                        filterLibraryId: currentLibraryId
                                    })
                                }
                            }
                        }
                    }

                    Kirigami.Heading {
                        text: qsTr("Playlists")
                        level: 3
                        visible: searchPlaylistsModel.count > 0
                        topPadding: Kirigami.Units.largeSpacing
                        leftPadding: Kirigami.Units.largeSpacing
                        rightPadding: Kirigami.Units.largeSpacing
                        color: page.textMain
                    }

                    Flow {
                        width: parent.width
                        visible: searchPlaylistsModel.count > 0
                        spacing: Kirigami.Units.largeSpacing
                        leftPadding: Kirigami.Units.largeSpacing
                        rightPadding: Kirigami.Units.largeSpacing

                        Repeater {
                            model: searchPlaylistsModel
                            delegate: GalleryCard {
                                coverId: model.coverId || ""
                                iconName: "media-playlist-shuffle"
                                title: model.name
                                subtitle: qsTr("%n item(s)", "", model.count)
                                unnamedText: qsTr("(unnamed playlist)")
                                cardWidth: 132
                                onClicked: {
                                    var matches = booksByIds(JSON.parse(model.itemIds || "[]"), model.id)
                                    if (matches.length > 0) {
                                        var item = matches[0]
                                        pageStack.push(Qt.resolvedUrl("BookDetailPage.qml"), {
                                            bookId: item.id,
                                            libraryId: currentLibraryId,
                                            bookName: (item.media || {}).metadata.title || item.id,
                                            bookAuthor: U.extractAuthorName(item)
                                        })
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── Home content ──────────────────────────────────────────
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !searchVisible

            StackLayout {
                currentIndex: contentViewIndex(contentTabs.currentIndex)
                anchors.fill: parent

                // Home (Continue Listening, Recently Added, Listen Again)
                Flickable {
                    clip: true
                    contentWidth: width
                    contentHeight: progressColumn.height
                    boundsBehavior: Flickable.StopAtBounds

                    ColumnLayout {
                        id: progressColumn
                        width: parent.width
                        spacing: Kirigami.Units.largeSpacing

                        Item { height: Kirigami.Units.smallSpacing; width: 1 }

                        Kirigami.Heading {
                            text: qsTr("Continue Listening")
                            level: 2
                            visible: inProgressBooksModel.count > 0
                            Layout.leftMargin: Kirigami.Units.largeSpacing
                            color: page.textMain
                        }

                        ListView {
                            id: continueRow
                            Layout.fillWidth: true
                            Layout.preferredHeight: visible ? 300 : 0
                            Layout.leftMargin: Kirigami.Units.largeSpacing
                            Layout.rightMargin: Kirigami.Units.largeSpacing
                            visible: inProgressBooksModel.count > 0
                            orientation: ListView.Horizontal
                            spacing: Kirigami.Units.largeSpacing
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: inProgressBooksModel
                            delegate: shelfBook
                        }

                        Kirigami.Heading {
                            text: qsTr("Recently Added")
                            level: 2
                            visible: recentlyAddedModel.count > 0
                            Layout.leftMargin: Kirigami.Units.largeSpacing
                            color: page.textMain
                        }

                        ListView {
                            id: recentlyAddedRow
                            Layout.fillWidth: true
                            Layout.preferredHeight: visible ? 300 : 0
                            Layout.leftMargin: Kirigami.Units.largeSpacing
                            Layout.rightMargin: Kirigami.Units.largeSpacing
                            visible: recentlyAddedModel.count > 0
                            orientation: ListView.Horizontal
                            spacing: Kirigami.Units.largeSpacing
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: recentlyAddedModel
                            delegate: shelfBook
                        }

                        Kirigami.Heading {
                            text: qsTr("Listen Again")
                            level: 2
                            visible: listenAgainModel.count > 0
                            Layout.leftMargin: Kirigami.Units.largeSpacing
                            color: page.textMain
                        }

                        ListView {
                            id: listenAgainRow
                            Layout.fillWidth: true
                            Layout.preferredHeight: visible ? 300 : 0
                            Layout.leftMargin: Kirigami.Units.largeSpacing
                            Layout.rightMargin: Kirigami.Units.largeSpacing
                            visible: listenAgainModel.count > 0
                            orientation: ListView.Horizontal
                            spacing: Kirigami.Units.largeSpacing
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: listenAgainModel
                            delegate: shelfBook
                        }

                        Kirigami.Heading {
                            text: qsTr("Series with Unstarted Books")
                            level: 2
                            visible: inProgressSeriesModel.count > 0
                            Layout.leftMargin: Kirigami.Units.largeSpacing
                            color: page.textMain
                        }

                        ListView {
                            Layout.fillWidth: true
                            Layout.preferredHeight: visible ? 230 : 0
                            Layout.leftMargin: Kirigami.Units.largeSpacing
                            Layout.rightMargin: Kirigami.Units.largeSpacing
                            visible: inProgressSeriesModel.count > 0
                            orientation: ListView.Horizontal
                            spacing: Kirigami.Units.largeSpacing
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: inProgressSeriesModel
                            delegate: GalleryCard {
                                cardWidth: 128
                                coverId: model.coverId || ""
                                iconName: "view-list-tree"
                                title: model.name
                                subtitle: qsTr("%1 / %2 books").arg(model.startedCount).arg(model.count)
                                unnamedText: qsTr("(unnamed series)")
                                onClicked: {
                                    var res = seriesBooks(model.name)
                                    pageStack.push(Qt.resolvedUrl("FilteredBooksPage.qml"), {
                                        filterName: model.name,
                                        books: res.books,
                                        seriesNumbers: res.numbers
                                    })
                                }
                            }
                        }

                        Kirigami.PlaceholderMessage {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignHCenter
                            visible: inProgressBooksModel.count === 0 && inProgressSeriesModel.count === 0
                                     && recentlyAddedModel.count === 0 && listenAgainModel.count === 0
                            text: qsTr("Nothing started yet")
                            explanation: qsTr("Open a book and start listening. It will show up here.")
                        }

                        Item { height: Kirigami.Units.largeSpacing; width: 1 }
                    }
                }

                // Library
                ColumnLayout {
                    spacing: 0

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: Kirigami.Units.largeSpacing
                        Layout.rightMargin: Kirigami.Units.largeSpacing
                        Layout.topMargin: Kirigami.Units.smallSpacing
                        spacing: Kirigami.Units.smallSpacing

                        Controls.Label {
                            text: qsTr("Sort:")
                            color: page.textDim
                        }

                        Controls.ComboBox {
                            id: sortCombo
                            model: [
                                qsTr("Title (A–Z)"),
                                qsTr("Title (Z–A)"),
                                qsTr("Author"),
                                qsTr("Recently added"),
                                qsTr("Oldest added"),
                                qsTr("Published year"),
                                qsTr("Duration")
                            ]
                            currentIndex: page.librarySort
                            onActivated: page.librarySort = currentIndex
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 12
                        }

                        Item { Layout.fillWidth: true }

                        Controls.ToolButton {
                            id: gridViewButton
                            icon.name: "view-grid"
                            opacity: page.libraryListView ? 0.55 : 1.0
                            onClicked: page.libraryListView = false
                            Controls.ToolTip.visible: hovered
                            Controls.ToolTip.text: qsTr("Grid view")
                        }

                        Controls.ToolButton {
                            id: listViewButton
                            icon.name: "view-list-details"
                            opacity: page.libraryListView ? 1.0 : 0.55
                            onClicked: page.libraryListView = true
                            Controls.ToolTip.visible: hovered
                            Controls.ToolTip.text: qsTr("List view")
                        }

                        Controls.Label {
                            text: qsTr("Cover:")
                            color: page.textDim
                        }

                        Controls.ComboBox {
                            id: coverSizeCombo
                            model: [qsTr("Small"), qsTr("Medium"), qsTr("Large")]
                            currentIndex: page.coverSize
                            onActivated: page.coverSize = currentIndex
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 8
                        }

                        Controls.Button {
                            text: page.selectionMode ? qsTr("Done") : qsTr("Select")
                            onClicked: {
                                page.selectionMode = !page.selectionMode
                                if (!page.selectionMode)
                                    page.clearSelection()
                            }
                        }

                        Controls.Button {
                            visible: page.isPodcastLibrary
                            text: qsTr("Subscribe to feed")
                            icon.name: "application-rss+xml"
                            onClicked: subscribeDialog.open()
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        Layout.leftMargin: Kirigami.Units.largeSpacing
                        Layout.rightMargin: Kirigami.Units.largeSpacing
                        Layout.topMargin: Kirigami.Units.smallSpacing
                        spacing: Kirigami.Units.smallSpacing

                        Controls.Label {
                            text: qsTr("Filter:")
                            color: page.textDim
                            height: genreFilterCombo.height
                            verticalAlignment: Text.AlignVCenter
                        }

                        Controls.ComboBox {
                            id: genreFilterCombo
                            implicitWidth: Kirigami.Units.gridUnit * 8
                            model: page.filterOptions.genres
                            currentIndex: {
                                var i = page.filterOptions.genres.indexOf(page.libraryFilterGenre)
                                return i >= 0 ? i : 0
                            }
                            onActivated: page.libraryFilterGenre = currentText
                            Controls.ToolTip.visible: hovered
                            Controls.ToolTip.text: qsTr("Genre")
                        }

                        Controls.ComboBox {
                            id: tagFilterCombo
                            implicitWidth: Kirigami.Units.gridUnit * 8
                            model: page.filterOptions.tags
                            currentIndex: {
                                var i = page.filterOptions.tags.indexOf(page.libraryFilterTag)
                                return i >= 0 ? i : 0
                            }
                            onActivated: page.libraryFilterTag = currentText
                            Controls.ToolTip.visible: hovered
                            Controls.ToolTip.text: qsTr("Tag")
                        }

                        Controls.ComboBox {
                            id: languageFilterCombo
                            implicitWidth: Kirigami.Units.gridUnit * 8
                            model: page.filterOptions.languages
                            currentIndex: {
                                var i = page.filterOptions.languages.indexOf(page.libraryFilterLanguage)
                                return i >= 0 ? i : 0
                            }
                            onActivated: page.libraryFilterLanguage = currentText
                            Controls.ToolTip.visible: hovered
                            Controls.ToolTip.text: qsTr("Language")
                        }

                        Controls.ComboBox {
                            id: narratorFilterCombo
                            implicitWidth: Kirigami.Units.gridUnit * 9
                            model: page.filterOptions.narrators
                            currentIndex: {
                                var i = page.filterOptions.narrators.indexOf(page.libraryFilterNarrator)
                                return i >= 0 ? i : 0
                            }
                            onActivated: page.libraryFilterNarrator = currentText
                            Controls.ToolTip.visible: hovered
                            Controls.ToolTip.text: qsTr("Narrator")
                        }

                        Controls.ComboBox {
                            id: statusFilterCombo
                            implicitWidth: Kirigami.Units.gridUnit * 8
                            model: [qsTr("All"), qsTr("Unfinished"), qsTr("Finished")]
                            currentIndex: page.libraryFilterStatus === "Finished" ? 2
                                : (page.libraryFilterStatus === "Unfinished" ? 1 : 0)
                            onActivated: page.libraryFilterStatus = currentIndex === 2
                                ? "Finished" : (currentIndex === 1 ? "Unfinished" : "All")
                            Controls.ToolTip.visible: hovered
                            Controls.ToolTip.text: qsTr("Finished status")
                        }

                        Controls.Button {
                            visible: page.hasActiveLibraryFilters()
                            text: qsTr("Clear filters")
                            onClicked: page.clearLibraryFilters()
                        }
                    }

                    RowLayout {
                        visible: page.selectionMode
                        Layout.fillWidth: true
                        Layout.leftMargin: Kirigami.Units.largeSpacing
                        Layout.rightMargin: Kirigami.Units.largeSpacing
                        Layout.topMargin: Kirigami.Units.smallSpacing
                        spacing: Kirigami.Units.smallSpacing

                        Controls.Label {
                            text: qsTr("Selected: %1").arg(page.selectedCount)
                            color: page.textMain
                            font.weight: Font.DemiBold
                        }

                        Item { Layout.fillWidth: true }

                        Controls.Button {
                            text: qsTr("Mark finished")
                            enabled: page.selectedCount > 0
                            onClicked: page.markSelectedFinished()
                        }

                        Controls.Button {
                            text: qsTr("Cache offline")
                            enabled: page.selectedCount > 0
                            onClicked: page.cacheSelected()
                        }

                        Controls.Button {
                            text: qsTr("Add to collection")
                            enabled: page.selectedCount > 0
                            onClicked: page.openCollectionPicker()
                        }

                        Controls.Button {
                            text: qsTr("Cancel")
                            onClicked: {
                                page.selectionMode = false
                                page.clearSelection()
                            }
                        }
                    }

                    Controls.Label {
                        Layout.fillWidth: true
                        visible: page.actionStatus.length > 0
                        text: page.actionStatus
                        color: Theme.accent
                        wrapMode: Text.Wrap
                        leftPadding: Kirigami.Units.largeSpacing
                        rightPadding: Kirigami.Units.largeSpacing
                        topPadding: Kirigami.Units.smallSpacing
                    }

                    GridView {
                        id: allGrid
                        visible: !page.libraryListView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        cellWidth: page.libraryCellWidth
                        cellHeight: page.libraryCellHeight
                        boundsBehavior: Flickable.StopAtBounds
                        model: bookModel
                        delegate: Item {
                            width: allGrid.cellWidth
                            height: allGrid.cellHeight
                            StreamCard {
                                x: (parent.width - width) / 2
                                y: 8
                                bookId: model.id
                                bookName: model.name
                                bookAuthor: model.author
                                isEbook: model.isEbook
                                progressText: model.progressText || ""
                                progressDuration: model.progressDuration || 0
                                progressPages: model.progressPages || 0
                                trackCount: model.trackCount || 0
                                isFinished: model.isFinished || false
                                selectionMode: page.selectionMode
                                selected: page.selectedIds[model.id] === true
                                cardWidth: page.libraryCardWidth
                                onFinishedToggled: page.toggleItemFinished(model.id)
                                onClicked: page.activateBook(model.id, model.name, model.author)
                            }
                        }
                        Kirigami.PlaceholderMessage {
                            anchors.centerIn: parent
                            visible: bookModel.count === 0
                            text: page.hasActiveLibraryFilters()
                                ? qsTr("No books match the filters")
                                : qsTr("No books in this library")
                        }
                    }

                    ListView {
                        id: libraryList
                        visible: page.libraryListView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        spacing: 2
                        model: bookModel
                        delegate: Rectangle {
                            width: libraryList.width
                            height: 88
                            radius: 8
                            color: rowMouse.containsMouse ? Theme.surfaceAlt : "transparent"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Kirigami.Units.largeSpacing
                                anchors.rightMargin: Kirigami.Units.largeSpacing
                                spacing: Kirigami.Units.smallSpacing

                                Item {
                                    visible: page.selectionMode
                                    Layout.preferredWidth: 26
                                    Layout.preferredHeight: 26
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 24
                                        height: 24
                                        radius: 12
                                        color: page.selectedIds[model.id] === true ? Theme.accent : "transparent"
                                        border.width: page.selectedIds[model.id] === true ? 0 : 2
                                        border.color: Theme.iconDim
                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            visible: page.selectedIds[model.id] === true
                                            source: "checkmark"
                                            color: Theme.accentText
                                            implicitWidth: 14
                                            implicitHeight: 14
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.preferredWidth: 48
                                    Layout.preferredHeight: 72
                                    radius: 6
                                    color: Theme.coverBg
                                    clip: true
                                    Image {
                                        id: rowCoverImg
                                        anchors.fill: parent
                                        source: Api.coverUrl(model.id)
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        sourceSize.width: 96
                                        sourceSize.height: 144
                                        visible: status === Image.Ready
                                    }
                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        visible: rowCoverImg.status !== Image.Ready
                                        source: model.isEbook ? "x-office-document" : "audio-x-generic"
                                        color: Theme.iconDim
                                        implicitWidth: 22
                                        implicitHeight: 22
                                        opacity: 0.5
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Controls.Label {
                                        Layout.fillWidth: true
                                        text: model.name || qsTr("(untitled)")
                                        color: Theme.text
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }
                                    Controls.Label {
                                        Layout.fillWidth: true
                                        text: model.author || qsTr("Unknown author")
                                        color: Theme.textMuted
                                        font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }
                                    Controls.Label {
                                        Layout.fillWidth: true
                                        text: {
                                            var parts = []
                                            var dur = page.formatDuration(model.duration)
                                            if (dur.length > 0) parts.push(dur)
                                            if (model.progressText && model.progressText.length > 0)
                                                parts.push(model.progressText)
                                            if (model.isFinished) parts.push(qsTr("Finished"))
                                            return parts.join(" · ")
                                        }
                                        color: Theme.textDim
                                        font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }
                                }

                                Kirigami.Icon {
                                    visible: model.isFinished === true && !page.selectionMode
                                    source: "checkmark"
                                    color: Theme.accent
                                    implicitWidth: 18
                                    implicitHeight: 18
                                }
                            }

                            MouseArea {
                                id: rowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: page.activateBook(model.id, model.name, model.author)
                            }
                        }
                        Kirigami.PlaceholderMessage {
                            anchors.centerIn: parent
                            visible: bookModel.count === 0
                            text: page.hasActiveLibraryFilters()
                                ? qsTr("No books match the filters")
                                : qsTr("No books in this library")
                        }
                    }

                    Controls.Dialog {
                        id: collectionDialog
                        title: qsTr("Add to collection")
                        modal: true
                        x: Math.max(0, Math.round((page.width - width) / 2))
                        y: Math.max(0, Math.round((page.height - height) / 2))
                        width: Math.min(page.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 22)
                        padding: Kirigami.Units.largeSpacing
                        contentItem: ColumnLayout {
                            spacing: Kirigami.Units.smallSpacing
                            Controls.Label {
                                text: qsTr("%n book(s) selected", "", page.selectedCount)
                                color: Theme.text
                                font.weight: Font.DemiBold
                            }
                            Controls.Label {
                                visible: collectionsModel.count === 0
                                text: qsTr("No collections yet.")
                                color: Theme.textMuted
                            }
                            Repeater {
                                model: collectionsModel
                                Controls.Button {
                                    Layout.fillWidth: true
                                    text: model.name
                                    onClicked: page.addSelectedToCollection(model.id, model.name)
                                }
                            }
                            Controls.Button {
                                Layout.alignment: Qt.AlignRight
                                text: qsTr("Cancel")
                                onClicked: collectionDialog.close()
                            }
                        }
                    }

                    Controls.Dialog {
                        id: subscribeDialog
                        title: qsTr("Subscribe to podcast feed")
                        modal: true
                        x: Math.max(0, Math.round((page.width - width) / 2))
                        y: Math.max(0, Math.round((page.height - height) / 2))
                        width: Math.min(page.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 22)
                        padding: Kirigami.Units.largeSpacing
                        contentItem: ColumnLayout {
                            spacing: Kirigami.Units.smallSpacing
                            Controls.Label {
                                text: qsTr("Feed URL")
                                color: Theme.textDim
                            }
                            Controls.TextField {
                                id: feedUrlField
                                Layout.fillWidth: true
                                placeholderText: "https://example.com/feed.xml"
                            }
                            Controls.Label {
                                text: qsTr("Title (optional)")
                                color: Theme.textDim
                            }
                            Controls.TextField {
                                id: feedTitleField
                                Layout.fillWidth: true
                                placeholderText: qsTr("Podcast title")
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Item { Layout.fillWidth: true }
                                Controls.Button {
                                    text: qsTr("Cancel")
                                    onClicked: subscribeDialog.close()
                                }
                                Controls.Button {
                                    text: qsTr("Subscribe")
                                    enabled: feedUrlField.text.trim().length > 0
                                    onClicked: {
                                        Api.createPodcast(page.currentLibraryId,
                                            feedUrlField.text.trim(),
                                            feedTitleField.text.trim())
                                        page.actionStatus = qsTr("Subscribed to feed. Refreshing…")
                                        subscribeDialog.close()
                                        feedUrlField.text = ""
                                        feedTitleField.text = ""
                                    }
                                }
                            }
                        }
                    }
                }

                // Series
                GridView {
                    id: seriesList
                    clip: true
                    cellWidth: page.compactGridCellWidth
                    cellHeight: page.compactGalleryCellHeight
                    boundsBehavior: Flickable.StopAtBounds
                    model: seriesModel
                    delegate: Item {
                        width: seriesList.cellWidth
                        height: seriesList.cellHeight
                        GalleryCard {
                            x: (parent.width - width) / 2
                            y: 8
                            cardWidth: page.compactCardWidth
                            coverId: model.coverId || ""
                            iconName: "view-list-tree"
                            title: model.name
                            subtitle: qsTr("%n book(s)", "", model.count)
                            unnamedText: qsTr("(unnamed series)")
                            onClicked: {
                                var res = seriesBooks(model.name)
                                pageStack.push(Qt.resolvedUrl("FilteredBooksPage.qml"), {
                                    filterName: model.name,
                                    books: res.books,
                                    seriesNumbers: res.numbers,
                                    filterLibraryId: currentLibraryId
                                })
                            }
                        }
                    }
                    Kirigami.PlaceholderMessage {
                        anchors.centerIn: parent
                        visible: seriesModel.count === 0
                        text: qsTr("No series")
                    }
                }

                // Authors
                GridView {
                    id: authorList
                    clip: true
                    cellWidth: page.compactGridCellWidth
                    cellHeight: page.compactGalleryCellHeight
                    boundsBehavior: Flickable.StopAtBounds
                    model: authorModel
                    delegate: Item {
                        width: authorList.cellWidth
                        height: authorList.cellHeight
                        GalleryCard {
                            x: (parent.width - width) / 2
                            y: 8
                            cardWidth: page.compactCardWidth
                            isPerson: true
                            imageUrl: model.imageUrl || ""
                            title: model.name
                            subtitle: qsTr("%n book(s)", "", model.count)
                            unnamedText: qsTr("(unknown author)")
                            onClicked: {
                                if (model.id && model.id !== "") {
                                    pageStack.push(Qt.resolvedUrl("AuthorPage.qml"), {
                                        authorId: model.id,
                                        authorName: model.name
                                    })
                                } else {
                                    pageStack.push(Qt.resolvedUrl("FilteredBooksPage.qml"), {
                                        filterName: model.name,
                                        books: authorBooks(model.name),
                                        filterLibraryId: currentLibraryId
                                    })
                                }
                            }
                        }
                    }
                    Kirigami.PlaceholderMessage {
                        anchors.centerIn: parent
                        visible: authorModel.count === 0
                        text: qsTr("No authors")
                    }
                }

                // Collections
                GridView {
                    id: collectionsList
                    clip: true
                    cellWidth: page.compactGridCellWidth
                    cellHeight: page.compactGalleryCellHeight
                    boundsBehavior: Flickable.StopAtBounds
                    model: collectionsModel
                    delegate: Item {
                        width: collectionsList.cellWidth
                        height: collectionsList.cellHeight
                        GalleryCard {
                            x: (parent.width - width) / 2
                            y: 8
                            cardWidth: page.compactCardWidth
                            coverId: model.coverId || ""
                            iconName: "folder"
                            title: model.name
                            subtitle: qsTr("%n book(s)", "", model.bookCount)
                            unnamedText: qsTr("(unnamed collection)")
                            onClicked: {
                                pageStack.push(Qt.resolvedUrl("FilteredBooksPage.qml"), {
                                    filterName: model.name,
                                    books: booksByIds(JSON.parse(model.bookIds || "[]")),
                                    filterLibraryId: currentLibraryId
                                })
                            }
                        }
                    }
                    Kirigami.PlaceholderMessage {
                        anchors.centerIn: parent
                        visible: collectionsModel.count === 0
                        text: qsTr("No collections")
                    }
                }

                // Playlists
                GridView {
                    id: playlistList
                    clip: true
                    cellWidth: page.compactGridCellWidth
                    cellHeight: page.compactGalleryCellHeight
                    boundsBehavior: Flickable.StopAtBounds
                    model: playlistModel
                    delegate: Item {
                        width: playlistList.cellWidth
                        height: playlistList.cellHeight
                        GalleryCard {
                            x: (parent.width - width) / 2
                            y: 8
                            cardWidth: page.compactCardWidth
                            coverId: model.coverId || ""
                            iconName: "media-playlist-shuffle"
                            title: model.name
                            subtitle: qsTr("%n item(s)", "", model.count)
                            unnamedText: qsTr("(unnamed playlist)")
                            onClicked: {
                                pageStack.push(Qt.resolvedUrl("FilteredBooksPage.qml"), {
                                    filterName: model.name,
                                    books: booksByIds(JSON.parse(model.itemIds || "[]"), model.id),
                                    filterLibraryId: currentLibraryId
                                })
                            }
                        }
                    }
                    Kirigami.PlaceholderMessage {
                        anchors.centerIn: parent
                        visible: playlistModel.count === 0
                        text: qsTr("No playlists")
                    }
                }

                // Narrators
                GridView {
                    id: narratorList
                    clip: true
                    cellWidth: page.compactGridCellWidth
                    cellHeight: page.compactGalleryCellHeight
                    boundsBehavior: Flickable.StopAtBounds
                    model: narratorModel
                    delegate: Item {
                        width: narratorList.cellWidth
                        height: narratorList.cellHeight
                        GalleryCard {
                            x: (parent.width - width) / 2
                            y: 8
                            cardWidth: page.compactCardWidth
                            isPerson: true
                            title: model.name
                            subtitle: qsTr("%n book(s)", "", model.count)
                            unnamedText: qsTr("(unknown narrator)")
                            onClicked: {
                                pageStack.push(Qt.resolvedUrl("FilteredBooksPage.qml"), {
                                    filterName: model.name,
                                    books: narratorBooks(model.name),
                                    filterLibraryId: currentLibraryId
                                })
                            }
                        }
                    }
                    Kirigami.PlaceholderMessage {
                        anchors.centerIn: parent
                        visible: narratorModel.count === 0
                        text: qsTr("No narrators")
                    }
                }

                // Cached
                GridView {
                    id: cachedGrid
                    clip: true
                    cellWidth: page.compactGridCellWidth
                    cellHeight: page.compactGridCellHeight
                    boundsBehavior: Flickable.StopAtBounds
                    model: cachedBooksModel
                    delegate: Item {
                        width: cachedGrid.cellWidth
                        height: cachedGrid.cellHeight
                        StreamCard {
                            x: (parent.width - width) / 2
                            y: 8
                            bookId: model.id
                            bookName: model.name
                            bookAuthor: model.author
                            isEbook: model.isEbook
                            progressText: model.progressText || ""
                            progressDuration: model.progressDuration || 0
                            progressPages: model.progressPages || 0
                            trackCount: model.trackCount || 0
                            isFinished: model.isFinished || false
                            cardWidth: page.compactCardWidth
                            onFinishedToggled: page.toggleItemFinished(model.id)
                            onClicked: openBook(model.id, model.name, model.author)
                        }
                    }
                    Kirigami.PlaceholderMessage {
                        anchors.centerIn: parent
                        visible: cachedBooksModel.count === 0
                        text: qsTr("No cached books")
                    }
                }
            }
        }
    }

    Connections {
        target: Api
        function onOfflineModeChanged() {
            if (!Api.offlineMode)
                return
            rebuildContentTabModel()
            if (currentLibraryId) {
                Api.emitCachedLibraryItems(currentLibraryId)
                Api.emitCachedPlaylists()
                Api.emitCachedCollections(currentLibraryId)
            } else {
                Api.emitCachedLibraries()
            }
            pendingRequests = 0
            isLoading = false
        }
        function onLibrariesFetched(libs) {
            var prevId = currentLibraryId
            updatingLibraries = true
            libraryTabs.currentIndex = -1
            libModel.clear()
            for (var i = 0; i < libs.length; ++i)
                libModel.append(libs[i])
            if (libModel.count > 0) {
                var idx = -1
                var wantedId = _restoreLibraryId || prevId
                if (wantedId) {
                    for (var i = 0; i < libModel.count; ++i) {
                        if (libModel.get(i).id === wantedId) {
                            idx = i
                            break
                        }
                    }
                }
                // Keep the saved filters when the saved library is found.
                if (idx >= 0 && _restoreLibraryId && libModel.get(idx).id === _restoreLibraryId)
                    _keepFiltersOnLoad = true
                _restoreLibraryId = ""
                idx = idx >= 0 ? idx : 0
                libraryTabs.currentIndex = idx
                updatingLibraries = false
                var newId = libModel.get(idx).id
                if (newId !== currentLibraryId)
                    loadLibrary(newId)
            } else {
                currentLibraryId = ""
                updatingLibraries = false
            }
        }
        function onLibraryItemsFetched(items) {
            allItems = items
            searchBookIndex = Models.buildBookSearchIndex(items)
            pendingRequests--
            if (pendingRequests <= 0) isLoading = false
            rebuildTimer.start()
        }
        function onPlaylistsFetched(playlists) {
            pendingRequests--
            if (pendingRequests <= 0) isLoading = false
            playlistModel.clear()
            for (var i = 0; i < playlists.length; ++i) {
                var pl = playlists[i]
                var plItems = pl.items || []
                var itemIds = []
                for (var ii = 0; ii < plItems.length; ++ii)
                    itemIds.push(plItems[ii].libraryItemId)
                playlistModel.append({
                    id: pl.id,
                    name: pl.name || "Playlist " + (i + 1),
                    count: plItems.length,
                    itemIds: JSON.stringify(itemIds),
                    coverId: itemIds.length > 0 ? itemIds[0] : ""
                })
            }
            rebuildTimer.start()
        }
        function onCollectionsFetched(collections) {
            pendingRequests = Math.max(0, pendingRequests - 1)
            if (pendingRequests <= 0) isLoading = false
            collectionsModel.clear()
            var sorted = []
            for (var i = 0; i < collections.length; ++i) {
                var coll = collections[i]
                var collBooks = coll.books || []
                var ids = []
                for (var bi = 0; bi < collBooks.length; ++bi)
                    ids.push(collBooks[bi].id)
                sorted.push({
                    id: coll.id,
                    name: coll.name || "Collection " + (i + 1),
                    bookIds: JSON.stringify(ids),
                    bookCount: ids.length,
                    coverId: ids.length > 0 ? ids[0] : ""
                })
            }
            sorted.sort(function(a, b) { return a.name.localeCompare(b.name) })
            for (var j = 0; j < sorted.length; ++j)
                collectionsModel.append(sorted[j])
            rebuildTimer.start()
        }
        function onAuthorsFetched(authors) {
            pendingRequests = Math.max(0, pendingRequests - 1)
            if (pendingRequests <= 0) isLoading = false
            var map = {}
            for (var i = 0; i < authors.length; ++i) {
                var a = authors[i]
                if (!a || !a.name) continue
                map[a.name] = {
                    id: a.id || "",
                    hasImage: !!a.imagePath
                }
            }
            authorPhotoMap = map
            rebuildTimer.start()
        }
        function onRequestError(msg) {
            console.warn("API error:", msg)
            pendingRequests = Math.max(0, pendingRequests - 1)
            if (pendingRequests <= 0)
                isLoading = false
            lastErrorMessage = msg
        }
        function onUserProgressData(progressList) {
            progressMap = Models.buildProgressMap(progressList)
            rebuildTimer.start()
        }
        function onPersonalizedFetched(categories) {
            pendingRequests--
            if (pendingRequests <= 0) isLoading = false
            personalizedEntities = []
            if (!categories || !categories.length) return
            var personalItems = []
            for (var ci = 0; ci < categories.length; ++ci) {
                var cat = categories[ci]
                var catEntities = cat.entities || []
                if ((cat.type === "book" || cat.id === "continue-listening" || cat.id === "continue-reading") && catEntities.length > 0) {
                    for (var ei = 0; ei < catEntities.length; ++ei) {
                        var ent = catEntities[ei]
                        var prog = ent.userMediaProgress || ent.mediaProgress
                        if (prog) {
                            var lid = prog.libraryItemId || ent.id
                            if (lid && !progressMap[lid]) {
                                progressMap[lid] = prog
                            }
                            personalItems.push({ item: ent, id: lid || ent.id })
                        } else if (ent.id && progressMap[ent.id]) {
                            personalItems.push({ item: ent, id: ent.id })
                        }
                    }
                }
            }
            personalizedEntities = personalItems
            if (personalItems.length > 0)
                rebuildTimer.start()
        }
    }

    Connections {
        target: Api
        function onMediaCacheItemProgress() {
            rebuildCachedModel()
        }
        function onMediaCacheItemCached() {
            rebuildCachedModel()
        }
        function onMediaCacheTrackCached() {
            rebuildCachedModel()
        }
        function onDownloadQueueProgressChanged() {
            rebuildCachedModel()
        }
    }

    Component.onCompleted: {
        loadViewState()
        if (Api.offlineMode)
            Api.setServerUrl(AppSettings.serverUrl)
        rebuildContentTabModel()
        Api.emitCachedLibraries()
        if (Api.offlineMode) {
            pendingRequests = 0
            isLoading = false
        } else {
            Api.fetchLibraries()
        }
    }

    function loadLibrary(libId) {
        if (libId === currentLibraryId || !libId) return
        currentLibraryId = libId
        if (_keepFiltersOnLoad) {
            _keepFiltersOnLoad = false
        } else {
            clearLibraryFilters()
        }
        saveViewState()
        selectionMode = false
        clearSelection()
        actionStatus = ""
        isPodcastLibrary = false
        for (var li = 0; li < libModel.count; ++li) {
            var libEntry = libModel.get(li)
            if (libEntry.id === libId) {
                var mt = String(libEntry.mediaType || "").toLowerCase()
                var nm = String(libEntry.name || "").toLowerCase()
                isPodcastLibrary = mt === "podcast" || nm.indexOf("podcast") >= 0
                break
            }
        }
        Api.setCurrentLibraryId(libId)
        if (Api.offlineMode) {
            Api.emitCachedLibraryItems(libId)
            Api.emitCachedPlaylists()
            Api.emitCachedCollections(libId)
            pendingRequests = 0
            isLoading = false
            return
        }
        Api.emitCachedLibraryItems(libId)
        Api.emitCachedPlaylists()
        Api.emitCachedCollections(libId)
        pendingRequests = 5
        isLoading = true
        Api.fetchLibraryItems(libId)
        Api.fetchPlaylists()
        Api.fetchCollections(libId)
        Api.fetchAuthors(libId)
        Api.fetchPersonalized(libId)
    }

    function forceSync() {
        if (!currentLibraryId) return
        pendingRequests = 5
        isLoading = true
        Api.fetchLibraryItems(currentLibraryId)
        Api.fetchPlaylists()
        Api.fetchCollections(currentLibraryId)
        Api.fetchAuthors(currentLibraryId)
        Api.fetchPersonalized(currentLibraryId)
    }

    function toggleItemFinished(itemId) {
        for (var i = 0; i < allItems.length; ++i) {
            if (allItems[i].id === itemId) {
                U.setFinished(Api, allItems[i], progressMap,
                    !progressMap[itemId] || progressMap[itemId].isFinished !== true)
                return
            }
        }
    }

    function seriesBooks(name) {
        var books = []
        for (var i = 0; i < allItems.length; ++i) {
            var item = allItems[i]
            if (U.extractSeriesName(item) === name)
                books.push(item)
        }
        books.sort(U.seriesNumberCompare)
        var numbers = []
        for (var i = 0; i < books.length; ++i)
            numbers.push(U.extractSeriesNumber(books[i]))
        return { books: books, numbers: numbers }
    }

    function authorBooks(name) {
        var books = []
        for (var i = 0; i < allItems.length; ++i) {
            var item = allItems[i]
            if (U.extractAuthorName(item) === name)
                books.push(item)
        }
        return books
    }

    function narratorBooks(name) {
        var books = []
        for (var i = 0; i < allItems.length; ++i) {
            var item = allItems[i]
            if (((item.media || {}).metadata || {}).narratorName === name)
                books.push(item)
        }
        return books
    }

    function booksByIds(ids, extraId) {
        var byId = {}
        for (var i = 0; i < allItems.length; ++i)
            byId[allItems[i].id] = allItems[i]
        var books = []
        for (var i = 0; i < ids.length; ++i) {
            if (byId[ids[i]])
                books.push(byId[ids[i]])
        }
        if (extraId && byId[extraId] && ids.indexOf(extraId) < 0)
            books.push(byId[extraId])
        return books
    }

    function doSearch(query) {
        searchBooksModel.clear()
        searchSeriesModel.clear()
        searchAuthorsModel.clear()
        searchCollectionsModel.clear()
        searchPlaylistsModel.clear()

        if (query.trim().length === 0) return

        var result = Models.doSearchData(query, searchBookIndex,
            searchSeriesIndex, searchAuthorIndex,
            searchCollectionIndex, searchPlaylistIndex)

        for (var bi = 0; bi < result.books.length; ++bi)
            searchBooksModel.append(result.books[bi])
        for (var si2 = 0; si2 < result.series.length; ++si2)
            searchSeriesModel.append(result.series[si2])
        for (var ai2 = 0; ai2 < result.authors.length; ++ai2)
            searchAuthorsModel.append(result.authors[ai2])
        for (var ci2 = 0; ci2 < result.collections.length; ++ci2)
            searchCollectionsModel.append(result.collections[ci2])
        for (var pi2 = 0; pi2 < result.playlists.length; ++pi2)
            searchPlaylistsModel.append(result.playlists[pi2])
    }

    function rebuildContentTabModel() {
        var prevIndex = contentTabs.currentIndex
        contentTabModel.clear()
        if (Api.offlineMode) {
            contentTabModel.append({ text: qsTr("Cached"), iconName: "folder-download", viewIndex: 7 })
            contentTabs.currentIndex = 0
            return
        }
        contentTabModel.append({ text: qsTr("Home"), iconName: "go-home", viewIndex: 0 })
        contentTabModel.append({ text: qsTr("Library"), iconName: "view-list-details", viewIndex: 1 })
        contentTabModel.append({ text: qsTr("Series"), iconName: "view-list-tree", viewIndex: 2 })
        contentTabModel.append({ text: qsTr("Authors"), iconName: "user-properties", viewIndex: 3 })
        contentTabModel.append({ text: qsTr("Collections"), iconName: "folder", viewIndex: 4 })
        if (isAudiobookLibrary) {
            contentTabModel.append({ text: qsTr("Playlists"), iconName: "media-playlist-shuffle", viewIndex: 5 })
            contentTabModel.append({ text: qsTr("Narrators"), iconName: "view-media-artist", viewIndex: 6 })
        }
        contentTabModel.append({ text: qsTr("Cached"), iconName: "folder-download", viewIndex: 7 })
        if (prevIndex >= 0 && prevIndex < contentTabModel.count)
            contentTabs.currentIndex = prevIndex
        if (contentTabs.currentIndex >= contentTabModel.count)
            contentTabs.currentIndex = Math.max(0, contentTabModel.count - 1)
    }

    function rebuildModels() {
        var storedProgress = Api.userProgress()
        if (storedProgress && storedProgress.length > 0)
            progressMap = Models.buildProgressMap(storedProgress)

        var data = Models.rebuildModelsData(allItems, progressMap, personalizedEntities)

        data.bookEntries.sort(function(a, b) {
            switch (page.librarySort) {
            case 1: return b.name.localeCompare(a.name)
            case 2: return a.author.localeCompare(b.author) || a.name.localeCompare(b.name)
            case 3: return (b.addedAt || 0) - (a.addedAt || 0) || a.name.localeCompare(b.name)
            case 4: return (a.addedAt || 0) - (b.addedAt || 0) || a.name.localeCompare(b.name)
            case 5: return (b.publishedYear || 0) - (a.publishedYear || 0) || a.name.localeCompare(b.name)
            case 6: return (b.duration || 0) - (a.duration || 0) || a.name.localeCompare(b.name)
            default: return a.name.localeCompare(b.name)
            }
        })

        var allEntries = data.bookEntries
        var opts = collectFilterOptions(allEntries)
        filterOptions = opts
        if (opts.genres.indexOf(libraryFilterGenre) < 0) libraryFilterGenre = "All"
        if (opts.tags.indexOf(libraryFilterTag) < 0) libraryFilterTag = "All"
        if (opts.languages.indexOf(libraryFilterLanguage) < 0) libraryFilterLanguage = "All"
        if (opts.narrators.indexOf(libraryFilterNarrator) < 0) libraryFilterNarrator = "All"

        bookModel.clear()
        for (var bi = 0; bi < allEntries.length; ++bi) {
            if (entryMatchesFilters(allEntries[bi]))
                bookModel.append(allEntries[bi])
        }

        // Shelves on the Home page.
        var recent = allEntries.slice(0)
        recent.sort(function(a, b) {
            return (b.addedAt || 0) - (a.addedAt || 0) || a.name.localeCompare(b.name)
        })
        recentlyAddedModel.clear()
        for (var ri = 0; ri < Math.min(12, recent.length); ++ri)
            recentlyAddedModel.append(recent[ri])

        var again = []
        for (var ai3 = 0; ai3 < allEntries.length; ++ai3) {
            var e3 = allEntries[ai3]
            if (e3.isFinished || e3.progressDuration > 0
                || (e3.progressText && e3.progressText.length > 0))
                again.push(e3)
        }
        again.sort(function(a, b) {
            var la = a.lastUpdate || a.finishedAt || 0
            var lb = b.lastUpdate || b.finishedAt || 0
            return lb - la || a.name.localeCompare(b.name)
        })
        listenAgainModel.clear()
        for (var li2 = 0; li2 < Math.min(12, again.length); ++li2)
            listenAgainModel.append(again[li2])

        seriesModel.clear()
        for (var si = 0; si < data.seriesEntries.length; ++si)
            seriesModel.append(data.seriesEntries[si])

        authorModel.clear()
        for (var ai = 0; ai < data.authorEntries.length; ++ai) {
            var ae = data.authorEntries[ai]
            var ap = authorPhotoMap[ae.name]
            var aeOut = { name: ae.name, count: ae.count, coverId: "",
                          imageUrl: "", id: (ap && ap.id) ? ap.id : "" }
            if (ap && ap.hasImage && ap.id)
                aeOut.imageUrl = Api.authorImageUrl(ap.id)
            authorModel.append(aeOut)
        }

        narratorModel.clear()
        for (var ni = 0; ni < data.narratorEntries.length; ++ni)
            narratorModel.append(data.narratorEntries[ni])

        inProgressSeriesModel.clear()
        for (var psi = 0; psi < data.inProgressSeriesEntries.length; ++psi)
            inProgressSeriesModel.append(data.inProgressSeriesEntries[psi])

        inProgressBooksModel.clear()
        for (var ipi = 0; ipi < data.inProgressBooks.length; ++ipi)
            inProgressBooksModel.append(data.inProgressBooks[ipi])

        isAudiobookLibrary = data.hasAudiobooks
        rebuildCachedModel()
        rebuildSearchEntityIndexes()

        // Restore the saved section tab once the library types are known,
        // then start saving view state changes.
        if (_restoreContentTab >= 0) {
            contentTabs.currentIndex = Math.max(0, Math.min(_restoreContentTab,
                contentTabModel.count - 1))
            _restoreContentTab = -1
        }
        if (!_viewStateReady) {
            _viewStateReady = true
            saveViewState()
        }
    }

    function rebuildSearchEntityIndexes() {
        var series = []
        for (var si = 0; si < seriesModel.count; ++si) {
            var s = seriesModel.get(si)
            series.push({ name: s.name, count: s.count,
                          coverId: s.coverId || "",
                          nameLower: (s.name || "").toLowerCase() })
        }
        searchSeriesIndex = series

        var authors = []
        for (var ai = 0; ai < authorModel.count; ++ai) {
            var a = authorModel.get(ai)
            authors.push({ name: a.name, count: a.count,
                           coverId: a.coverId || "",
                           imageUrl: a.imageUrl || "",
                           nameLower: (a.name || "").toLowerCase() })
        }
        searchAuthorIndex = authors

        var collections = []
        for (var ci = 0; ci < collectionsModel.count; ++ci) {
            var c = collectionsModel.get(ci)
            collections.push({ name: c.name, bookCount: c.bookCount,
                               bookIds: c.bookIds,
                               coverId: c.coverId || "",
                               nameLower: (c.name || "").toLowerCase() })
        }
        searchCollectionIndex = collections

        var playlists = []
        for (var pi = 0; pi < playlistModel.count; ++pi) {
            var pl = playlistModel.get(pi)
            playlists.push({ name: pl.name, count: pl.count,
                             itemIds: pl.itemIds, id: pl.id,
                             coverId: pl.coverId || "",
                             nameLower: (pl.name || "").toLowerCase() })
        }
        searchPlaylistIndex = playlists
    }

    function rebuildCachedModel() {
        cachedBooksModel.clear()
        for (var i = 0; i < bookModel.count; ++i) {
            var entry = bookModel.get(i)
            if (Api.itemCacheProgress(entry.id) > 0)
                cachedBooksModel.append(entry)
        }
    }

    function contentViewIndex(tabIndex) {
        if (tabIndex < 0 || tabIndex >= contentTabModel.count)
            return 0
        return contentTabModel.get(tabIndex).viewIndex
    }






}
