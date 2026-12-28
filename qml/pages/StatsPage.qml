// Statistics page computed locally from Api.userProgress:
// total listening time (sum of currentTime), finished books, started books,
// active days, and current/best listening streaks. A day counts when a
// progress record was updated or finished on that calendar day.
import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../components"

Kirigami.ScrollablePage {
    background: Rectangle { color: Theme.bg }
    Kirigami.Theme.backgroundColor: Theme.bg
    Kirigami.Theme.alternateBackgroundColor: Theme.surfaceAlt
    Kirigami.Theme.textColor: Theme.text
    Kirigami.Theme.disabledTextColor: Theme.iconDim
    Kirigami.Theme.highlightColor: Theme.accent
    Kirigami.Theme.highlightedTextColor: Theme.accentText
    id: page
    title: qsTr("Statistics")

    property double totalSeconds: 0
    property int finishedBooks: 0
    property int startedBooks: 0
    property int currentStreak: 0
    property int bestStreak: 0
    property int activeDays: 0

    readonly property string listeningText: {
        var total = Math.round(totalSeconds)
        var h = Math.floor(total / 3600)
        var m = Math.floor((total % 3600) / 60)
        if (h > 0) return h + " h " + m + " min"
        return m + " min"
    }

    header: KabsHeader {
        headerTitle: qsTr("Statistics")
        showBack: true
    }

    function dayKey(ms) {
        var d = new Date(ms)
        return d.getFullYear() + "-" + ("0" + (d.getMonth() + 1)).slice(-2)
            + "-" + ("0" + d.getDate()).slice(-2)
    }

    function refresh() {
        var list = Api.userProgress() || []
        var total = 0
        var finished = 0
        var started = 0
        var days = {}
        for (var i = 0; i < list.length; ++i) {
            var p = list[i] || {}
            var ct = Number(p.currentTime) || 0
            if (ct > 0) total += ct
            if (p.isFinished === true) finished++
            if (ct > 0 || (Number(p.ebookProgress) || 0) > 0 || p.isFinished === true)
                started++
            var t = Number(p.lastUpdate) || Number(p.finishedAt) || Number(p.startedAt) || 0
            if (t > 0)
                days[dayKey(t)] = true
        }
        totalSeconds = total
        finishedBooks = finished
        startedBooks = started

        var keys = Object.keys(days)
        keys.sort()
        var best = 0
        var run = 0
        var prev = null
        for (var k = 0; k < keys.length; ++k) {
            var d = new Date(keys[k] + "T00:00:00")
            if (prev !== null) {
                var diff = Math.round((d.getTime() - prev.getTime()) / 86400000)
                if (diff === 1) run++
                else run = 1
            } else {
                run = 1
            }
            if (run > best) best = run
            prev = d
        }
        bestStreak = best
        activeDays = keys.length

        // Current streak: count back from today, or from yesterday if today has no activity yet.
        var current = 0
        var cursor = new Date()
        cursor.setHours(0, 0, 0, 0)
        if (!days[dayKey(cursor.getTime())])
            cursor.setDate(cursor.getDate() - 1)
        while (days[dayKey(cursor.getTime())]) {
            current++
            cursor.setDate(cursor.getDate() - 1)
        }
        currentStreak = current
    }

    ColumnLayout {
        width: page.width
        spacing: Kirigami.Units.largeSpacing

        Item { height: Kirigami.Units.smallSpacing; width: 1 }

        Kirigami.Heading {
            text: qsTr("Your listening")
            level: 2
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            color: Theme.text
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            implicitHeight: listeningColumn.implicitHeight + Kirigami.Units.largeSpacing * 2
            radius: 12
            color: Theme.surface

            ColumnLayout {
                id: listeningColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Kirigami.Units.largeSpacing
                anchors.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Listening time")
                    color: Theme.textDim
                }
                Kirigami.Heading {
                    text: page.listeningText
                    level: 1
                    color: Theme.accent
                }
                Controls.Label {
                    text: qsTr("Total time across all books in your progress list.")
                    color: Theme.textMuted
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            implicitHeight: finishedColumn.implicitHeight + Kirigami.Units.largeSpacing * 2
            radius: 12
            color: Theme.surface

            ColumnLayout {
                id: finishedColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Kirigami.Units.largeSpacing
                anchors.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Books finished")
                    color: Theme.textDim
                }
                Kirigami.Heading {
                    text: page.finishedBooks.toString()
                    level: 1
                    color: Theme.accent
                }
                Controls.Label {
                    text: qsTr("%1 books started in total.").arg(page.startedBooks)
                    color: Theme.textMuted
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            implicitHeight: streakColumn.implicitHeight + Kirigami.Units.largeSpacing * 2
            radius: 12
            color: Theme.surface

            ColumnLayout {
                id: streakColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Kirigami.Units.largeSpacing
                anchors.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                Controls.Label {
                    text: qsTr("Reading streak")
                    color: Theme.textDim
                }
                Kirigami.Heading {
                    text: page.currentStreak === 1
                        ? qsTr("1 day")
                        : qsTr("%1 days").arg(page.currentStreak)
                    level: 1
                    color: Theme.accent
                }
                Controls.Label {
                    text: qsTr("Best streak: %1 day(s). Active days: %2.")
                        .arg(page.bestStreak).arg(page.activeDays)
                    color: Theme.textMuted
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
            }
        }

        Controls.Label {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.bottomMargin: Kirigami.Units.largeSpacing
            text: qsTr("Statistics use the listening progress saved on this server. A day counts when you listened or finished a book on that day.")
            color: Theme.textMuted
            wrapMode: Text.Wrap
        }
    }

    Component.onCompleted: refresh()

    Connections {
        target: Api
        function onUserProgressData(progressData) {
            page.refresh()
        }
    }
}
