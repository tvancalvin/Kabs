import QtQuick
import QtQuick.Controls 2.15 as Controls
import QtQuick.Layouts
import QtQuick.Window 2.15
import org.kde.kirigami as Kirigami

Rectangle {
    id: root

    property string headerTitle: ""
    property bool showMenu: true
    property bool showBack: false
    property bool popOnBack: true
    signal backRequested()
    default property alias extraItems: extraRow.data

    implicitHeight: 52
    color: Theme.bg

    // Drag the frameless window by its header. Double click maximizes.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        onPressed: applicationWindow().startSystemMove()
        onDoubleClicked: {
            var w = applicationWindow()
            if (w.visibility === Window.Maximized)
                w.showNormal()
            else
                w.showMaximized()
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.mediumSpacing
        anchors.rightMargin: Kirigami.Units.mediumSpacing
        spacing: Kirigami.Units.smallSpacing

        KabsHeaderButton {
            visible: root.showMenu
            iconName: "application-menu"
            text: qsTr("Menu")
            showText: false
            onClicked: {
                if (applicationWindow().globalDrawer)
                    applicationWindow().globalDrawer.open()
            }
        }

        KabsHeaderButton {
            visible: root.showBack
            iconName: "go-previous"
            text: qsTr("Back")
            onClicked: {
                root.backRequested()
                if (root.popOnBack && applicationWindow().pageStack.depth > 1)
                    applicationWindow().pageStack.pop()
            }
        }

        Controls.Label {
            text: root.headerTitle
            color: Theme.text
            font.weight: Font.DemiBold
            font.pointSize: Kirigami.Theme.defaultFont.pointSize + 2
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.smallSpacing
        }

        RowLayout {
            id: extraRow
            spacing: Kirigami.Units.smallSpacing
        }

        // Roll-up button: only shown in full mode and only when a book is
        // loaded in the player. Emits no extra signal; it calls the window's
        // toggleMiniMode() directly so every page gets the same behavior.
        KabsHeaderButton {
            visible: applicationWindow().miniMode !== true
                && applicationWindow().player !== null
                && applicationWindow().player !== undefined
                && applicationWindow().player.bookDuration > 0
            iconName: "window-shade"
            text: qsTr("Player only")
            showText: false
            onClicked: {
                if (applicationWindow().toggleMiniMode)
                    applicationWindow().toggleMiniMode()
            }
        }

        // Frameless window controls
        KabsHeaderButton {
            iconName: "window-minimize"
            text: qsTr("Minimize")
            showText: false
            onClicked: applicationWindow().showMinimized()
        }
        KabsHeaderButton {
            iconName: applicationWindow().visibility === Window.Maximized
                ? "window-restore" : "window-maximize"
            text: applicationWindow().visibility === Window.Maximized
                ? qsTr("Restore") : qsTr("Maximize")
            showText: false
            onClicked: {
                var w = applicationWindow()
                if (w.visibility === Window.Maximized)
                    w.showNormal()
                else
                    w.showMaximized()
            }
        }
        KabsHeaderButton {
            iconName: "window-close"
            text: qsTr("Close")
            showText: false
            danger: true
            onClicked: applicationWindow().close()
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
