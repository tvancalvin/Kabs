import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../js/BookUtils.js" as U

Rectangle {
    id: root

    property QtObject player: null
    property bool playerLocked: false
    // The progress slider shows the whole-book position. While the user
    // drags or clicks it, keep the value local and seek once on release.
    property bool bookSliderDragging: false
    property double bookSliderDragValue: 0.0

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
                    player.seekBySeconds(-AppSettings.seekStepSeconds)
                }
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: qsTr("Back %1 seconds").arg(AppSettings.seekStepSeconds)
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
                    player.seekBySeconds(AppSettings.seekStepSeconds)
                }
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: qsTr("Forward %1 seconds").arg(AppSettings.seekStepSeconds)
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

            Controls.Label {
                text: formatTime(player.bookPosition) + " / "
                    + formatTime(player.bookDuration > 0 ? player.bookDuration : player.duration)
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
                to: player.bookDuration > 0 ? player.bookDuration : 1
                value: root.bookSliderDragging ? root.bookSliderDragValue : player.bookPosition
                enabled: player.bookDuration > 0 && !root.playerLocked
                onPressedChanged: {
                    if (pressed) {
                        root.bookSliderDragging = true
                        root.bookSliderDragValue = value
                    } else if (root.bookSliderDragging) {
                        var target = root.bookSliderDragValue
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

        Controls.Label {
            text: qsTr("Sleep: %1").arg(formatTime(player.sleepTimerRemaining))
            color: Theme.warning
            font.pointSize: Kirigami.Theme.defaultFont.pointSize - 2
            Layout.alignment: Qt.AlignHCenter
            visible: player.sleepTimerEnabled && player.sleepTimerMinutes > 0 && player.playing && player.sleepTimerRemaining > 0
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
}
