import Quickshell.Hyprland
import QtQuick

// Waybar "ext/workspaces" equivalent, but per-monitor like Hyprland itself,
// rendered as dots instead of numbered pills:
//
// - Only workspaces that exist (a window is on them, or they are the empty
//   workspace the monitor currently shows) get a dot.
// - Each monitor shows the workspaces bound to it. The laptop panel keeps
//   its persistent workspace 11; external monitors never show 11.
// - The focused workspace on this monitor is a larger accent-filled dot;
//   workspaces active on another monitor are dimmed.
//
// No numbers: at 11px on top of an arbitrary wallpaper a digit is unreadable,
// and the dot is enough to read position at a glance.
Item {
    id: root

    // Hyprland monitor this bar belongs to (from PanelWindow.screen.name).
    property string monitorName: ""

    readonly property var allWorkspaces: Hyprland.workspaces.values
    readonly property var monitor: {
        const list = Hyprland.monitors.values;
        for (let i = 0; i < list.length; ++i)
            if (list[i].name === root.monitorName)
                return list[i];
        return null;
    }

    function workspaceOnMonitor(ws) {
        if (ws === null || ws.monitor === null)
            return false;
        // Laptop panel keeps workspace 11 even when the lid is closed and
        // the panel is disabled; hide it on any other monitor regardless.
        if (ws.id === 11)
            return root.isLaptopPanel;
        return ws.monitor.name === root.monitorName;
    }

    readonly property bool isLaptopPanel: {
        const m = root.monitor;
        if (m === null || m.name === undefined)
            return false;
        // eDP-* is the conventional name for built-in panels.
        return /^eDP/.test(m.name);
    }

    // Sort by id for stable ordering.
    readonly property var visibleWorkspaces: {
        const list = [];
        for (let i = 0; i < root.allWorkspaces.length; ++i) {
            const ws = root.allWorkspaces[i];
            if (root.workspaceOnMonitor(ws))
                list.push(ws);
        }
        list.sort((a, b) => a.id - b.id);
        return list;
    }

    function focusWorkspace(id) {
        if (Hyprland.usingLua)
            Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + id + "\" })");
        else
            Hyprland.dispatch("workspace " + id);
    }

    implicitWidth: content.implicitWidth
    implicitHeight: Theme.barHeight

    Row {
        id: content
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.dotSpacing

        Repeater {
            model: root.visibleWorkspaces

            Item {
                required property var modelData
                readonly property int wsId: modelData.id
                readonly property bool isActive: modelData.focused
                readonly property bool isOtherMonitorActive: modelData.active && !modelData.focused

                width: Theme.dotSizeActive
                height: Theme.barHeight

                Rectangle {
                    id: dot
                    anchors.centerIn: parent
                    width: parent.isActive ? Theme.dotSizeActive : Theme.dotSize
                    height: width
                    radius: width / 2
                    color: parent.isActive ? Theme.accent : Theme.subtext
                    opacity: parent.isOtherMonitorActive ? 0.45 : (parent.isActive ? 1.0 : 0.55)

                    Behavior on width {
                        NumberAnimation {
                            duration: Theme.animNormal
                            easing.type: Easing.OutCubic
                        }
                    }
                    Behavior on color {
                        ColorAnimation {
                            duration: Theme.animFast
                        }
                    }
                    Behavior on opacity {
                        NumberAnimation {
                            duration: Theme.animFast
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    onClicked: root.focusWorkspace(parent.wsId)
                    // Wheel over the dots hops through workspaces, like the
                    // waybar module did.
                    onWheel: (wheel) => {
                        if (Hyprland.usingLua)
                            Hyprland.dispatch("hl.dsp.focus({ workspace = \"r" + (wheel.angleDelta.y > 0 ? "-" : "+") + "1\" })");
                        else
                            Hyprland.dispatch("workspace r" + (wheel.angleDelta.y > 0 ? "-" : "+") + "1");
                    }
                }
            }
        }
    }
}
