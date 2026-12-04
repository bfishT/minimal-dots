import Quickshell
import Quickshell.Wayland
import QtQuick

// Waybar idle_inhibitor: "{icon}", activated "\uf06e", deactivated "\uf070".
// The on/off state lives in the Idle singleton so every bar (one per monitor)
// stays in sync and the choice survives shell restarts.
Item {
    id: root

    // Set by the parent bar to the PanelWindow this inhibitor should apply to.
    property var targetWindow: null

    readonly property bool enabled: Idle.inhibited

    implicitWidth: label.implicitWidth
    implicitHeight: Theme.itemHeight

    IdleInhibitor {
        id: inhibitor
        enabled: root.enabled
        window: root.targetWindow
    }

    Text {
        id: label
        anchors.verticalCenter: parent.verticalCenter
        text: root.enabled ? Theme.iconEye : Theme.iconEyeSlash
        color: root.enabled ? Theme.accent : Theme.subtext
        font: Theme.barFont
    }

    MouseArea {
        anchors.fill: parent
        onClicked: Idle.inhibited = !Idle.inhibited
    }
}
