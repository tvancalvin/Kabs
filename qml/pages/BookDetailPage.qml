// Book detail page: cover/metadata, playback controls, chapters/tracks
// tabs, mark finished, cache/offline, open in web, bookmarks, and the
// "Add to list" dialog for collections and playlists. Playback start passes
// chapter start times to AudioEngine for "End of chapter" sleep and applies
// the rewind-on-resume setting through AudioEngine.resumeStartSeconds().
import QtCore
import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Controls 2.15
import QtQuick.Dialogs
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
    id: page
    title: bookName || qsTr("Book")

    header: KabsHeader {
        headerTitle: page.bookName || qsTr("Book")
        showBack: true
    }

    property string bookId: ""
    property string libraryId: ""
    property string bookName: ""
    property string bookAuthor: ""
    property string bookAuthorId: ""
    property var bookmarkList: []
    property var collectionEntries: []
    property var playlistEntries: []

    property bool isEbook: false
    property string bookFormat: ""
    property int currentPage: 0
    property int totalPages: 0
    property string narratorName: ""
    property string seriesName: ""
    property string descriptionText: ""
    property string publishYear: ""
    property string publisher: ""
    property string language: ""
    property string isbn: ""
    property var genres: []
    property double savedProgress: 0.0
    property double bookDuration: 0.0
    property bool isFinished: false
    property var trackDurationsMs: []
    property int trackCount: 0
    property bool isCaching: false
    property double cacheProgress: 0.0
    property int pendingSaveIndex: -1
    property var exportStates: ({})
    ListModel { id: chaptersModel }
    property bool isCurrentBook: {
        if (!Api.playerEngine) return false
        var src = String(Api.playerEngine.source)
        return src.indexOf(bookId) >= 0
    }
    property double liveProgress: isCurrentBook && Api.playerEngine && Api.playerEngine.bookDuration > 0
        ? Api.playerEngine.bookPosition / 1000 : savedProgress
    property double liveDuration: isCurrentBook && Api.playerEngine && Api.playerEngine.bookDuration > 0
        ? Api.playerEngine.bookDuration / 1000 : bookDuration

    ColumnLayout {
        width: parent.width
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing

            Rectangle {
                Layout.preferredWidth: 232
                Layout.preferredHeight: 348
                Layout.alignment: Qt.AlignTop
                radius: 12
                color: Theme.surface
                clip: true

                Image {
                    id: coverImage
                    anchors.fill: parent
                    source: Api.coverUrl(bookId)
                    sourceSize.width: 464
                    sourceSize.height: 696
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: status === Image.Ready

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        source: isEbook ? "x-office-document" : "audio-x-generic"
                        width: 64
                        height: 64
                        color: Theme.iconDim
                        visible: parent.status !== Image.Ready
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: isEbook ? qsTr("EBOOK") : qsTr("AUDIOBOOK")
                    color: Theme.accent
                    font.weight: Font.DemiBold
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize - 2
                    font.letterSpacing: 1.5
                }

                Kirigami.Heading {
                    text: bookName || qsTr("(untitled)")
                    level: 1
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                    color: Theme.text
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: authorLabel.implicitHeight
                    visible: bookAuthor !== ""

                    Controls.Label {
                        id: authorLabel
                        text: bookAuthor
                        color: Theme.textDim
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize + 1
                        anchors.left: parent.left
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        hoverEnabled: true
                        onClicked: openAuthor()
                    }
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: seriesLabel.implicitHeight
                    visible: seriesName !== ""

                    Controls.Label {
                        id: seriesLabel
                        text: qsTr("Series: %1").arg(seriesName)
                        color: Theme.textDim
                        font.italic: true
                        anchors.left: parent.left
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        hoverEnabled: true
                        onClicked: pushFilteredBy("series", seriesName)
                    }
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: narratorLabel.implicitHeight
                    visible: narratorName !== ""

                    Controls.Label {
                        id: narratorLabel
                        text: qsTr("Narrated by %1").arg(narratorName)
                        color: Theme.textDim
                        anchors.left: parent.left
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        hoverEnabled: true
                        onClicked: pushFilteredBy("narrator", narratorName)
                    }
                }

                Controls.Button {
                    id: streamButton
                    Layout.preferredWidth: 260
                    Layout.topMargin: Kirigami.Units.smallSpacing
                    visible: bookId !== ""
                    enabled: bookId !== ""
                    icon.name: isEbook
                        ? "x-office-document"
                        : (isCurrentBook && Api.playerEngine.playing
                            ? "media-playback-pause"
                            : "media-playback-start")
                    text: {
                        if (isEbook) return qsTr("Read")
                        if (isCurrentBook) return Api.playerEngine.playing ? qsTr("Pause") : qsTr("Play")
                        if (isFinished) return qsTr("Replay")
                        if (savedProgress > 0) return qsTr("Resume")
                        return qsTr("Stream")
                    }
                    background: Rectangle {
                        radius: 22
                        color: !streamButton.enabled
                            ? Theme.track
                            : (streamButton.hovered ? Theme.accentHover : Theme.accent)
                    }
                    contentItem: RowLayout {
                        spacing: Kirigami.Units.smallSpacing

                        Kirigami.Icon {
                            source: streamButton.icon.name
                            color: streamButton.enabled ? Theme.accentText : Theme.iconDim
                            implicitWidth: 18
                            implicitHeight: 18
                        }

                        Controls.Label {
                            text: streamButton.text
                            color: streamButton.enabled ? Theme.accentText : Theme.iconDim
                            font.weight: Font.Bold
                        }
                    }
                    onClicked: {
                        if (isEbook) {
                            applyServerProgress()
                            pageStack.push(Qt.resolvedUrl("BookReaderPage.qml"), {
                                bookId: bookId,
                                bookName: bookName,
                                currentPage: currentPage,
                                totalPages: totalPages,
                                requestedFormat: bookFormat
                            })
                        } else if (isCurrentBook && Api.playerEngine.playing) {
                            Api.playerEngine.pause()
                        } else {
                            startPlayback()
                        }
                    }
                }

                Rectangle {
                    visible: bookId !== "" && (isEbook ? totalPages > 0 : liveDuration > 0)
                    Layout.fillWidth: true
                    Layout.maximumWidth: Kirigami.Units.gridUnit * 28
                    Layout.topMargin: Kirigami.Units.smallSpacing
                    radius: 12
                    color: Theme.surface
                    border.width: 1
                    border.color: Theme.border
                    implicitHeight: progressBoxLayout.implicitHeight + Kirigami.Units.largeSpacing * 2

                    ColumnLayout {
                        id: progressBoxLayout
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: Kirigami.Units.largeSpacing
                        spacing: Kirigami.Units.smallSpacing

                        Controls.Label {
                            color: Theme.text
                            font.weight: Font.DemiBold
                            text: {
                                if (isFinished) return qsTr("Your Progress: 100%")
                                if (isEbook) {
                                    if (totalPages > 0 && currentPage > 0)
                                        return qsTr("Your Progress: %1%").arg(Math.round(currentPage / totalPages * 100))
                                    return qsTr("Not started")
                                }
                                if (liveProgress > 0 && liveDuration > 0)
                                    return qsTr("Your Progress: %1%").arg(Math.round(liveProgress / liveDuration * 100))
                                return qsTr("Not started")
                            }
                        }

                        AccentProgressBar {
                            Layout.fillWidth: true
                            from: 0
                            to: 1
                            value: isFinished ? 1
                                : (isEbook
                                    ? (totalPages > 0 ? currentPage / totalPages : 0)
                                    : (liveDuration > 0 ? liveProgress / liveDuration : 0))
                            visible: isFinished || (isEbook ? currentPage > 0 : liveProgress > 0)
                        }

                        Controls.Label {
                            color: Theme.textDim
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
                            text: {
                                if (isFinished) return qsTr("Finished")
                                if (isEbook)
                                    return totalPages > 0 ? qsTr("%1 of %2 pages").arg(currentPage).arg(totalPages) : ""
                                if (liveProgress > 0 && liveDuration > 0)
                                    return qsTr("%1 remaining").arg(U.formatDuration(Math.max(0, liveDuration - liveProgress)))
                                return U.formatDuration(liveDuration)
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.maximumWidth: Kirigami.Units.gridUnit * 28
                    Layout.topMargin: Kirigami.Units.smallSpacing
                    spacing: Kirigami.Units.smallSpacing
                    visible: bookId !== ""

                    Controls.Button {
                        id: finishButton
                        Layout.fillWidth: true
                        implicitHeight: 32
                        leftPadding: 8
                        rightPadding: 8
                        enabled: isEbook ? totalPages > 0 : liveDuration > 0
                        text: isFinished ? qsTr("Mark unfinished") : qsTr("Mark finished")
                        icon.name: isFinished ? "edit-undo" : "dialog-ok-apply"
                        background: Rectangle {
                            radius: 8
                            color: finishButton.hovered && finishButton.enabled ? Theme.hover : Theme.buttonBg
                            border.width: 1
                            border.color: finishButton.enabled ? Theme.borderStrong : Theme.border
                        }
                        contentItem: RowLayout {
                            spacing: Kirigami.Units.smallSpacing
                            Kirigami.Icon {
                                source: finishButton.icon.name
                                color: finishButton.enabled ? Theme.textDim : Theme.textFaint
                                implicitWidth: 15
                                implicitHeight: 15
                            }
                            Controls.Label {
                                text: finishButton.text
                                color: finishButton.enabled ? Theme.text : Theme.textFaint
                                font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                        onClicked: setBookFinished(!isFinished)
                    }

                    Controls.Button {
                        id: cacheButton
                        Layout.fillWidth: true
                        implicitHeight: 32
                        leftPadding: 8
                        rightPadding: 8
                        text: {
                            if (isCaching) return qsTr("Downloading...")
                            if (cacheProgress >= 1.0) return qsTr("Remove cache")
                            return qsTr("Cache offline")
                        }
                        icon.name: cacheProgress >= 1.0 ? "edit-delete" : "document-save"
                        enabled: !isCaching
                        background: Rectangle {
                            radius: 8
                            color: cacheButton.hovered && cacheButton.enabled ? Theme.hover : Theme.buttonBg
                            border.width: 1
                            border.color: cacheButton.enabled ? Theme.borderStrong : Theme.border
                        }
                        contentItem: RowLayout {
                            spacing: Kirigami.Units.smallSpacing
                            Kirigami.Icon {
                                source: cacheButton.icon.name
                                color: cacheButton.enabled ? Theme.textDim : Theme.textFaint
                                implicitWidth: 15
                                implicitHeight: 15
                            }
                            Controls.Label {
                                text: cacheButton.text
                                color: cacheButton.enabled ? Theme.text : Theme.textFaint
                                font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                        onClicked: {
                            if (cacheProgress >= 1.0) {
                                Api.removeCachedItem(bookId)
                                cacheProgress = 0.0
                            } else if (trackCount > 0) {
                                isCaching = true
                                Api.cacheItem(bookId, trackCount)
                            }
                        }
                    }

                    Controls.Button {
                        id: webButton
                        Layout.fillWidth: true
                        implicitHeight: 32
                        leftPadding: 8
                        rightPadding: 8
                        text: qsTr("Open in Web")
                        icon.name: "globe"
                        background: Rectangle {
                            radius: 8
                            color: webButton.hovered ? Theme.hover : Theme.buttonBg
                            border.width: 1
                            border.color: Theme.borderStrong
                        }
                        contentItem: RowLayout {
                            spacing: Kirigami.Units.smallSpacing
                            Kirigami.Icon {
                                source: "globe"
                                color: Theme.textDim
                                implicitWidth: 15
                                implicitHeight: 15
                            }
                            Controls.Label {
                                text: webButton.text
                                color: Theme.text
                                font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                        onClicked: Qt.openUrlExternally(AppSettings.serverUrl + AppSettings.webPath + "/item/" + bookId)
                    }

                    Controls.Button {
                        id: listButton
                        Layout.fillWidth: true
                        implicitHeight: 32
                        leftPadding: 8
                        rightPadding: 8
                        text: qsTr("Add to list")
                        icon.name: "list-add"
                        background: Rectangle {
                            radius: 8
                            color: listButton.hovered ? Theme.hover : Theme.buttonBg
                            border.width: 1
                            border.color: Theme.borderStrong
                        }
                        contentItem: RowLayout {
                            spacing: Kirigami.Units.smallSpacing
                            Kirigami.Icon {
                                source: "list-add"
                                color: Theme.textDim
                                implicitWidth: 15
                                implicitHeight: 15
                            }
                            Controls.Label {
                                text: listButton.text
                                color: Theme.text
                                font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                        onClicked: {
                            collectionEntries = []
                            playlistEntries = []
                            listDialog.open()
                            if (libraryId !== "")
                                Api.fetchCollections(libraryId)
                            Api.fetchPlaylists()
                        }
                    }
                }

                Controls.ProgressBar {
                    Layout.fillWidth: true
                    Layout.maximumWidth: Kirigami.Units.gridUnit * 28
                    visible: isCaching && cacheProgress < 1.0
                    from: 0.0
                    to: 1.0
                    value: cacheProgress
                }

                Controls.Label {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: {
                        if (isCaching && cacheProgress < 1.0)
                            return Math.round(cacheProgress * trackCount) + " / " + trackCount + (isEbook ? qsTr(" files") : qsTr(" tracks"))
                        if (cacheProgress >= 1.0)
                            return qsTr("Cached offline")
                        return ""
                    }
                    color: Theme.textDim
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize - 2
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            radius: 12
            color: Theme.surface
            border.width: 1
            border.color: Theme.border
            visible: genres.length > 0
                       || publishYear !== "" || publisher !== "" || language !== "" || isbn !== ""
            implicitHeight: detailsBoxLayout.implicitHeight + Kirigami.Units.largeSpacing * 2

            ColumnLayout {
                id: detailsBoxLayout
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Flow {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    visible: genres.length > 0

                    Repeater {
                        model: genres
                        Rectangle {
                            radius: 10
                            color: Theme.accentSoft
                            implicitHeight: genreLabel.implicitHeight + 8
                            implicitWidth: genreLabel.implicitWidth + 20

                            Controls.Label {
                                id: genreLabel
                                anchors.centerIn: parent
                                text: modelData
                                color: Theme.accent
                                font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
                            }
                        }
                    }
                }

                GridLayout {
                    columns: 2
                    columnSpacing: Kirigami.Units.largeSpacing
                    rowSpacing: 2
                    Layout.fillWidth: true
                    visible: publishYear !== "" || publisher !== "" || language !== "" || isbn !== ""

                    Controls.Label { text: qsTr("Published:"); color: Theme.textDim; visible: publishYear !== "" }
                    Controls.Label { text: publishYear; color: Theme.text; visible: publishYear !== "" }

                    Controls.Label { text: qsTr("Publisher:"); color: Theme.textDim; visible: publisher !== "" }
                    Controls.Label { text: publisher; color: Theme.text; visible: publisher !== "" }

                    Controls.Label { text: qsTr("Language:"); color: Theme.textDim; visible: language !== "" }
                    Controls.Label { text: language; color: Theme.text; visible: language !== "" }

                    Controls.Label { text: qsTr("ISBN:"); color: Theme.textDim; visible: isbn !== "" }
                    Controls.Label { text: isbn; color: Theme.text; visible: isbn !== "" }
                }
            }
        }

        Controls.Label {
            text: descriptionText
            visible: text !== ""
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            color: Theme.text
        }

        Rectangle {
            visible: !isEbook && bookId !== ""
            Layout.fillWidth: true
            radius: 12
            color: Theme.surface
            border.width: 1
            border.color: Theme.border
            implicitHeight: bookmarksLayout.implicitHeight + Kirigami.Units.largeSpacing * 2

            ColumnLayout {
                id: bookmarksLayout
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    Kirigami.Heading {
                        level: 3
                        text: qsTr("Bookmarks")
                        color: Theme.text
                        Layout.fillWidth: true
                    }

                    Controls.Button {
                        implicitHeight: 30
                        text: qsTr("Add bookmark")
                        icon.name: "bookmark-new"
                        onClicked: {
                            bookmarkAddField.text = qsTr("Bookmark at %1")
                                .arg(formatMarkTime(currentMarkTime()))
                            addBookmarkDialog.open()
                        }
                    }
                }

                Controls.Label {
                    visible: bookmarkList.length === 0
                    text: qsTr("No bookmarks yet. Add one at the current position.")
                    color: Theme.textDim
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }

                Repeater {
                    model: bookmarkList
                    delegate: RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        Controls.ToolButton {
                            icon.name: "media-playback-start"
                            Controls.ToolTip.visible: hovered
                            Controls.ToolTip.text: qsTr("Play from here")
                            onClicked: playChapter(modelData.time || 0)
                        }
                        Controls.Label {
                            text: modelData.title || qsTr("Bookmark")
                            color: Theme.text
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Controls.Label {
                            text: formatMarkTime(modelData.time || 0)
                            color: Theme.textDim
                        }
                        Controls.ToolButton {
                            icon.name: "edit-rename"
                            Controls.ToolTip.visible: hovered
                            Controls.ToolTip.text: qsTr("Rename bookmark")
                            onClicked: {
                                renameDialog.bookmarkId = modelData.id
                                renameField.text = modelData.title || ""
                                renameDialog.open()
                            }
                        }
                        Controls.ToolButton {
                            icon.name: "edit-delete"
                            Controls.ToolTip.visible: hovered
                            Controls.ToolTip.text: qsTr("Delete bookmark")
                            onClicked: AppSettings.removeBookmark(bookId, modelData.id)
                        }
                    }
                }
            }
        }

        Controls.TabBar {
            id: detailTabs
            visible: !isEbook && chaptersModel.count > 0
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignLeft
            spacing: Kirigami.Units.smallSpacing
            background: Rectangle { color: "transparent" }

            StyledTabButton {
                text: qsTr("Chapters")
                iconName: "view-list-text"
            }
            StyledTabButton {
                text: qsTr("Tracks")
                iconName: "audio-x-generic"
            }
        }

        Kirigami.Heading {
            level: 3
            text: qsTr("Files")
            visible: isEbook && tracksModel.count > 0
            color: Theme.text
        }

        Kirigami.CardsListView {
            id: chaptersList
            visible: !isEbook && chaptersModel.count > 0 && detailTabs.currentIndex === 0
            model: chaptersModel
            implicitHeight: visible ? contentHeight : 0
            interactive: false
            Layout.fillWidth: true

            delegate: Kirigami.AbstractCard {
                contentItem: RowLayout {
                    spacing: Kirigami.Units.smallSpacing
                    Controls.Label {
                        text: model.title || qsTr("Chapter %1").arg(index + 1)
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        color: Theme.text
                    }
                    Controls.Label {
                        text: U.formatDuration(model.start || 0)
                        color: Theme.textDim
                    }
                    Controls.ToolButton {
                        icon.name: "media-playback-start"
                        Controls.ToolTip.visible: hovered
                        Controls.ToolTip.text: qsTr("Play chapter")
                        onClicked: playChapter(model.start || 0)
                    }
                }
            }
        }

        Kirigami.CardsListView {
            id: tracksList
            visible: isEbook ? tracksModel.count > 0
                : (chaptersModel.count === 0 ? tracksModel.count > 0
                    : detailTabs.currentIndex === 1)
            model: ListModel { id: tracksModel }
            implicitHeight: visible ? contentHeight : 0
            interactive: false
            Layout.fillWidth: true

            delegate: Kirigami.AbstractCard {
                contentItem: RowLayout {
                    spacing: Kirigami.Units.smallSpacing
                    Controls.Label {
                        text: model.title || (isEbook ? qsTr("Ebook %1").arg(index + 1) : qsTr("Track %1").arg(index + 1))
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        color: Theme.text
                    }
                    Controls.Label {
                        text: !isEbook && model.duration ? U.formatDuration(model.duration) : ""
                        color: Theme.textDim
                    }
                    Controls.ToolButton {
                        visible: !isEbook
                        readonly property bool isCurrentTrack: isCurrentBook
                            && Api.playerEngine
                            && Api.playerEngine.currentTrackIndex === index
                        icon.name: isCurrentTrack && Api.playerEngine.playing
                            ? "media-playback-pause" : "media-playback-start"
                        enabled: !AppSettings.playerLocked
                        onClicked: {
                            var eng = Api.playerEngine
                            if (!eng) return
                            if (isCurrentTrack) {
                                if (eng.playing)
                                    eng.pause()
                                else
                                    eng.play()
                            } else {
                                eng.currentAuthor = bookAuthor
                                eng.currentArtUrl = Api.coverUrl(bookId)
                                eng.setBookInfo(bookName, index, trackDurationsMs, trackTitles())
                                syncChaptersToPlayer(eng)
                                eng.currentTrackName = model.title || qsTr("Track %1").arg(index + 1)
                                eng.source = Api.playbackUrl(bookId, index)
                                eng.play()
                            }
                        }
                    }
                    Controls.ToolButton {
                        visible: isEbook
                        icon.name: "x-office-document"
                        onClicked: {
                            applyServerProgress()
                            pageStack.push(Qt.resolvedUrl("BookReaderPage.qml"), {
                                bookId: bookId,
                                bookName: bookName,
                                currentPage: currentPage,
                                totalPages: totalPages,
                                requestedFormat: bookFormat
                            })
                        }
                    }
                    Controls.Label {
                        visible: index in exportStates
                        text: {
                            var s = exportStates[index]
                            if (!s) return ""
                            return s.totalBytes > 0
                                ? U.formatBytes(s.bytesReceived) + " / " + U.formatBytes(s.totalBytes)
                                : ""
                        }
                        color: Kirigami.Theme.disabledTextColor
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize - 2
                    }
                    Controls.ProgressBar {
                        visible: index in exportStates
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 4
                        from: 0.0; to: 1.0
                        value: {
                            var s = exportStates[index]
                            return s && s.totalBytes > 0 ? s.bytesReceived / s.totalBytes : 0.0
                        }
                    }
                    Controls.ToolButton {
                        icon.name: (index in exportStates) ? "view-refresh" : "document-save-as"
                        visible: Api.canDownload
                        enabled: !(index in exportStates) && bookId !== ""
                        Controls.ToolTip.text: qsTr("Save file")
                        onClicked: {
                            page.pendingSaveIndex = index
                            saveDialog.selectedFile = saveDialog.suggestedFileUrl(
                                model.title || (isEbook ? qsTr("Ebook %1").arg(index + 1) : qsTr("Track %1").arg(index + 1)))
                            saveDialog.open()
                        }
                    }
                }
            }
        }
    }

    FileDialog {
        id: saveDialog
        title: qsTr("Save file")
        fileMode: FileDialog.SaveFile
        currentFolder: StandardPaths.standardLocations(StandardPaths.DownloadLocation)[0]
        function suggestedFileUrl(name) {
            var folder = String(currentFolder).replace(/^file:\/\//, "").replace(/\/$/, "")
            var safe = U.safeFileName(name)
            return "file://" + folder + "/" + safe.split("/").map(encodeURIComponent).join("/")
        }
        onAccepted: {
            var idx = page.pendingSaveIndex
            var copy = {}
            var old = page.exportStates
            for (var k in old) copy[k] = old[k]
            copy[idx] = { bytesReceived: 0, totalBytes: 0 }
            page.exportStates = copy
            Api.exportItemFile(bookId, idx, String(selectedFile))
        }
    }

    Controls.Dialog {
        id: addBookmarkDialog
        title: qsTr("Add bookmark")
        modal: true
        anchors.centerIn: Overlay.overlay
        width: Math.min(page.width - 80, 420)
        standardButtons: Controls.Dialog.Cancel | Controls.Dialog.Ok

        onAccepted: {
            var t = currentMarkTime()
            var title = bookmarkAddField.text.trim()
            if (title === "")
                title = qsTr("Bookmark at %1").arg(formatMarkTime(t))
            AppSettings.addBookmark(bookId, t, title)
            loadBookmarks()
        }

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            Controls.Label {
                text: qsTr("Bookmark name:")
                color: Theme.text
            }
            Controls.TextField {
                id: bookmarkAddField
                Layout.fillWidth: true
                selectByMouse: true
                onAccepted: addBookmarkDialog.accept()
            }
        }
    }

    Controls.Dialog {
        id: renameDialog
        property string bookmarkId: ""
        title: qsTr("Rename bookmark")
        modal: true
        anchors.centerIn: Overlay.overlay
        width: Math.min(page.width - 80, 420)
        standardButtons: Controls.Dialog.Cancel | Controls.Dialog.Ok

        onAccepted: {
            AppSettings.renameBookmark(bookId, bookmarkId, renameField.text.trim())
            loadBookmarks()
        }

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            Controls.Label {
                text: qsTr("Bookmark name:")
                color: Theme.text
            }
            Controls.TextField {
                id: renameField
                Layout.fillWidth: true
                selectByMouse: true
                onAccepted: renameDialog.accept()
            }
        }
    }

    Controls.Dialog {
        id: listDialog
        title: qsTr("Add to collection or playlist")
        modal: true
        anchors.centerIn: Overlay.overlay
        width: Math.min(page.width - 80, 520)
        height: Math.min(page.height - 80, 480)
        standardButtons: Controls.Dialog.Close

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing

            Controls.ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                ColumnLayout {
                    width: parent.width
                    spacing: Kirigami.Units.smallSpacing

                    Kirigami.Heading {
                        level: 3
                        text: qsTr("Collections")
                        color: Theme.text
                    }
                    Controls.Label {
                        visible: collectionEntries.length === 0
                        text: qsTr("No collections in this library.")
                        color: Theme.textDim
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }
                    Repeater {
                        model: collectionEntries
                        delegate: RowLayout {
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing
                            Controls.Label {
                                text: modelData.name || qsTr("(unnamed collection)")
                                color: Theme.text
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Controls.Button {
                                readonly property bool member: collectionHasBook(modelData)
                                text: member ? qsTr("Remove") : qsTr("Add")
                                icon.name: member ? "list-remove" : "list-add"
                                onClicked: {
                                    if (member)
                                        Api.removeFromCollection(modelData.id, bookId)
                                    else
                                        Api.addToCollection(modelData.id, bookId)
                                }
                            }
                        }
                    }

                    Controls.Label {
                        Layout.topMargin: Kirigami.Units.smallSpacing
                        text: qsTr("Playlists")
                        color: Theme.text
                        font.weight: Font.DemiBold
                    }
                    Controls.Label {
                        visible: playlistEntries.length === 0
                        text: qsTr("No playlists.")
                        color: Theme.textDim
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }
                    Repeater {
                        model: playlistEntries
                        delegate: RowLayout {
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing
                            Controls.Label {
                                text: modelData.name || qsTr("(unnamed playlist)")
                                color: Theme.text
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Controls.Button {
                                readonly property int itemIndex: playlistIndexOf(modelData)
                                readonly property bool member: itemIndex >= 0
                                text: member ? qsTr("Remove") : qsTr("Add")
                                icon.name: member ? "list-remove" : "list-add"
                                onClicked: {
                                    if (member)
                                        Api.removeFromPlaylist(modelData.id, itemIndex)
                                    else
                                        Api.addToPlaylist(modelData.id, bookId)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: progressTimer
        interval: Math.max(1000, AppSettings.progressInterval * 1000)
        repeat: true
        running: bookId !== ""
        onTriggered: {
            if (isEbook) {
                if (currentPage > 0)
                    Api.updateProgress(bookId, 0, 0, -1, currentPage, totalPages)
            } else {
                var eng = Api.playerEngine
                if (eng && eng.playing && eng.duration > 0)
                    Api.updateProgress(bookId, eng.bookPosition / 1000, eng.bookDuration / 1000, -1)
            }
        }
    }

    Connections {
        target: AppSettings
        function onProgressIntervalChanged() {
            progressTimer.interval = Math.max(1000, AppSettings.progressInterval * 1000)
        }
        function onBookmarksChanged(id) {
            if (id === bookId)
                loadBookmarks()
        }
    }

    Connections {
        target: Api
        function onCollectionsFetched(collections) {
            if (listDialog.opened)
                collectionEntries = collections || []
        }
        function onPlaylistsFetched(playlists) {
            if (listDialog.opened)
                playlistEntries = playlists || []
        }
        function onRequestError(message) {
            if (listDialog.opened)
                console.warn("List action error:", message)
        }
    }

    Connections {
        target: AppSettings
        function onBookmarksChanged(bookId) {
            if (bookId === page.bookId)
                loadBookmarks()
        }
    }

    Connections {
        target: Api
        function onItemFetched(item) {
            var media = item.media || {}
            var metadata = media.metadata || {}

            bookName = metadata.title || bookName
            bookAuthor = metadata.authorName || bookAuthor
            var metaAuthors = metadata.authors || item.authors || []
            if (metaAuthors.length > 0 && metaAuthors[0] && metaAuthors[0].id)
                bookAuthorId = metaAuthors[0].id
            else if (item.authorId)
                bookAuthorId = item.authorId
            else if (item.author && item.author.id)
                bookAuthorId = item.author.id
            else if (metadata.authorId)
                bookAuthorId = metadata.authorId
            narratorName = metadata.narratorName || ""
            seriesName = metadata.seriesName || ""
            descriptionText = metadata.description || ""
            publishYear = metadata.publishedYear ? String(metadata.publishedYear) : ""
            publisher = metadata.publisher || ""
            language = metadata.language || ""
            isbn = metadata.isbn || ""
            genres = metadata.genres || []

            var userProgress = item.userMediaProgress || {}
            var progress = userProgress.currentTime !== undefined || userProgress.currentPage !== undefined || userProgress.ebookProgress !== undefined || userProgress.progress !== undefined ? userProgress : (media.progress || {})

            isEbook = U.isEbook(item)
            chaptersModel.clear()
            if (!isEbook) {
                var chapters = media.chapters || []
                for (var ci = 0; ci < chapters.length; ++ci) {
                    var ch = chapters[ci]
                    var chStart = ch.start || 0
                    var chEnd = ch.end || 0
                    chaptersModel.append({
                        title: ch.title || qsTr("Chapter %1").arg(ci + 1),
                        start: chStart,
                        end: chEnd,
                        duration: Math.max(0, chEnd - chStart)
                    })
                }
            }
            if (isEbook) {
                bookFormat = media.ebookFormat || ""
                if (bookFormat === "") {
                    var firstFile = (media.ebookFiles && media.ebookFiles.length > 0)
                        ? media.ebookFiles[0] : (media.ebookFile || {})
                    var fname = (firstFile.metadata && firstFile.metadata.filename) || ""
                    if (fname.indexOf('.') >= 0)
                        bookFormat = fname.substring(fname.lastIndexOf('.') + 1).toLowerCase()
                }
                if (progress.currentPage !== undefined) {
                    currentPage = progress.currentPage
                    totalPages = progress.totalPages || 100
                } else if (progress.ebookProgress > 0) {
                    currentPage = Math.round(progress.ebookProgress * 100)
                    totalPages = 100
                } else {
                    var progressFraction = progress.progress || progress.currentTime || 0
                    currentPage = Math.round(progressFraction * 100)
                    totalPages = 100
                }
                isFinished = progress.isFinished || false

                var ebookFiles = media.ebookFiles || []
                if (ebookFiles.length === 0 && media.ebookFile)
                    ebookFiles = [media.ebookFile]
                tracksModel.clear()
                for (var i = 0; i < ebookFiles.length; ++i) {
                    var ef = ebookFiles[i]
                    var efMeta = ef.metadata || {}
                    tracksModel.append({
                        title: efMeta.filename || "Ebook " + (i + 1),
                        duration: 0
                    })
                }
                trackCount = ebookFiles.length
                cacheProgress = Api.itemCacheProgress(bookId)
                isCaching = cacheProgress > 0.0
                    && cacheProgress < 1.0
            } else {
                savedProgress = progress.currentTime || 0
                bookDuration = media.duration || progress.duration || 0
                isFinished = progress.isFinished || false

                var tracks = media.audioFiles || []
                var durs = []
                tracksModel.clear()
                for (var i = 0; i < tracks.length; ++i) {
                    var track = tracks[i]
                    var tMeta = track.metadata || {}
                    var dur = track.duration || 0
                    durs.push(dur * 1000)
                    tracksModel.append({
                        title: tMeta.filename || "Track " + (i + 1),
                        duration: dur
                    })
                }
                trackDurationsMs = durs
                trackCount = tracks.length
                cacheProgress = Api.itemCacheProgress(bookId)
                isCaching = cacheProgress > 0.0 && cacheProgress < 1.0
            }
        }
    }

    Connections {
        target: Api
        function onMediaCacheItemProgress(itemId, progress) {
            if (itemId === bookId) {
                cacheProgress = progress
                isCaching = progress < 1.0
            }
        }
        function onMediaCacheTrackCached(itemId, trackIndex) {
            if (itemId === bookId)
                cacheProgress = Api.itemCacheProgress(bookId)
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
    }

    Connections {
        target: Api
        function onUserProgressData(progressData) {
            applyServerProgress()
        }
    }

    Connections {
        target: Api
        function onMediaCacheDownloadError(itemId, trackIndex, error) {
            if (itemId === bookId) {
                isCaching = false
                cacheProgress = Api.itemCacheProgress(bookId)
                console.warn("Cache error for track", trackIndex, ":", error)
            }
        }
        function onMediaCacheCoverCached(itemId) {
            if (itemId === bookId)
                coverImage.source = Api.coverUrl(bookId)
        }
        function onItemFileExported(itemId, fileIndex, destPath, ok, error) {
            if (itemId !== bookId)
                return
            var copy = {}
            var old = page.exportStates
            for (var k in old) {
                if (Number(k) !== fileIndex) copy[k] = old[k]
            }
            page.exportStates = copy
            var parts = String(destPath).replace(/^file:\/\//, "").split("/")
            var name = parts.length > 1 ? parts[parts.length - 1] : String(destPath)
            if (ok) {
                applicationWindow().showPassiveNotification(
                    qsTr("File saved: %1").arg(name), 4000)
            } else {
                applicationWindow().showPassiveNotification(
                    qsTr("Failed to save %1: %2").arg(name).arg(error), 5000)
            }
        }
        function onItemFileExportProgress(itemId, fileIndex, bytesReceived, totalBytes) {
            if (itemId !== bookId)
                return
            var old = page.exportStates
            if (!(fileIndex in old)) return
            var copy = {}
            for (var k in old) copy[k] = old[k]
            copy[fileIndex] = { bytesReceived: bytesReceived, totalBytes: totalBytes }
            page.exportStates = copy
        }
    }

    function applyServerProgress() {
        var up = Api.userProgress()
        for (var i = 0; i < up.length; ++i) {
            if (up[i].libraryItemId === bookId) {
                if (isEbook) {
                    var serverPage = up[i].currentPage || 0
                    if (serverPage === 0 && up[i].currentTime) {
                        serverPage = Math.round(up[i].currentTime * 100)
                    }
                    if (serverPage === 0 && up[i].ebookProgress) {
                        serverPage = Math.round(up[i].ebookProgress * 100)
                    }
                    if (serverPage === 0 && up[i].progress) {
                        serverPage = Math.round(up[i].progress * 100)
                    }
                    currentPage = serverPage
                    totalPages = up[i].totalPages || 100
                    isFinished = up[i].isFinished || false
                } else {
                    var serverTime = up[i].currentTime || 0
                    savedProgress = serverTime
                    bookDuration = up[i].duration || bookDuration
                    isFinished = up[i].isFinished || false
                }
                break
            }
        }
    }

    Component.onCompleted: {
        Api.emitCachedItem(bookId)
        Api.fetchItem(bookId)
        Api.touchCachedItem(bookId)
        applyServerProgress()
        loadBookmarks()
    }

    function loadBookmarks() {
        bookmarkList = bookId !== "" ? (AppSettings.bookmarks(bookId) || []) : []
    }

    function formatMarkTime(sec) {
        var total = Math.max(0, Math.floor(sec || 0))
        var h = Math.floor(total / 3600)
        var m = Math.floor((total % 3600) / 60)
        var ss = total % 60
        function two(n) { return n < 10 ? "0" + n : "" + n }
        return h > 0 ? h + ":" + two(m) + ":" + two(ss) : two(m) + ":" + ss
    }

    function currentMarkTime() {
        var eng = Api.playerEngine
        if (eng && eng.currentBookId === bookId && eng.bookDuration > 0)
            return eng.bookPosition / 1000
        return savedProgress
    }

    function collectionHasBook(c) {
        if (!c) return false
        var books = c.books || c.items || c.libraryItemIds || []
        for (var i = 0; i < books.length; ++i) {
            var b = books[i]
            var id = ""
            if (typeof b === "string") id = b
            else if (b) id = b.id || b.libraryItemId
                || (b.book && b.book.id) || (b.libraryItem && b.libraryItem.id) || ""
            if (id === bookId) return true
        }
        return false
    }

    function playlistIndexOf(pl) {
        if (!pl) return -1
        var items = pl.items || []
        for (var i = 0; i < items.length; ++i) {
            var it = items[i] || {}
            var id = it.libraryItemId
                || (it.libraryItem && (it.libraryItem.id || it.libraryItem.libraryItemId))
                || it.id || ""
            if (id === bookId) return i
        }
        return -1
    }

    function openAuthor() {
        if (bookAuthor === "" && bookAuthorId === "") return
        pageStack.push(Qt.resolvedUrl("AuthorPage.qml"), {
            authorId: bookAuthorId,
            authorName: bookAuthor
        })
    }

    function syncChaptersToPlayer(eng) {
        if (!eng || typeof eng.setChapters !== "function") return
        var entries = []
        for (var i = 0; i < chaptersModel.count; ++i) {
            var entry = chaptersModel.get(i)
            entries.push({ start: entry.start || 0, title: entry.title || "" })
        }
        entries.sort(function(a, b) { return a.start - b.start })
        var starts = []
        var titles = []
        for (var j = 0; j < entries.length; ++j) {
            starts.push(entries[j].start)
            titles.push(entries[j].title || qsTr("Chapter %1").arg(j + 1))
        }
        eng.setChapters(starts, titles)
    }

    function trackTitles() {
        var titles = []
        for (var i = 0; i < tracksModel.count; ++i) {
            var entry = tracksModel.get(i)
            titles.push(entry && entry.title ? entry.title
                : qsTr("Track %1").arg(i + 1))
        }
        return titles
    }

    function setBookFinished(done) {
        if (bookId === "") return
        isFinished = done
        if (isEbook) {
            var total = totalPages > 0 ? totalPages : 100
            Api.updateProgress(bookId, 0, 0, done ? 1 : 0, done ? total : 0, total)
        } else {
            Api.updateProgress(bookId, done ? liveDuration : 0, liveDuration, done ? 1 : 0)
        }
    }

    function playChapter(startSec) {
        var eng = Api.playerEngine
        if (!eng) return
        if (eng.currentBookId === bookId && eng.bookDuration > 0) {
            eng.seekBookPosition(startSec * 1000)
            if (!eng.playing)
                eng.play()
        } else {
            startPlayback(startSec)
        }
    }

    function startPlayback(startAt) {
        var eng = Api.playerEngine
        if (!eng) return
        var startTrack = 0
        var seekPos = 0

        var target = 0
        if (startAt !== undefined && startAt !== null) {
            target = startAt
        } else if (savedProgress > 0 && !isFinished) {
            target = savedProgress
            if (typeof eng.resumeStartSeconds === "function")
                target = eng.resumeStartSeconds(savedProgress)
            target = Math.max(0, target)
        }
        if (target > 0) {
            var cum = 0
            for (var i = 0; i < trackDurationsMs.length; ++i) {
                var td = trackDurationsMs[i] / 1000
                if (cum + td > target) {
                    startTrack = i
                    seekPos = (target - cum) * 1000
                    break
                }
                cum += td
            }
        }

        var startCum = 0
        for (var j = 0; j < startTrack; ++j)
            startCum += (trackDurationsMs[j] || 0)

        eng.currentBookId = bookId
        eng.currentAuthor = bookAuthor
        eng.currentArtUrl = Api.coverUrl(bookId)
        eng.setBookInfo(bookName, startTrack, trackDurationsMs, trackTitles())
        eng.bookPosition = startCum + seekPos
        syncChaptersToPlayer(eng)
        var trackName = "Track " + (startTrack + 1)
        if (tracksModel.count > startTrack) {
            var entry = tracksModel.get(startTrack)
            if (entry && entry.title) trackName = entry.title
        }
        eng.currentTrackName = trackName
        eng.source = Api.playbackUrl(bookId, startTrack)
        eng.play()

        if (seekPos > 0) {
            resumeSeekTimer.seekPos = seekPos
            resumeSeekTimer.start()
        }
    }

    Timer {
        id: resumeSeekTimer
        interval: 500
        repeat: false
        property double seekPos: 0
        onTriggered: {
            var eng = Api.playerEngine
            if (eng && eng.seekable) {
                eng.seek(seekPos)
            } else {
                resumeSeekTimer.start()
            }
        }
    }

    function pushFilteredBy(field, rawValue) {
        var value = field === "series" ? U.stripSeriesNumber(rawValue) : rawValue
        var allItems = Api.currentLibraryItems()
        var matched = []
        for (var i = 0; i < allItems.length; ++i) {
            var item = allItems[i]
            var media = item.media || {}
            var metadata = media.metadata || {}
            var match = false
            if (field === "author") {
                match = U.extractAuthorName(item) === value
            } else if (field === "series") {
                var sn = U.stripSeriesNumber(metadata.seriesName || "")
                match = sn === value
            } else if (field === "narrator") {
                var nn = metadata.narratorName || ""
                match = nn === value
            }
            if (match)
                matched.push(item)
        }
        var numbers = []
        if (field === "series") {
            matched.sort(U.seriesNumberCompare)
            for (var i = 0; i < matched.length; ++i)
                numbers.push(U.extractSeriesNumber(matched[i]))
        }
        pageStack.push(Qt.resolvedUrl("FilteredBooksPage.qml"), {
            filterName: value,
            filterLibraryId: libraryId,
            books: matched,
            seriesNumbers: numbers
        })
    }
}
