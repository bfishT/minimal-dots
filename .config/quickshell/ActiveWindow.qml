import Quickshell
import Quickshell.Wayland
import QtQuick

// Focused window title.
//
// It exists to give the left group some content: without it the left capsule is
// just a launcher and a few dots, and the right half of the bar has nothing to
// balance against. Elided rather than hand-truncated, and capped so a long
// document title cannot push the centre clock off centre.
Item {
    id: root

    property int maxWidth: 260

    readonly property var toplevel: ToplevelManager.activeToplevel
    readonly property string label: {
        if (!root.toplevel)
            return "";
        return root.toplevel.title || root.toplevel.appId || "";
    }

    visible: root.label.length > 0
    implicitWidth: text.width
    implicitHeight: Theme.barHeight

    Text {
        id: text

        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, root.maxWidth)
        text: root.label
        elide: Text.ElideRight
        color: Theme.subtext
        font: Theme.barFontSmall
    }
}
