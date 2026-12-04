import QtQuick

// Slider row of the control page: glyph on the left, track in the middle, the
// value on the right.
//
// The drag value is kept in `dragValue` instead of writing `value`: `value` is
// bound to the real source (Brightness.percent, the sink's volume), and
// assigning to it from the mouse would kill that binding on the first drag.
Item {
    id: root

    property string icon: ""
    property string valueText: Math.round(root.value * 100) + "%"
    property real value: 0
    property bool enabled: true

    signal moved(real value)

    implicitHeight: 28
    height: implicitHeight

    property real dragValue: 0
    property bool dragging: false
    readonly property real shown: root.dragging ? root.dragValue : root.value

    function clamp(v): real {
        return Math.max(0, Math.min(1, v));
    }

    function apply(x): void {
        const trackWidth = track.width;
        if (trackWidth <= 0)
            return;
        root.dragValue = root.clamp(x / trackWidth);
        root.moved(root.dragValue);
    }

    Text {
        id: glyph

        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: 20
        text: root.icon
        color: root.enabled ? Theme.subtext : Theme.surface2
        font: Theme.font(14)
    }

    Text {
        id: valueLabel

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 46
        horizontalAlignment: Text.AlignRight
        text: root.valueText
        color: root.enabled ? Theme.foreground : Theme.subtext
        font: Theme.barFontSmall
    }

    Item {
        id: track

        anchors.left: glyph.right
        anchors.right: valueLabel.left
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        // Taller than the visible track: an 4px line is not a comfortable wheel
        // or drag target.
        height: 20

        Rectangle {
            id: groove

            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 4
            radius: 2
            color: Theme.surface2
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(groove.width * root.shown)
            height: 4
            radius: 2
            color: root.enabled ? Theme.accent : Theme.subtext
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(groove.width - width, Math.round(groove.width * root.shown - width / 2)))
            width: 12
            height: 12
            radius: 6
            color: Theme.foreground
            visible: root.enabled
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.enabled
            cursorShape: Qt.PointingHandCursor
            onPressed: (mouse) => {
                root.dragging = true;
                root.apply(mouse.x);
            }
            onPositionChanged: (mouse) => {
                if (pressed)
                    root.apply(mouse.x);
            }
            onReleased: root.dragging = false
            onCanceled: root.dragging = false
            onWheel: (wheel) => {
                // Same 1% step as the bar's volume wheel.
                const step = wheel.angleDelta.y > 0 ? 0.01 : -0.01;
                root.moved(root.clamp(root.shown + step));
            }
        }
    }
}
