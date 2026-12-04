import QtQuick

// One on/off tile of the control page.
//
// Shape follows the Clavis tiles without their editing machinery: off is a
// stadium (radius = half the height), on is a rounded card, and switching
// between them is what makes the grid read as "these are switches, not a list".
// The colour of the on state is derived from Theme.accent instead of using
// Theme.activeBg, because activeBg carries its own alpha and disappears on the
// panel's translucent background.
Item {
    id: root

    property string icon: ""
    property string title: ""
    property string subtitle: ""
    property bool checked: false
    property bool available: true
    // Right-click opens the detail page for this tile (wifi, bluetooth, ...).
    property bool hasAltAction: false

    signal triggered()
    signal altTriggered()

    implicitWidth: 170
    implicitHeight: 62
    height: implicitHeight
    opacity: root.available ? 1 : 0.45

    // 16% keeps the hue of the wallpaper accent without turning the tile into a
    // solid slab, and it is the same recipe at any wallpaper.
    readonly property color checkedBackground: Qt.rgba(Theme.accent.r, Theme.accent.g,
        Theme.accent.b, 0.16)

    Rectangle {
        id: body

        anchors.fill: parent
        radius: root.checked ? Theme.capsuleRadius + 2 : Math.min(height / 2, 24)
        color: !root.available ? Theme.surface0
            : root.checked ? root.checkedBackground
            : hoverHandler.hovered ? Theme.surface2 : Theme.surface1
        border.width: 1
        border.color: root.checked ? Qt.rgba(Theme.accent.r, Theme.accent.g,
            Theme.accent.b, 0.5) : "transparent"

        Behavior on radius {
            NumberAnimation {
                duration: Theme.animNormal
                easing.type: Easing.OutCubic
            }
        }
        Behavior on color {
            ColorAnimation { duration: Theme.animFast }
        }
        Behavior on border.color {
            ColorAnimation { duration: Theme.animFast }
        }

        Row {
            id: labelRow

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 14
            anchors.rightMargin: 12
            spacing: 10

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.icon
                font: Theme.font(16)
                color: root.checked ? Theme.accent : Theme.subtext

                Behavior on color {
                    ColorAnimation { duration: Theme.animFast }
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, labelRow.width - 26)
                spacing: 2

                Text {
                    width: parent.width
                    text: root.title
                    elide: Text.ElideRight
                    color: root.available ? Theme.foreground : Theme.subtext
                    font: Theme.font(13)
                }

                Text {
                    width: parent.width
                    text: root.subtitle
                    visible: text.length > 0
                    elide: Text.ElideRight
                    color: root.checked ? Theme.accent : Theme.subtext
                    font: Theme.barFontSmall

                    Behavior on color {
                        ColorAnimation { duration: Theme.animFast }
                    }
                }
            }
        }

        HoverHandler {
            id: hoverHandler

            enabled: root.available
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.available
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton) {
                    if (root.hasAltAction)
                        root.altTriggered();
                } else {
                    root.triggered();
                }
            }
        }
    }
}
