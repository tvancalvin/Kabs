import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import QtQuick.Window 2.15
import org.kde.kirigami as Kirigami
import "components"
import "services"

Kirigami.ApplicationWindow {
    id: root
    title: qsTr("Kabs")
    width: 1120; height: 760; minimumWidth: 760; minimumHeight: 560
    visible: true
    flags: Qt.Window | Qt.FramelessWindowHint

    // Streaming-service look: dark surfaces, light text, green accent.
    Kirigami.Theme.backgroundColor: Theme.bg
    Kirigami.Theme.alternateBackgroundColor: Theme.surfaceAlt
    Kirigami.Theme.textColor: Theme.text
    Kirigami.Theme.disabledTextColor: Theme.iconDim
    Kirigami.Theme.highlightColor: Theme.accent
    Kirigami.Theme.highlightedTextColor: Theme.accentText
    Kirigami.Theme.positiveTextColor: Theme.accent
    Kirigami.Theme.neutralTextColor: Theme.warning
    Kirigami.Theme.negativeTextColor: Theme.danger
    Kirigami.Theme.focusColor: Theme.accent

    // Make default Qt Quick Controls (header buttons, fields) use the
    // same light-on-dark colors as the rest of the app.
    palette.window: Theme.bg
    palette.windowText: Theme.text
    palette.base: Theme.surface
    palette.alternateBase: Theme.surfaceAlt
    palette.text: Theme.text
    palette.button: Theme.buttonBg
    palette.buttonText: Theme.text
    palette.brightText: "#ffffff"
    palette.highlight: Theme.accent
    palette.highlightedText: Theme.accentText
    palette.toolTipBase: Theme.buttonBg
    palette.toolTipText: Theme.text
    palette.placeholderText: Theme.iconDim

    readonly property QtObject player: playerItem

    // Rollup / mini player mode: show only the player in a small window.
    // The saved geometry lets "Full mode" return the window to the same
    // place and size it had before rolling up. Minimized/maximized state is
    // handled separately with _savedMaximized.
    property bool miniMode: false
    property real _savedWidth: 1120
    property real _savedHeight: 760
    property real _savedX: 0
    property real _savedY: 0
    property bool _savedMaximized: false

    // Save the current full-window geometry, then shrink the frameless
    // window to a small player panel. The panel is placed near the old
    // bottom-right corner so it appears where the player bar was.
    function enterMiniMode() {
        if (miniMode)
            return
        _savedWidth = width
        _savedHeight = height
        _savedX = x
        _savedY = y
        _savedMaximized = visibility === Window.Maximized
        if (_savedMaximized)
            showNormal()
        if (globalDrawer)
            globalDrawer.close()
        miniMode = true
        minimumWidth = 380
        minimumHeight = 130
        width = 480
        height = 164
        x = Math.max(0, Math.round(_savedX + _savedWidth - width))
        y = Math.max(0, Math.round(_savedY + _savedHeight - height))
    }

    // Restore the saved geometry. If the window was maximized before
    // rolling up, maximize it again after restoring the normal bounds.
    function exitMiniMode() {
        if (!miniMode)
            return
        miniMode = false
        minimumWidth = 760
        minimumHeight = 560
        width = Math.max(760, _savedWidth)
        height = Math.max(560, _savedHeight)
        x = _savedX
        y = _savedY
        if (_savedMaximized)
            showMaximized()
        root.requestActivate()
    }

    // Used by the header roll-up button and by the mini window buttons.
    function toggleMiniMode() {
        if (miniMode)
            exitMiniMode()
        else
            enterMiniMode()
    }

    // Called by main.cpp on aboutToQuit and by the window onClosing handler.
    function savePlayerSession() {
        if (playerItem)
            playerItem.saveLastBook()
    }

    Connections {
        target: singleInstance
        function onRaiseRequested() {
            root.raise()
            root.requestActivate()
        }
        function onUrlReceived(url) {
            root.raise()
            root.requestActivate()
        }
    }

    function formatBytes(bytes) {
        if (bytes <= 0) return "0 B"
        var units = ["B", "KB", "MB", "GB"]
        var i = Math.floor(Math.log(bytes) / Math.log(1024))
        if (i >= units.length) i = units.length - 1
        return (bytes / Math.pow(1024, i)).toFixed(i > 0 ? 1 : 0) + " " + units[i]
    }

    // True while a text field, spin box, or combo box owns the focus.
    // Shortcuts do nothing then, so typing a space or N/P in a search
    // field does not control playback.
    function keyboardBlocked() {
        var f = root.activeFocusItem
        if (!f) return false
        var s = String(f)
        return s.indexOf("TextField") >= 0 || s.indexOf("TextInput") >= 0
            || s.indexOf("TextArea") >= 0 || s.indexOf("SpinBox") >= 0
            || s.indexOf("ComboBox") >= 0
    }

    // Global keyboard shortcuts: Space = play/pause, arrows = seek by the
    // configured back/forward steps, N/P = next/previous track, B = add a
    // bookmark. They use the same functions as the player bar and tray menu.
    Shortcut {
        sequence: "Space"
        onActivated: {
            if (!root.keyboardBlocked() && playerItem)
                playerItem.togglePlayPause()
        }
    }
    Shortcut {
        sequence: "Left"
        onActivated: {
            if (!root.keyboardBlocked() && playerItem)
                playerItem.seekBySeconds(-AppSettings.seekBackSeconds)
        }
    }
    Shortcut {
        sequence: "Right"
        onActivated: {
            if (!root.keyboardBlocked() && playerItem)
                playerItem.seekBySeconds(AppSettings.seekForwardSeconds)
        }
    }
    // B = add a bookmark at the current book position.
    Shortcut {
        sequence: "B"
        onActivated: {
            if (root.keyboardBlocked() || !playerItem || !playerItem.currentBookId)
                return
            var t = playerItem.bookPosition / 1000
            var total = Math.max(0, Math.floor(t))
            var mm = Math.floor(total / 60)
            var ss = total % 60
            var stamp = (mm < 10 ? "0" + mm : "" + mm) + ":"
                + (ss < 10 ? "0" + ss : "" + ss)
            var title = qsTr("Bookmark at %1").arg(stamp)
            AppSettings.addBookmark(playerItem.currentBookId, t, title)
            if (Qt.platform.os !== "android")
                Tray.notify(qsTr("Bookmark added"), title)
        }
    }
    Shortcut {
        sequence: "N"
        onActivated: {
            if (!root.keyboardBlocked() && playerItem)
                playerItem.nextTrack()
        }
    }
    Shortcut {
        sequence: "P"
        onActivated: {
            if (!root.keyboardBlocked() && playerItem)
                playerItem.previousTrack()
        }
    }

    // Optional close-to-tray behavior. When enabled and audio is playing,
    // closing the window hides it instead of quitting; the tray "Show Kabs"
    // action brings it back.
    onClosing: function(close) {
        root.savePlayerSession()
        if (AppSettings.closeToTray && playerItem && playerItem.playing
            && Qt.platform.os !== "android") {
            close.accepted = false
            root.hide()
        }
    }

    pageStack.initialPage: Qt.resolvedUrl("pages/LoginPage.qml")
    // Streaming look: pushed pages replace the previous page (full width)
    // instead of shrinking it into a side column on wide windows.
    pageStack.defaultColumnWidth: 100000
    // Pages draw their own dark header bar (KabsHeader) with visible buttons.
    pageStack.globalToolBar.style: Kirigami.ApplicationHeaderStyle.None
    pageStack.visible: !root.miniMode
    pageStack.enabled: !root.miniMode

    globalDrawer: Kirigami.GlobalDrawer {
        id: drawer
    title: qsTr("Kabs")
        enabled: !root.miniMode
        width: Kirigami.Units.gridUnit * 18

        ColumnLayout {
            width: parent ? parent.width : undefined
            spacing: Kirigami.Units.smallSpacing

            Item { height: Kirigami.Units.smallSpacing; width: parent.width }

            Kirigami.Heading {
                text: qsTr("Kabs")
                level: 2
                leftPadding: Kirigami.Units.largeSpacing
                rightPadding: Kirigami.Units.largeSpacing
                elide: Text.ElideRight
                opacity: 0.9
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Dark mode")
                    color: Theme.text
                    Layout.fillWidth: true
                }

                Controls.Switch {
                    checked: AppSettings.appTheme === 0
                    onToggled: AppSettings.appTheme = checked ? 0 : 1
                }
            }

            // Accent color picker. AppSettings.accentIndex is auto-saved and
            // Theme reacts by updating all Theme.accent* colors in the app.
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Accent color")
                    color: Theme.text
                    Layout.fillWidth: true
                }

                Controls.ComboBox {
                    id: accentCombo
                    model: [
                        qsTr("Green"),
                        qsTr("Blue"),
                        qsTr("Purple"),
                        qsTr("Orange"),
                        qsTr("Red"),
                        qsTr("Teal"),
                        qsTr("Pink")
                    ]
                    currentIndex: AppSettings.accentIndex
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 8
                    onActivated: AppSettings.accentIndex = currentIndex
                }
            }

            // Compact mode: HomePage and FilteredBooksPage use smaller cards
            // when this auto-saved switch is on.
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Compact mode")
                    color: Theme.text
                    Layout.fillWidth: true
                }

                Controls.Switch {
                    checked: AppSettings.compactMode
                    onToggled: AppSettings.compactMode = checked
                }
            }

            Controls.Label {
                leftPadding: Kirigami.Units.largeSpacing
                rightPadding: Kirigami.Units.largeSpacing
                text: qsTr("User: %1").arg(Api.username)
                font.weight: Font.Bold
                elide: Text.ElideRight
                visible: Api.loggedIn || Api.offlineMode
            }

            Controls.Label {
                leftPadding: Kirigami.Units.largeSpacing
                rightPadding: Kirigami.Units.largeSpacing
                text: qsTr("Server: <a href='%1'>%2</a>").arg(AppSettings.serverUrl).arg(AppSettings.serverUrl.replace(/^https?:\/\//, ''))
                textFormat: Text.RichText
                onLinkActivated: Qt.openUrlExternally(link)
                font.weight: Font.Bold
                elide: Text.ElideRight
                visible: Api.loggedIn || Api.offlineMode
            }

            Item { height: Kirigami.Units.smallSpacing; width: parent.width }

            Kirigami.Separator { Layout.fillWidth: true; visible: Api.loggedIn || Api.offlineMode }

            Item { height: Kirigami.Units.smallSpacing; width: parent.width }

            Kirigami.Heading {
                text: qsTr("Settings")
                level: 3
                leftPadding: Kirigami.Units.largeSpacing
                topPadding: Kirigami.Units.largeSpacing
                bottomPadding: 0
            }

            QtObject {
                id: settingsState
                property int saved: AppSettings.savedSyncInterval()
                property int savedProgress: AppSettings.savedProgressInterval()
                property bool savedPlayerLock: AppSettings.savedPlayerLocked()
                property bool savedSleepTimerEnabled: AppSettings.savedSleepTimerEnabled()
                property int savedSleepTimerMinutes: AppSettings.savedSleepTimerMinutes()
                property bool savedSleepTimerTrackActivity: AppSettings.savedSleepTimerTrackActivity()
                property int savedAutoCacheMode: AppSettings.savedAutoCacheMode()
                property int savedAutoCleanupMode: AppSettings.savedAutoCleanupMode()
                property int savedAutoCleanupDelay: AppSettings.savedAutoCleanupDelaySeconds()
                property int savedAutoCleanupPeriod: AppSettings.savedAutoCleanupUnusedPeriod()
                property bool intervalDirty: intervalSpin.value !== saved
                property bool progressIntervalDirty: progressIntervalSpin.value !== savedProgress
                property bool playerLockDirty: playerLockCheck.checked !== savedPlayerLock
                property bool sleepTimerEnabledDirty: sleepTimerCheck.checked !== savedSleepTimerEnabled
                property bool sleepTimerDirty: sleepTimerSpin.value !== savedSleepTimerMinutes
                property bool sleepTimerTrackDirty: sleepTimerTrackCheck.checked !== savedSleepTimerTrackActivity
                property bool autoCacheModeDirty: autoCacheCombo.currentIndex !== savedAutoCacheMode
                property bool autoCleanupModeDirty: autoCleanupCombo.currentIndex !== savedAutoCleanupMode
                property bool autoCleanupDelayDirty: autoCleanupDelaySpin.value !== savedAutoCleanupDelay
                property bool autoCleanupPeriodDirty: autoCleanupPeriodCombo.currentIndex !== savedAutoCleanupPeriod
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Sync interval:")
                }

                Controls.SpinBox {
                    id: intervalSpin
                    from: 10
                    to: 300
                    stepSize: 10
                    value: settingsState.saved
                    editable: true
                    Layout.fillWidth: true
                    font.bold: settingsState.intervalDirty

                    onValueModified: AppSettings.syncInterval = value
                }

                Controls.Label {
                    text: qsTr("sec")
                    font.bold: settingsState.intervalDirty
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Progress interval:")
                }

                Controls.SpinBox {
                    id: progressIntervalSpin
                    from: 5
                    to: 300
                    stepSize: 5
                    value: settingsState.savedProgress
                    editable: true
                    Layout.fillWidth: true
                    font.bold: settingsState.progressIntervalDirty

                    onValueModified: AppSettings.progressInterval = value
                }

                Controls.Label {
                    text: qsTr("sec")
                    font.bold: settingsState.progressIntervalDirty
                }
            }

            Item { height: Kirigami.Units.smallSpacing; width: parent.width }

            Kirigami.Separator { Layout.fillWidth: true }

            Kirigami.Heading {
                text: qsTr("Player")
                level: 3
                leftPadding: Kirigami.Units.largeSpacing
                topPadding: Kirigami.Units.largeSpacing
                bottomPadding: 0
            }

            Controls.CheckBox {
                id: playerLockCheck
                text: qsTr("Lock player controls (except play/pause)")
                leftPadding: Kirigami.Units.largeSpacing
                rightPadding: Kirigami.Units.largeSpacing
                Layout.fillWidth: true
                Component.onCompleted: checked = settingsState.savedPlayerLock
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Back step:")
                }

                Controls.SpinBox {
                    id: seekBackSpin
                    from: 5
                    to: 120
                    stepSize: 5
                    value: AppSettings.seekBackSeconds
                    editable: true
                    Layout.fillWidth: true

                    onValueModified: AppSettings.seekBackSeconds = value
                }

                Controls.Label {
                    text: qsTr("sec")
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Forward step:")
                }

                Controls.SpinBox {
                    id: seekForwardSpin
                    from: 5
                    to: 300
                    stepSize: 5
                    value: AppSettings.seekForwardSeconds
                    editable: true
                    Layout.fillWidth: true

                    onValueModified: AppSettings.seekForwardSeconds = value
                }

                Controls.Label {
                    text: qsTr("sec")
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                // Resume rewind: AudioEngine.resumeStartSeconds() subtracts
                // this value from the saved position when a book is resumed.
                Controls.Label {
                    text: qsTr("Rewind on resume:")
                    color: Theme.text
                    Layout.fillWidth: true
                }

                Controls.ComboBox {
                    id: resumeRewindCombo
                    model: [
                        qsTr("Off"),
                        qsTr("10 seconds"),
                        qsTr("30 seconds"),
                        qsTr("60 seconds")
                    ]
                    currentIndex: {
                        var v = AppSettings.resumeRewindSeconds
                        if (v === 10) return 1
                        if (v === 30) return 2
                        if (v === 60) return 3
                        return 0
                    }
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 8
                    onActivated: AppSettings.resumeRewindSeconds = [0, 10, 30, 60][currentIndex]
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                // Progress bar mode: overall book or current chapter.
                Controls.Label {
                    text: qsTr("Progress bar:")
                    color: Theme.text
                    Layout.fillWidth: true
                }

                Controls.ComboBox {
                    id: progressBarCombo
                    model: [qsTr("Overall book"), qsTr("Current chapter")]
                    currentIndex: AppSettings.progressBarMode
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 10
                    onActivated: AppSettings.progressBarMode = currentIndex
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                // Volume boost: adds up to 100% gain on top of the normal
                // volume. AudioEngine._applyVolume() caps the result at 2.0.
                Controls.Label {
                    text: qsTr("Volume boost:")
                    color: Theme.text
                    Layout.fillWidth: true
                }

                Controls.SpinBox {
                    id: volumeBoostSpin
                    from: 0
                    to: 100
                    stepSize: 10
                    value: AppSettings.volumeBoostPercent
                    editable: true
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 6
                    onValueModified: AppSettings.volumeBoostPercent = value
                }

                Controls.Label {
                    text: qsTr("%")
                    color: Theme.text
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                // Close-to-tray switch; handled by the onClosing function.
                Controls.Label {
                    text: qsTr("Close window to tray while playing")
                    color: Theme.text
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                }

                Controls.Switch {
                    checked: AppSettings.closeToTray
                    onToggled: AppSettings.closeToTray = checked
                }
            }

            Item { height: Kirigami.Units.smallSpacing; width: parent.width }

            Kirigami.Separator { Layout.fillWidth: true }

            Kirigami.Heading {
                text: qsTr("Sleep Timer")
                level: 3
                leftPadding: Kirigami.Units.largeSpacing
                topPadding: Kirigami.Units.largeSpacing
                bottomPadding: 0
            }

            Controls.CheckBox {
                id: sleepTimerCheck
                text: qsTr("Enable sleep timer")
                leftPadding: Kirigami.Units.largeSpacing
                rightPadding: Kirigami.Units.largeSpacing
                Layout.fillWidth: true
                Component.onCompleted: checked = settingsState.savedSleepTimerEnabled
            }

            RowLayout {
                visible: sleepTimerCheck.checked
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Preset:")
                    color: Theme.text
                }

                // Sleep timer presets. End of chapter/track/book set
                // sleepMode (1/2/3); AudioEngine pauses at that boundary.
                Controls.ComboBox {
                    id: sleepPresetCombo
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
                    Layout.fillWidth: true
                    currentIndex: {
                        if (AppSettings.sleepMode >= 1)
                            return 4 + AppSettings.sleepMode
                        var v = sleepTimerSpin.value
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
                            sleepTimerSpin.value = mins
                            AppSettings.sleepTimerMinutes = mins
                        }
                    }
                }
            }

            RowLayout {
                visible: sleepTimerCheck.checked
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.SpinBox {
                    id: sleepTimerSpin
                    from: 1
                    to: 120
                    stepSize: 5
                    value: settingsState.savedSleepTimerMinutes
                    editable: true
                    Layout.fillWidth: true
                    font.bold: settingsState.sleepTimerDirty

                    onValueModified: AppSettings.sleepTimerMinutes = value
                }

                Controls.Label {
                    text: qsTr("min")
                    font.bold: settingsState.sleepTimerDirty
                }
            }

            Controls.CheckBox {
                id: sleepTimerTrackCheck
                visible: sleepTimerCheck.checked
                text: qsTr("Track user activity")
                leftPadding: Kirigami.Units.largeSpacing
                rightPadding: Kirigami.Units.largeSpacing
                Layout.fillWidth: true
                Component.onCompleted: checked = settingsState.savedSleepTimerTrackActivity
            }

            Item { height: Kirigami.Units.smallSpacing; width: parent.width }

            Kirigami.Separator { Layout.fillWidth: true }

            Kirigami.Heading {
                text: qsTr("Media Cache")
                level: 3
                leftPadding: Kirigami.Units.largeSpacing
                topPadding: Kirigami.Units.largeSpacing
                bottomPadding: 0
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Automatically cache:")
                }

                Controls.ComboBox {
                    id: autoCacheCombo
                    model: [qsTr("Off"), qsTr("On"), qsTr("Text books only"), qsTr("Audio books only")]
                    Layout.fillWidth: true
                    font.bold: settingsState.autoCacheModeDirty
                    Component.onCompleted: currentIndex = settingsState.savedAutoCacheMode

                    onActivated: AppSettings.autoCacheMode = currentIndex
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Auto cleanup:")
                }

                Controls.ComboBox {
                    id: autoCleanupCombo
                    model: [qsTr("Off"), qsTr("After finishing"), qsTr("Unused media")]
                    Layout.fillWidth: true
                    font.bold: settingsState.autoCleanupModeDirty
                    Component.onCompleted: currentIndex = settingsState.savedAutoCleanupMode

                    onActivated: AppSettings.autoCleanupMode = currentIndex
                }
            }

            RowLayout {
                visible: autoCleanupCombo.currentIndex === 1
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Delete after finishing:")
                }

                Controls.SpinBox {
                    id: autoCleanupDelaySpin
                    from: 1
                    to: 3600
                    stepSize: 1
                    value: settingsState.savedAutoCleanupDelay
                    editable: true
                    Layout.fillWidth: true
                    font.bold: settingsState.autoCleanupDelayDirty

                    onValueModified: AppSettings.autoCleanupDelaySeconds = value
                }

                Controls.Label {
                    text: qsTr("sec")
                    font.bold: settingsState.autoCleanupDelayDirty
                }
            }

            RowLayout {
                visible: autoCleanupCombo.currentIndex === 2
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Delete unused after:")
                }

                Controls.ComboBox {
                    id: autoCleanupPeriodCombo
                    model: [qsTr("Week"), qsTr("Month"), qsTr("Year")]
                    Layout.fillWidth: true
                    font.bold: settingsState.autoCleanupPeriodDirty
                    Component.onCompleted: currentIndex = settingsState.savedAutoCleanupPeriod

                    onActivated: AppSettings.autoCleanupUnusedPeriod = currentIndex
                }
            }

            Controls.Label {
                text: qsTr("Cached: %1").arg(formatBytes(Api.mediaCacheSize))
                leftPadding: Kirigami.Units.largeSpacing
                rightPadding: Kirigami.Units.largeSpacing
                color: Kirigami.Theme.disabledTextColor
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Button {
                    icon.name: "edit-delete"
                    text: qsTr("Clear Cache")
                    Layout.fillWidth: true
                    onClicked: {
                        Api.clearMediaCache()
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Button {
                    icon.name: "media-playback-stop"
                    text: qsTr("Clear Finished Cache")
                    Layout.fillWidth: true
                    onClicked: {
                        Api.clearFinishedMediaCache()
                    }
                }
            }

            Item { height: Kirigami.Units.smallSpacing; width: parent.width }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Button {
                    text: qsTr("Save")
                    enabled: settingsState.intervalDirty || settingsState.progressIntervalDirty || settingsState.playerLockDirty || settingsState.sleepTimerEnabledDirty || settingsState.sleepTimerDirty || settingsState.sleepTimerTrackDirty || settingsState.autoCacheModeDirty || settingsState.autoCleanupModeDirty || settingsState.autoCleanupDelayDirty || settingsState.autoCleanupPeriodDirty
                    Layout.fillWidth: true
                    onClicked: {
                        if (settingsState.intervalDirty) {
                            settingsState.saved = intervalSpin.value
                            AppSettings.saveSyncInterval()
                        }
                        if (settingsState.progressIntervalDirty) {
                            settingsState.savedProgress = progressIntervalSpin.value
                            AppSettings.saveProgressInterval()
                        }
                        if (settingsState.playerLockDirty) {
                            settingsState.savedPlayerLock = playerLockCheck.checked
                            AppSettings.playerLocked = playerLockCheck.checked
                            AppSettings.savePlayerLocked()
                        }
                        if (settingsState.sleepTimerEnabledDirty) {
                            settingsState.savedSleepTimerEnabled = sleepTimerCheck.checked
                            AppSettings.sleepTimerEnabled = sleepTimerCheck.checked
                            AppSettings.saveSleepTimerEnabled()
                        }
                        if (settingsState.sleepTimerDirty) {
                            settingsState.savedSleepTimerMinutes = sleepTimerSpin.value
                            AppSettings.sleepTimerMinutes = sleepTimerSpin.value
                            AppSettings.saveSleepTimerMinutes()
                        }
                        if (settingsState.sleepTimerTrackDirty) {
                            settingsState.savedSleepTimerTrackActivity = sleepTimerTrackCheck.checked
                            AppSettings.sleepTimerTrackActivity = sleepTimerTrackCheck.checked
                            AppSettings.saveSleepTimerTrackActivity()
                        }
                        if (settingsState.autoCacheModeDirty) {
                            settingsState.savedAutoCacheMode = autoCacheCombo.currentIndex
                            AppSettings.autoCacheMode = autoCacheCombo.currentIndex
                            AppSettings.saveAutoCacheMode()
                        }
                        if (settingsState.autoCleanupModeDirty) {
                            settingsState.savedAutoCleanupMode = autoCleanupCombo.currentIndex
                            AppSettings.autoCleanupMode = autoCleanupCombo.currentIndex
                            AppSettings.saveAutoCleanupMode()
                        }
                        if (settingsState.autoCleanupDelayDirty) {
                            settingsState.savedAutoCleanupDelay = autoCleanupDelaySpin.value
                            AppSettings.autoCleanupDelaySeconds = autoCleanupDelaySpin.value
                            AppSettings.saveAutoCleanupDelaySeconds()
                        }
                        if (settingsState.autoCleanupPeriodDirty) {
                            settingsState.savedAutoCleanupPeriod = autoCleanupPeriodCombo.currentIndex
                            AppSettings.autoCleanupUnusedPeriod = autoCleanupPeriodCombo.currentIndex
                            AppSettings.saveAutoCleanupUnusedPeriod()
                        }
                    }
                }

                Controls.Button {
                    text: qsTr("Reset")
                    onClicked: {
                        intervalSpin.value = 60
                        AppSettings.resetSyncInterval()
                        settingsState.saved = 60
                        progressIntervalSpin.value = 30
                        AppSettings.resetProgressInterval()
                        settingsState.savedProgress = 30
                        playerLockCheck.checked = false
                        AppSettings.resetPlayerLocked()
                        settingsState.savedPlayerLock = false
                        seekBackSpin.value = 10
                        AppSettings.seekBackSeconds = 10
                        seekForwardSpin.value = 30
                        AppSettings.seekForwardSeconds = 30
                        sleepTimerCheck.checked = false
                        AppSettings.resetSleepTimerEnabled()
                        settingsState.savedSleepTimerEnabled = false
                        sleepTimerSpin.value = 30
                        AppSettings.resetSleepTimerMinutes()
                        settingsState.savedSleepTimerMinutes = 30
                        sleepTimerTrackCheck.checked = true
                        AppSettings.resetSleepTimerTrackActivity()
                        settingsState.savedSleepTimerTrackActivity = true
                        autoCacheCombo.currentIndex = 1
                        AppSettings.resetAutoCacheMode()
                        settingsState.savedAutoCacheMode = 1
                        autoCleanupCombo.currentIndex = 0
                        AppSettings.resetAutoCleanupMode()
                        settingsState.savedAutoCleanupMode = 0
                        autoCleanupDelaySpin.value = 10
                        AppSettings.resetAutoCleanupDelaySeconds()
                        settingsState.savedAutoCleanupDelay = 10
                        autoCleanupPeriodCombo.currentIndex = 0
                        AppSettings.resetAutoCleanupUnusedPeriod()
                        settingsState.savedAutoCleanupPeriod = 0
                    }
                }
            }

            Item { height: Kirigami.Units.smallSpacing; width: parent.width }

            Kirigami.Separator { Layout.fillWidth: true }

            Kirigami.Heading {
                text: qsTr("Account")
                level: 3
                leftPadding: Kirigami.Units.largeSpacing
                topPadding: Kirigami.Units.largeSpacing
                bottomPadding: 0
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Button {
                    icon.name: "media-playlist-shuffle"
                    text: qsTr("Collections & Playlists")
                    Layout.fillWidth: true
                    onClicked: {
                        drawer.close()
                        pageStack.push(Qt.resolvedUrl("pages/ListsPage.qml"))
                    }
                }
            }

            Controls.Label {
                leftPadding: Kirigami.Units.largeSpacing
                rightPadding: Kirigami.Units.largeSpacing
                text: qsTr("Saved accounts:")
                color: Theme.textDim
                visible: AppSettings.accounts.length > 0
            }

            // Saved account profiles. Selecting another profile calls
            // Api.switchAccount(), which loads that profile's token from
            // the keychain and reloads the home page.
            Controls.ComboBox {
                id: accountCombo
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                visible: AppSettings.accounts.length > 0
                model: AppSettings.accounts
                textRole: "label"
                currentIndex: {
                    var list = AppSettings.accounts
                    for (var i = 0; i < list.length; ++i) {
                        if (list[i].serverUrl === AppSettings.serverUrl
                            && list[i].username === AppSettings.username)
                            return i
                    }
                    return -1
                }
                onActivated: {
                    var list = AppSettings.accounts
                    if (currentIndex >= 0 && currentIndex < list.length) {
                        var acc = list[currentIndex]
                        drawer.close()
                        playerItem.stopPlayback()
                        Api.switchAccount(acc.serverUrl, acc.username)
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Button {
                    icon.name: "list-add"
                    text: qsTr("Add account")
                    Layout.fillWidth: true
                    onClicked: {
                        drawer.close()
                        playerItem.stopPlayback()
                        Api.prepareAccountSwitch()
                        pageStack.clear()
                        pageStack.push(Qt.resolvedUrl("pages/LoginPage.qml"))
                    }
                }

                Controls.Button {
                    icon.name: "system-log-out"
                    text: qsTr("Logout")
                    Layout.fillWidth: true
                    onClicked: {
                        drawer.close()
                        if (playerItem)
                            playerItem.stopPlayback()
                        Api.stopAutoSync()
                        Api.clearPersistedCredentials()
                        Api.logout()
                        pageStack.clear()
                        pageStack.push(Qt.resolvedUrl("pages/LoginPage.qml"))
                    }
                }
            }

            Item { height: Kirigami.Units.smallSpacing; width: parent.width }

            Kirigami.Separator { Layout.fillWidth: true }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Button {
                    icon.name: "preferences-desktop-keyboard"
                    text: qsTr("Keyboard shortcuts")
                    Layout.fillWidth: true
                    onClicked: {
                        drawer.close()
                        pageStack.push(Qt.resolvedUrl("pages/ShortcutsPage.qml"))
                    }
                }

                Controls.Button {
                    icon.name: "help-about"
                    text: qsTr("About")
                    Layout.fillWidth: true
                    onClicked: {
                        drawer.close()
                        pageStack.push(Qt.resolvedUrl("pages/AboutPage.qml"))
                    }
                }
            }
        }
    }

    Component.onCompleted: {
        Api.playerEngine = playerItem
        Api.restoreCredentials()
    }

    footer: !root.miniMode && (Api.loggedIn || Api.offlineMode)
        && (root.player.bookDuration > 0 || Api.downloadQueueActive)
        ? downloadFooter : null

    readonly property QtObject downloadFooter: ColumnLayout {
        spacing: 0
        PlayerBar {
            player: root.player
            playerLocked: AppSettings.playerLocked
            visible: root.player.bookDuration > 0
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.topMargin: Kirigami.Units.smallSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing
        }
        DownloadQueueBar {
            api: Api
            visible: Api.downloadQueueActive
            Layout.fillWidth: true
        }
    }

    // Mini player window content for rollup mode.
    // This overlay covers the page stack and is the only visible content
    // while miniMode is true. The top strip can drag the window and has
    // the "Full mode" button that calls exitMiniMode(); below it is the
    // same PlayerBar component used in full mode, with all controls active.
    Rectangle {
        id: miniModePanel
        visible: root.miniMode
        anchors.fill: parent
        z: 1000
        color: Theme.bg
        border.width: 1
        border.color: Theme.border

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                color: Theme.bg

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Kirigami.Units.mediumSpacing
                    anchors.rightMargin: Kirigami.Units.smallSpacing
                    spacing: Kirigami.Units.smallSpacing

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        Controls.Label {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Kabs player")
                            color: Theme.text
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            width: parent.width - 4
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton
                            onPressed: root.startSystemMove()
                            onDoubleClicked: root.exitMiniMode()
                        }
                    }

                    KabsHeaderButton {
                        iconName: "view-restore"
                        text: qsTr("Full mode")
                        showText: true
                        onClicked: root.exitMiniMode()
                    }
                    KabsHeaderButton {
                        iconName: "window-minimize"
                        text: qsTr("Minimize")
                        showText: false
                        onClicked: root.showMinimized()
                    }
                    KabsHeaderButton {
                        iconName: "window-close"
                        text: qsTr("Close")
                        showText: false
                        danger: true
                        onClicked: root.close()
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: Theme.border
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                PlayerBar {
                    id: miniPlayerBar
                    anchors.fill: parent
                    anchors.margins: 6
                    player: root.player
                    playerLocked: AppSettings.playerLocked
                    compact: true
                    visible: root.player.bookDuration > 0
                }

                Controls.Label {
                    anchors.centerIn: parent
                    visible: root.player.bookDuration <= 0
                    text: qsTr("Nothing is playing")
                    color: Theme.textDim
                }
            }
        }
    }

    Connections {
        target: Api
        function onLoginSuccess(token) {
            Api.persistCredentials()
            Api.startAutoSync()
            pageStack.clear()
            pageStack.push(Qt.resolvedUrl("pages/HomePage.qml"))
            if (playerItem)
                playerItem.restoreLastBook()
        }
        function onAuthorizeSuccess() {
            Api.startAutoSync()
            pageStack.clear()
            pageStack.push(Qt.resolvedUrl("pages/HomePage.qml"))
            if (playerItem)
                playerItem.restoreLastBook()
        }
        function onAuthorizeError(msg) {
            if (Api.offlineMode) {
                if (!pageStack.currentItem || pageStack.currentItem.isLoginPage)
                    pageStack.push(Qt.resolvedUrl("pages/HomePage.qml"))
                if (playerItem)
                    playerItem.restoreLastBook()
                return
            }
            const current = pageStack.currentItem
            if (current && current.isLoginPage) {
                current.finishAutoLogin(msg)
            } else {
                pageStack.clear()
                pageStack.push(Qt.resolvedUrl("pages/LoginPage.qml"), { errorMessage: msg })
            }
        }
        function onTokenRefreshed() {
            Api.authorize()
        }
        function onOfflineModeChanged() {
            if (Api.offlineMode && playerItem)
                playerItem.restoreLastBook()
        }
        function onCredentialsRestored() {
            if (Api.loggedIn)
                Api.authorizeStartup()
        }
        // Show a desktop notification when an item finishes downloading
        // for offline use. (Android has no tray notifications here.)
        function onMediaCacheItemCached(itemId) {
            if (Qt.platform.os !== "android")
                Tray.notify(qsTr("Download finished"),
                            qsTr("An audiobook is ready offline."))
        }
    }

    AudioEngine {
        id: playerItem
    }

    Connections {
        target: Qt.platform.os === "android" ? null : Tray
        function onShowRequested() {
            if (root.visibility === Window.Minimized)
                root.showNormal()
            else
                root.show()
            root.raise()
            root.requestActivate()
        }
        function onQuitRequested() {
            Qt.quit()
        }
    }

    SslErrorDialog {
        id: sslDialog
    }

    Connections {
        target: Api
        function onSslErrorRequested(decisionId, hostname, errorMessage) {
            sslDialog.decisionId = decisionId
            sslDialog.serverHostname = hostname
            sslDialog.errorMessage = errorMessage
            sslDialog.open()
        }
    }

    MouseArea {
        anchors.fill: parent
        z: -1
        propagateComposedEvents: true
        onPressed: playerItem.resetActivityTimer()
        onPositionChanged: playerItem.resetActivityTimer()
        onWheel: playerItem.resetActivityTimer()
    }

    // Resize handles for the frameless window
    MouseArea {
        anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
        width: 5; z: 1000; cursorShape: Qt.SizeHorCursor
        onPressed: root.startSystemResize(Qt.LeftEdge)
    }
    MouseArea {
        anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
        width: 5; z: 1000; cursorShape: Qt.SizeHorCursor
        onPressed: root.startSystemResize(Qt.RightEdge)
    }
    MouseArea {
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        height: 4; z: 1000; cursorShape: Qt.SizeVerCursor
        onPressed: root.startSystemResize(Qt.TopEdge)
    }
    MouseArea {
        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        height: 5; z: 1000; cursorShape: Qt.SizeVerCursor
        onPressed: root.startSystemResize(Qt.BottomEdge)
    }
    MouseArea {
        anchors.left: parent.left; anchors.top: parent.top
        width: 9; height: 9; z: 1001; cursorShape: Qt.SizeFDiagCursor
        onPressed: root.startSystemResize(Qt.LeftEdge | Qt.TopEdge)
    }
    MouseArea {
        anchors.right: parent.right; anchors.top: parent.top
        width: 9; height: 9; z: 1001; cursorShape: Qt.SizeBDiagCursor
        onPressed: root.startSystemResize(Qt.RightEdge | Qt.TopEdge)
    }
    MouseArea {
        anchors.left: parent.left; anchors.bottom: parent.bottom
        width: 9; height: 9; z: 1001; cursorShape: Qt.SizeBDiagCursor
        onPressed: root.startSystemResize(Qt.LeftEdge | Qt.BottomEdge)
    }
    MouseArea {
        anchors.right: parent.right; anchors.bottom: parent.bottom
        width: 9; height: 9; z: 1001; cursorShape: Qt.SizeFDiagCursor
        onPressed: root.startSystemResize(Qt.RightEdge | Qt.BottomEdge)
    }
}
