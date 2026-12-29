// Keyboard shortcuts page: lists the global playback shortcuts and the
// setting that controls the seek amounts. Shortcuts are ignored while a
// text field, spin box, or combo box owns the keyboard focus.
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
    title: qsTr("Keyboard shortcuts")

    header: KabsHeader {
        headerTitle: qsTr("Keyboard shortcuts")
        showBack: true
    }

    // Shortcut list entries: keys shown in a key-cap box, action text.
    readonly property var shortcuts: [
        { keys: "Space", action: qsTr("Play or pause") },
        { keys: "←", action: qsTr("Seek back %1 seconds").arg(AppSettings.seekBackSeconds) },
        { keys: "→", action: qsTr("Seek forward %1 seconds").arg(AppSettings.seekForwardSeconds) },
        { keys: "N", action: qsTr("Next track") },
        { keys: "P", action: qsTr("Previous track") },
        { keys: "B", action: qsTr("Add a bookmark at the current position") }
    ]

    ColumnLayout {
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 4,
                        Kirigami.Units.gridUnit * 26)
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Kirigami.Units.smallSpacing

        Item { height: Kirigami.Units.largeSpacing; width: 1 }

        Kirigami.Heading {
            text: qsTr("Keyboard shortcuts")
            level: 1
            Layout.fillWidth: true
        }

        Controls.Label {
            text: qsTr("These shortcuts work anywhere in Kabs, except while typing in a text field.")
            color: Theme.textDim
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Item { height: Kirigami.Units.smallSpacing; width: 1 }

        Repeater {
            model: shortcuts
            delegate: Rectangle {
                required property var modelData
                Layout.fillWidth: true
                radius: 8
                color: Theme.surface
                border.width: 1
                border.color: Theme.border
                implicitHeight: shortcutRow.implicitHeight + Kirigami.Units.mediumSpacing * 2

                RowLayout {
                    id: shortcutRow
                    anchors.fill: parent
                    anchors.leftMargin: Kirigami.Units.largeSpacing
                    anchors.rightMargin: Kirigami.Units.largeSpacing
                    spacing: Kirigami.Units.largeSpacing

                    // Key-cap box so the key is easy to spot.
                    Rectangle {
                        Layout.preferredWidth: Math.max(54, keyLabel.implicitWidth + 20)
                        Layout.preferredHeight: 30
                        radius: 6
                        color: Theme.buttonBg
                        border.width: 1
                        border.color: Theme.border

                        Controls.Label {
                            id: keyLabel
                            anchors.centerIn: parent
                            text: modelData.keys
                            color: Theme.text
                            font.weight: Font.DemiBold
                        }
                    }

                    Controls.Label {
                        text: modelData.action
                        color: Theme.text
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }
                }
            }
        }

        Item { height: Kirigami.Units.largeSpacing; width: 1 }

        Controls.Label {
            text: qsTr("Change the back and forward seek amounts in Settings under Player.")
            color: Theme.textDim
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Item { height: Kirigami.Units.largeSpacing; width: 1 }
    }
}
