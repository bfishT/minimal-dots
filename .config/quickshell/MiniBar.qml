import QtQuick

// Compact reading row of the overview page: glyph, label, value, and a 2px bar.
//
// StatRow (the stats popup's row) is 34px tall with a 3px bar and a text run on
// its own line; three of those plus a calendar do not fit the panel. This is the
// same information at 22px, so the overview can show CPU/MEM/battery without
// pushing the calendar off the card.
Item {
    id: root

    property string icon: ""
    property string label: ""
    property string value: ""
    property real fraction: 0
    property color barColor: Theme.accent

    implicitHeight: 22
    height: implicitHeight

    Text {
        id: glyph

        anchors.left: parent.left
        anchors.top: parent.top
        text: root.icon
        color: Theme.subtext
        font: Theme.font(11)
    }

    Text {
        id: name

        anchors.left: glyph.right
        anchors.leftMargin: 7
        anchors.top: parent.top
        text: root.label
        color: Theme.subtext
        font: Theme.barFontSmall
    }

    Text {
        id: reading

        anchors.right: parent.right
        anchors.top: parent.top
        text: root.value
        color: Theme.foreground
        font: Theme.barFontSmall
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 2
        radius: 1
        color: Theme.surface2
    }

    Rectangle {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: Math.round(parent.width * Math.max(0, Math.min(1, root.fraction)))
        height: 2
        radius: 1
        color: root.barColor

        Behavior on width {
            NumberAnimation {
                duration: Theme.animNormal
                easing.type: Easing.OutCubic
            }
        }
    }
}
