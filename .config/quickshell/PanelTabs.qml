import QtQuick

// Page switcher of the clock panel: one glyph + short label per page, with a
// 2px accent rule that slides under the selected one.
//
// Width is deliberately content-driven: ClockPanelWindow sizes the card to
// max(page.preferredWidth, tabs.implicitWidth + padding), so adding a page here
// widens the panel without touching any page file.
Item {
    id: root

    property var pages: []
    property int currentIndex: 0
    // Pages cannot be switched while the card is resizing: the click would land
    // on a page that is already fading out.
    property bool interactive: true

    signal activated(int index)

    readonly property int itemHeight: 30
    readonly property int itemPadX: 9
    readonly property int itemSpacing: 4

    implicitWidth: row.implicitWidth
    implicitHeight: root.itemHeight

    Row {
        id: row

        anchors.left: parent.left
        anchors.top: parent.top
        spacing: root.itemSpacing

        Repeater {
            model: root.pages

            Item {
                id: tab

                required property var modelData
                required property int index

                readonly property bool selected: root.currentIndex === tab.index
                readonly property bool hovered: hoverHandler.hovered

                implicitWidth: labelRow.implicitWidth + root.itemPadX * 2
                implicitHeight: root.itemHeight

                Row {
                    id: labelRow

                    anchors.centerIn: parent
                    // Sits a little high so the indicator below has room.
                    anchors.verticalCenterOffset: -1
                    spacing: 5

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: tab.modelData.icon
                        font: Theme.font(13)
                        color: tab.selected ? Theme.accent
                            : tab.hovered ? Theme.foreground : Theme.subtext

                        Behavior on color {
                            ColorAnimation { duration: Theme.animFast }
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: tab.modelData.label
                        font: Theme.font(13, { weight: tab.selected ? Font.Medium : Font.Normal })
                        color: tab.selected ? Theme.accent
                            : tab.hovered ? Theme.foreground : Theme.subtext

                        Behavior on color {
                            ColorAnimation { duration: Theme.animFast }
                        }
                    }
                }

                HoverHandler {
                    id: hoverHandler

                    enabled: root.interactive
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    enabled: root.interactive
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.activated(tab.index)
                }
            }
        }
    }

    Rectangle {
        id: indicator

        // Reading the delegate's geometry is what makes one shared rule slide
        // instead of every tab animating its own underline.
        readonly property var activeItem: row.children.length > root.currentIndex
            ? row.children[root.currentIndex] : null

        x: activeItem !== null ? activeItem.x + 6 : 0
        width: activeItem !== null ? Math.max(0, activeItem.width - 12) : 0
        height: 2
        radius: 1
        y: root.itemHeight - 2
        color: Theme.accent
        opacity: root.interactive || activeItem !== null ? 1 : 0.4

        Behavior on x {
            NumberAnimation {
                duration: Theme.animNormal
                easing.type: Easing.OutCubic
            }
        }
        Behavior on width {
            NumberAnimation {
                duration: Theme.animNormal
                easing.type: Easing.OutCubic
            }
        }
    }
}
