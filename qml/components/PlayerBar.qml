import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../js/BookUtils.js" as U

Rectangle {
    id: root

    property QtObject player: null
    property bool playerLocked: false
    // Compact mode hides the extra chapter/settings controls and info row
    // so the mini player keeps its small size.
    property bool compact: false
    // The progress slider shows the whole-book position. While the user
    // drags or clicks it, keep the value local and seek once on release.
    property bool bookSliderDragging: false
    property double bookSliderDragValue: 0.0

    // Progress bar mode: overall book (default) or the current chapter.
    // In chapter mode the slider spans only the current chapter, and a
    // seek adds the chapter start to the slider value.
    readonly property bool chapterProgress: AppSettings.progressBarMode === 1
        && player && player.chapterStarts.length > 0 && player.bookDuration > 0
    readonly property double progressMax: {
        if (!player)
            return 1
        if (chapterProgress)
            return Math.max(1, player.currentChapterEndMs() - player.currentChapterStartMs())
        return player.bookDuration > 0 ? player.bookDuration : 1
    }
    readonly property double progressValue: {
        if (!player)
            return 0
        if (chapterProgress)
            return Math.max(0, player.bookPosition - player.currentChapterStartMs())
        return player.bookPosition
    }

    color: Theme.playerBar
    radius: 12
    border.width: 1
    border.color: Theme.border
    clip: true

    implicitHeight: barLayout.implicitHeight + Kirigami.Units.smallSpacing * 2
    implicitWidth: barLayout.implicitWidth

    ColumnLayout {
        id: barLayout
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.smallSpacing
        anchors.rightMargin: Kirigami.Units.smallSpacing
        anchors.topMargin: Kirigami.Units.smallSpacing
        anchors.bottomMargin: Kirigami.Units.smallSpacing
        spacing: 4

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.mediumSpacing

            Rectangle {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                Layout.leftMargin: Kirigami.Units.smallSpacing
                radius: 6
                color: Theme.coverBg
                clip: true

                Image {
                    id: art
                    anchors.fill: parent
                    source: player ? (player.currentArtUrl || "") : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: status === Image.Ready
                }

                Kirigami.Icon {
                    anchors.centerIn: parent
                    visible: art.status !== Image.Ready
                    source: "audio-x-generic"
                    color: Theme.iconDim
                    implicitWidth: 20
                    implicitHeight: 20
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                Controls.Label {
                    text: player.currentTitle || ""
                    color: Theme.text
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                    visible: text !== ""
                }

                Controls.Label {
                    text: player.currentAuthor || player.currentTrackName || ""
                    color: Theme.textMuted
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                    visible: text !== ""
                }
            }

            Controls.ToolButton {
                id: backButton
                display: Controls.AbstractButton.IconOnly
                enabled: !root.playerLocked
                implicitWidth: 34
                implicitHeight: 34
                hoverEnabled: true
                background: Rectangle {
                    radius: 8
                    color: backButton.hovered && backButton.enabled ? Theme.hover : "transparent"
                }
                contentItem: Item {
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        source: "media-seek-backward"
                        color: backButton.enabled ? Theme.text : Theme.textFaint
                        implicitWidth: 20
                        implicitHeight: 20
                    }
                }
                onClicked: {
                    player.resetActivityTimer()
                    player.seekBySeconds(-AppSettings.seekBackSeconds)
                }
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: qsTr("Back %1 seconds").arg(AppSettings.seekBackSeconds)
            }

            Rectangle {
                implicitWidth: 44
                implicitHeight: 44
                radius: 22
                color: playMouse.containsMouse ? Theme.accentHover : Theme.accent

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: player.playing ? "media-playback-pause" : "media-playback-start"
                    color: Theme.accentText
                    implicitWidth: 22
                    implicitHeight: 22
                }

                MouseArea {
                    id: playMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        player.resetActivityTimer()
                        player.playing ? player.pause() : player.play()
                    }
                }
            }

            Controls.ToolButton {
                id: stopButton
                display: Controls.AbstractButton.IconOnly
                implicitWidth: 34
                implicitHeight: 34
                hoverEnabled: true
                background: Rectangle {
                    radius: 8
                    color: stopButton.hovered ? Theme.hover : "transparent"
                }
                contentItem: Item {
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        source: "media-playback-stop"
                        color: Theme.text
                        implicitWidth: 18
                        implicitHeight: 18
                    }
                }
                onClicked: {
                    player.resetActivityTimer()
                    player.stopPlayback()
                }
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: qsTr("Stop")
            }

            Controls.ToolButton {
                id: forwardButton
                display: Controls.AbstractButton.IconOnly
                enabled: !root.playerLocked
                implicitWidth: 34
                implicitHeight: 34
                hoverEnabled: true
                background: Rectangle {
                    radius: 8
                    color: forwardButton.hovered && forwardButton.enabled ? Theme.hover : "transparent"
                }
                contentItem: Item {
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        source: "media-seek-forward"
                        color: forwardButton.enabled ? Theme.text : Theme.textFaint
                        implicitWidth: 20
                        implicitHeight: 20
                    }
                }
                onClicked: {
                    player.resetActivityTimer()
                    player.seekBySeconds(AppSettings.seekForwardSeconds)
                }
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: qsTr("Forward %1 seconds").arg(AppSettings.seekForwardSeconds)
            }

            // Chapter list: opens a menu of chapters in the book. The check
            // shows the current chapter and a click seeks to its start.
            Controls.ToolButton {
                id: chapterButton
                visible: !root.compact && player.chapterStarts.length > 0
                display: Controls.AbstractButton.IconOnly
                enabled: !root.playerLocked
                implicitWidth: 34
                implicitHeight: 34
                hoverEnabled: true
                background: Rectangle {
                    radius: 8
                    color: chapterButton.hovered && chapterButton.enabled ? Theme.hover : "transparent"
                }
                contentItem: Item {
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        source: "view-list-text"
                        color: chapterButton.enabled ? Theme.text : Theme.textFaint
                        implicitWidth: 20
                        implicitHeight: 20
                    }
                }
                onClicked: chaptersMenu.popup(chapterButton, 0, -chaptersMenu.height)
                Controls.ToolTip.visible: hovered && !chaptersMenu.visible
                Controls.ToolTip.text: qsTr("Chapters")
            }

            // Quick speed control: shows the current playback speed and
            // opens a menu of 0.5x..3x presets. AudioEngine saves the chosen
            // speed for the current book.
            Controls.ToolButton {
                id: speedButton
                implicitWidth: 44
                implicitHeight: 30
                hoverEnabled: true
                background: Rectangle {
                    radius: 8
                    color: speedButton.hovered ? Theme.hover : "transparent"
                }
                contentItem: Controls.Label {
                    text: formatRate(player.playbackRate)
                    color: Math.abs(player.playbackRate - 1.0) > 0.01 ? Theme.accent : Theme.text
                    font.weight: Font.DemiBold
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                onClicked: speedMenu.popup(speedButton, 0, -speedMenu.height)
                Controls.ToolTip.visible: hovered && !speedMenu.visible
                Controls.ToolTip.text: qsTr("Playback speed")
                Controls.Menu {
                    id: speedMenu
                    y: speedButton.height
                    Controls.MenuItem {
                        text: qsTr("0.5×")
                        onTriggered: player.setPlaybackRate(0.5)
                    }
                    Controls.MenuItem {
                        text: qsTr("0.75×")
                        onTriggered: player.setPlaybackRate(0.75)
                    }
                    Controls.MenuItem {
                        text: qsTr("1×")
                        onTriggered: player.setPlaybackRate(1.0)
                    }
                    Controls.MenuItem {
                        text: qsTr("1.25×")
                        onTriggered: player.setPlaybackRate(1.25)
                    }
                    Controls.MenuItem {
                        text: qsTr("1.5×")
                        onTriggered: player.setPlaybackRate(1.5)
                    }
                    Controls.MenuItem {
                        text: qsTr("1.75×")
                        onTriggered: player.setPlaybackRate(1.75)
                    }
                    Controls.MenuItem {
                        text: qsTr("2×")
                        onTriggered: player.setPlaybackRate(2.0)
                    }
                    Controls.MenuItem {
                        text: qsTr("2.5×")
                        onTriggered: player.setPlaybackRate(2.5)
                    }
                    Controls.MenuItem {
                        text: qsTr("3×")
                        onTriggered: player.setPlaybackRate(3.0)
                    }
                }
            }

            // Player settings: speed, volume boost, and sleep timer in one
            // small panel. Hidden in compact (mini) mode.
            Controls.ToolButton {
                id: settingsButton
                visible: !root.compact
                display: Controls.AbstractButton.IconOnly
                implicitWidth: 34
                implicitHeight: 34
                hoverEnabled: true
                background: Rectangle {
                    radius: 8
                    color: settingsButton.hovered || playerSettingsPopup.visible ? Theme.hover : "transparent"
                }
                contentItem: Item {
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        source: "configure"
                        color: Theme.text
                        implicitWidth: 20
                        implicitHeight: 20
                    }
                }
                onClicked: {
                    if (playerSettingsPopup.visible)
                        playerSettingsPopup.close()
                    else
                        playerSettingsPopup.open()
                }
                Controls.ToolTip.visible: hovered && !playerSettingsPopup.visible
                Controls.ToolTip.text: qsTr("Player settings")
            }

            Controls.Label {
                text: progressTimeText()
                color: Theme.textMuted
                font.pointSize: Kirigami.Theme.defaultFont.pointSize - 1
                Layout.rightMargin: Kirigami.Units.smallSpacing
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            ProgressSlider {
                id: bookProgressSlider
                from: 0
                to: root.progressMax
                value: root.bookSliderDragging ? root.bookSliderDragValue : root.progressValue
                chapterStarts: root.chapterProgress ? [] : (player.chapterStarts || [])
                durationMs: !root.chapterProgress && player.bookDuration > 0 ? player.bookDuration : 0
                enabled: player.bookDuration > 0 && !root.playerLocked
                onPressedChanged: {
                    if (pressed) {
                        root.bookSliderDragging = true
                        root.bookSliderDragValue = value
                    } else if (root.bookSliderDragging) {
                        var target = root.bookSliderDragValue
                        if (root.chapterProgress)
                            target += player.currentChapterStartMs()
                        player.seekBookPosition(target)
                        root.bookSliderDragging = false
                    }
                }
                onMoved: {
                    if (root.bookSliderDragging)
                        root.bookSliderDragValue = value
                }
            }
        }

        // Current chapter name and time left in the book at the current
        // speed. Hidden in compact (mini) mode.
        RowLayout {
            visible: !root.compact && (chapterLabel.text !== "" || timeLeftLabel.text !== "")
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.smallSpacing
            Layout.rightMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing

            Controls.Label {
                id: chapterLabel
                text: player ? player.currentChapterTitle() : ""
                color: Theme.textMuted
                font.pointSize: Kirigami.Theme.defaultFont.pointSize - 2
                elide: Text.ElideRight
                Layout.fillWidth: true
                visible: text !== ""
            }

            Controls.Label {
                id: timeLeftLabel
                text: timeLeftText()
                color: Theme.textMuted
                font.pointSize: Kirigami.Theme.defaultFont.pointSize - 2
                visible: text !== ""
            }
        }

        Controls.Label {
            text: {
                if (AppSettings.sleepMode === 1)
                    return qsTr("Sleep: end of chapter")
                if (AppSettings.sleepMode === 2)
                    return qsTr("Sleep: end of track")
                if (AppSettings.sleepMode === 3)
                    return qsTr("Sleep: end of book")
                return qsTr("Sleep: %1").arg(formatTime(player.sleepTimerRemaining))
            }
            color: Theme.warning
            font.pointSize: Kirigami.Theme.defaultFont.pointSize - 2
            Layout.alignment: Qt.AlignHCenter
            visible: player.sleepTimerEnabled && player.playing
                && (AppSettings.sleepMode > 0
                    || (player.sleepTimerMinutes > 0 && player.sleepTimerRemaining > 0))
        }
    }

    // Chapter list menu for the chapter button.
    Controls.Menu {
        id: chaptersMenu
        width: Math.min(root.width - 16, 360)
        Instantiator {
            model: root.player ? root.player.chapterStarts : []
            delegate: Controls.MenuItem {
                text: {
                    if (!root.player)
                        return ""
                    return root.player.chapterTitleAt(index)
                        + "  ·  " + formatTime(modelData * 1000)
                }
                font.bold: root.player && root.player.currentChapterIndex() === index
                onTriggered: root.player.seekBookPosition(modelData * 1000)
            }
            onObjectAdded: function(index, object) {
                chaptersMenu.insertItem(index, object)
            }
            onObjectRemoved: function(index, object) {
                chaptersMenu.removeItem(object)
            }
        }
    }

    // Player settings panel: playback speed, volume boost, and sleep timer.
    Controls.Popup {
        id: playerSettingsPopup
        padding: Kirigami.Units.largeSpacing
        modal: false
        closePolicy: Controls.Popup.CloseOnEscape | Controls.Popup.CloseOnPressOutside
        x: Math.max(4, Math.min(root.width - width - 4,
            settingsButton.x + settingsButton.width - width))
        y: -height - 6

        background: Rectangle {
            color: Theme.surface
            border.width: 1
            border.color: Theme.border
            radius: 10
        }

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            implicitWidth: Kirigami.Units.gridUnit * 16

            Controls.Label {
                text: qsTr("Player settings")
                color: Theme.text
                font.weight: Font.DemiBold
            }

            Controls.Label {
                text: qsTr("Speed: %1").arg(formatRate(root.player ? root.player.playbackRate : 1.0))
                color: Theme.text
                Layout.topMargin: 4
            }

            Controls.Slider {
                Layout.fillWidth: true
                from: 0.5
                to: 3.0
                stepSize: 0.05
                snapMode: Controls.Slider.SnapAlways
                value: root.player ? root.player.playbackRate : 1.0
                onMoved: {
                    if (root.player)
                        root.player.setPlaybackRate(Math.round(value * 20) / 20)
                }
            }

            Controls.Label {
                text: qsTr("Volume boost: %1%").arg(AppSettings.volumeBoostPercent)
                color: Theme.text
                Layout.topMargin: 4
            }

            Controls.Slider {
                Layout.fillWidth: true
                from: 0
                to: 100
                stepSize: 10
                snapMode: Controls.Slider.SnapAlways
                value: AppSettings.volumeBoostPercent
                onMoved: AppSettings.volumeBoostPercent = Math.round(value)
            }

            Controls.Label {
                text: qsTr("Progress bar")
                color: Theme.text
                Layout.topMargin: 4
            }

            Controls.ComboBox {
                Layout.fillWidth: true
                model: [qsTr("Overall book"), qsTr("Current chapter")]
                currentIndex: AppSettings.progressBarMode
                onActivated: AppSettings.progressBarMode = currentIndex
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: 4
                Layout.bottomMargin: 4
                height: 1
                color: Theme.border
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Sleep timer")
                    color: Theme.text
                    Layout.fillWidth: true
                }

                Controls.Switch {
                    checked: AppSettings.sleepTimerEnabled
                    onToggled: {
                        AppSettings.sleepTimerEnabled = checked
                        AppSettings.saveSleepTimerEnabled()
                        if (checked && root.player)
                            root.player.resetActivityTimer()
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Stop at:")
                    color: Theme.text
                }

                Controls.ComboBox {
                    id: sleepSheetCombo
                    Layout.fillWidth: true
                    enabled: AppSettings.sleepTimerEnabled
                    model: [
                        qsTr("Custom"),
                        qsTr("15 minutes"),
                        qsTr("30 minutes"),
                        qsTr("45 minutes"),
                        qsTr("60 minutes"),
                        qsTr("End of chapter"),
                        qsTr("End of track"),
                        qsTr("End of book")
                    ]
                    currentIndex: {
                        if (AppSettings.sleepMode >= 1)
                            return 4 + AppSettings.sleepMode
                        var v = AppSettings.sleepTimerMinutes
                        if (v === 15) return 1
                        if (v === 30) return 2
                        if (v === 45) return 3
                        if (v === 60) return 4
                        return 0
                    }
                    onActivated: {
                        if (currentIndex >= 5) {
                            AppSettings.sleepMode = currentIndex - 4
                            return
                        }
                        AppSettings.sleepMode = 0
                        var mins = [0, 15, 30, 45, 60][currentIndex]
                        if (mins > 0) {
                            sleepSheetSpin.value = mins
                            AppSettings.sleepTimerMinutes = mins
                            AppSettings.saveSleepTimerMinutes()
                        }
                    }
                }
            }

            RowLayout {
                visible: AppSettings.sleepMode === 0
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Minutes:")
                    color: Theme.text
                    Layout.fillWidth: true
                }

                Controls.SpinBox {
                    id: sleepSheetSpin
                    enabled: AppSettings.sleepTimerEnabled
                    from: 1
                    to: 120
                    stepSize: 5
                    editable: true
                    value: AppSettings.sleepTimerMinutes
                    onValueModified: {
                        AppSettings.sleepTimerMinutes = value
                        AppSettings.saveSleepTimerMinutes()
                    }
                }
            }
        }
    }

    function formatTime(ms) {
        return U.formatDurationMs(ms)
    }

    function formatRate(rate) {
        var r = rate || 1.0
        if (Math.abs(r - Math.round(r)) < 0.01)
            return Math.round(r) + "×"
        return String(Math.round(r * 100) / 100).replace(/^0\./, ".") + "×"
    }

    // Position and length text for the current progress bar mode.
    function progressTimeText() {
        if (!player)
            return ""
        if (root.chapterProgress) {
            var len = Math.max(0, player.currentChapterEndMs() - player.currentChapterStartMs())
            return formatTime(root.progressValue) + " / " + formatTime(len)
        }
        return formatTime(player.bookPosition) + " / "
            + formatTime(player.bookDuration > 0 ? player.bookDuration : player.duration)
    }

    // Time left in the book at the current speed, for example
    // "7 h 12 m left at 1.5×".
    function timeLeftText() {
        if (!player || player.bookDuration <= 0)
            return ""
        var remainingMs = Math.max(0, player.bookDuration - player.bookPosition)
        var rate = player.playbackRate > 0 ? player.playbackRate : 1.0
        var mins = Math.round(remainingMs / 1000 / rate / 60)
        var text
        if (mins < 1)
            text = qsTr("under 1 min left")
        else if (mins >= 60)
            text = qsTr("%1 h %2 m left").arg(Math.floor(mins / 60)).arg(mins % 60)
        else
            text = qsTr("%1 min left").arg(mins)
        if (Math.abs(rate - 1.0) > 0.01)
            text = qsTr("%1 at %2").arg(text).arg(formatRate(rate))
        return text
    }
}
