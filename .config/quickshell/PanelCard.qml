import QtQuick

// Grouped section inside a clock-panel page: a slightly raised surface with an
// optional heading. Pages use it instead of drawing their own rectangles so the
// four pages cannot drift apart visually.
//
// Children are expected to set their own width (`width: parent.width`): a Column
// does not stretch its children, and the alternative (ColumnLayout) would force
// every page to import the layouts module just to fill a width.
Rectangle {
    id: root

    property string title: ""

    default property alias content: body.data

    readonly property int pad: 12

    implicitHeight: column.implicitHeight + root.pad * 2
    // Columns do not stretch their children, so an implicit height alone would
    // leave the card at 0px inside a page.
    height: implicitHeight
    radius: Theme.capsuleRadius - 2
    color: Theme.surface0
    border.width: 1
    border.color: Theme.barBorder

    Column {
        id: column

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.pad
        spacing: 8

        Text {
            width: parent.width
            visible: text.length > 0
            text: root.title
            color: Theme.subtext
            font: Theme.barFontSmall
        }

        Column {
            id: body

            width: parent.width
            spacing: 8
        }
    }
}
