import QtQuick
import QtQuick.Layouts

// One row of the stats popup: glyph + label + value, with a thin progress bar
// underneath. Height is fixed so the popup does not jump while numbers change.
Item {
    id: root

    property string icon
    property string label
    property string value
    property real fraction: 0
    property color iconColor: Theme.accent
    property color valueColor: Theme.foreground

    implicitHeight: 34

    ColumnLayout {
        anchors.fill: parent
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: root.icon
                color: root.iconColor
                font: Theme.barFont
            }

            Text {
                text: root.label
                color: Theme.subtext
                font: Theme.barFont
            }

            Item {
                Layout.fillWidth: true
            }

            Text {
                text: root.value
                color: root.valueColor
                font: Theme.barFont
            }
        }

        // 3px track, anchored left so the fill grows from the left edge.
        Item {
            Layout.fillWidth: true
            implicitHeight: 3

            Rectangle {
                anchors.fill: parent
                radius: 1.5
                color: Theme.surface2
            }

            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, root.fraction))
                height: parent.height
                radius: 1.5
                color: Theme.accent

                Behavior on width {
                    NumberAnimation {
                        duration: Theme.animSlow
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }
    }
}
