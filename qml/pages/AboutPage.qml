// About page: shows app version, developer credit, project history,
// license, a way to support development through Cash App, and the
// list of third-party dependencies.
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
    title: qsTr("About")

    header: KabsHeader {
        headerTitle: qsTr("About")
        showBack: true
    }

    ColumnLayout {
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 4,
                        Kirigami.Units.gridUnit * 24)
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Kirigami.Units.smallSpacing

        Item { height: Kirigami.Units.largeSpacing; width: 1 }

        Kirigami.Heading {
            text: qsTr("Kabs")
            level: 1
            Layout.alignment: Qt.AlignHCenter
        }

        Controls.Label {
            text: aboutVersion
            font.bold: true
            Layout.alignment: Qt.AlignHCenter
        }

        Item { height: Kirigami.Units.smallSpacing; width: 1 }

        // Developer credit for this fork.
        Controls.Label {
            text: qsTr("Developed by T'Van Calvin")
            font.bold: true
            Layout.alignment: Qt.AlignHCenter
        }

        Controls.Label {
            text: qsTr("\u00A9 2026 T'Van Calvin")
            Layout.alignment: Qt.AlignHCenter
            opacity: 0.6
        }

        // Keep credit to the original Absigami author as required by
        // the GPL-3.0 license.
        Controls.Label {
            text: qsTr("Kabs is a fork of Absigami by Markov Dmitry Mikhailovich")
            Layout.alignment: Qt.AlignHCenter
            opacity: 0.6
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            Layout.fillWidth: true
        }

        Kirigami.UrlButton {
            text: qsTr("https://gitlab.com/13werwolf13/absigami")
            url: "https://gitlab.com/13werwolf13/absigami"
            Layout.alignment: Qt.AlignHCenter
        }

        Controls.Label {
            text: qsTr("Licensed under the GNU General Public License v3")
            Layout.alignment: Qt.AlignHCenter
            opacity: 0.6
        }

        Item { height: Kirigami.Units.largeSpacing; width: 1 }

        Kirigami.Separator { Layout.fillWidth: true }

        // Optional support section. The link opens Cash App with the
        // developer's $cashtag; no payment is handled inside Kabs.
        Kirigami.Heading {
            text: qsTr("Support Kabs")
            level: 3
            leftPadding: Kirigami.Units.largeSpacing
            topPadding: Kirigami.Units.largeSpacing
        }

        Controls.Label {
            text: qsTr("If you like Kabs, you can send a tip on Cash App:")
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            leftPadding: Kirigami.Units.largeSpacing
            rightPadding: Kirigami.Units.largeSpacing
            opacity: 0.8
        }

        Kirigami.UrlButton {
            text: qsTr("Cash App: $tvancalvin")
            url: "https://cash.app/$tvancalvin"
            Layout.leftMargin: Kirigami.Units.largeSpacing
        }

        Item { height: Kirigami.Units.largeSpacing; width: 1 }

        Kirigami.Separator { Layout.fillWidth: true }

        Kirigami.Heading {
            text: qsTr("Dependencies")
            level: 3
            leftPadding: Kirigami.Units.largeSpacing
            topPadding: Kirigami.Units.largeSpacing
        }

        Repeater {
            model: aboutDependencies
            delegate: RowLayout {
                required property var modelData
                width: parent.width
                spacing: Kirigami.Units.smallSpacing
                Controls.Label {
                    text: modelData.name + ":"
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }
                Kirigami.UrlButton {
                    visible: modelData.version.toString().startsWith("http")
                    text: modelData.name
                    url: modelData.version
                    font.bold: true
                }
                Controls.Label {
                    visible: !modelData.version.toString().startsWith("http")
                    text: modelData.version
                    font.bold: true
                }
            }
        }

        Item { height: Kirigami.Units.largeSpacing; width: 1 }
    }
}
