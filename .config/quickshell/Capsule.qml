import QtQuick
import QtQuick.Layouts

// One floating capsule of the bar: rounded, hairline-outlined, translucent,
// with an inner top highlight. Children are laid out horizontally and are
// expected to be existing bar modules (they all expose implicitWidth).
//
// The width is animated, so a module appearing or a workspace count changing
// grows/shrinks the capsule instead of snapping.
Item {
    id: root

    default property alias content: row.data

    // Gap between the children inside this capsule.
    property real contentSpacing: Theme.itemSpacing
    property real padX: Theme.capsulePadX
    property bool hoverable: false
    property bool open: false

    // True when the whole capsule is itself a button (the clock). The overlay
    // below is a sibling of the content row rather than a RowLayout child, so it
    // can fill the capsule; putting it after the row keeps it on top, which is
    // what lets a click on the capsule win over the module's own MouseArea.
    property bool clickable: false

    signal clicked()

    readonly property bool hovered: hoverHandler.hovered

    implicitWidth: row.implicitWidth + root.padX * 2
    implicitHeight: Theme.barHeight

    Behavior on implicitWidth {
        NumberAnimation {
            duration: Theme.animNormal
            easing.type: Easing.OutCubic
        }
    }

    Rectangle {
        id: body
        anchors.fill: parent
        radius: Theme.capsuleRadius
        color: root.open || (root.hoverable && root.hovered) ? Theme.capsuleHover : Theme.barBackground
        border.width: 1
        border.color: Theme.barBorder

        Behavior on color {
            ColorAnimation {
                duration: Theme.animFast
            }
        }

        // 1px inner highlight along the top edge. This is what separates a
        // translucent capsule from the wallpaper behind it; without it the
        // shape reads as a smudge on bright wallpapers.
        Rectangle {
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
                topMargin: 1
                leftMargin: 1
                rightMargin: 1
            }
            height: 1
            radius: 1
            color: Theme.hairline
            opacity: 0.7
        }
    }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: root.contentSpacing
    }

    // HoverHandler rather than a MouseArea: it never swallows clicks, so the
    // modules' own MouseAreas (volume scroll, tray menus) keep working.
    HoverHandler {
        id: hoverHandler
    }

    // Capsule-level click target. Only the left button is claimed, so a capsule
    // whose content also has a MouseArea (the clock) keeps its right-click
    // action.
    MouseArea {
        anchors.fill: parent
        visible: root.clickable
        enabled: root.clickable
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
