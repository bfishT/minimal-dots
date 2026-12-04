import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Detail popup under the left capsule: CPU, memory and network with the
// numbers that do not deserve permanent space in the bar.
//
// One instance per screen. Opens on the screen whose bar was clicked (or on
// every screen via `qs ipc call popups open`), and closes when the pointer
// leaves both the card and the capsule that opened it (or when the logo is
// clicked again).
PanelWindow {
    id: root

    required property ShellScreen modelData

    // An empty statsScreen means "every screen" (used by the IPC call).
    // modelData is null for the first instant of construction, and this binding
    // is evaluated before the required property is assigned.
    readonly property string screenName: root.modelData !== null ? root.modelData.name : ""
    readonly property bool shouldShow: Popups.isShowing(root.screenName)

    // `revealed` drives the enter animation. It is set one frame after the
    // surface is mapped, otherwise the animation runs while the window is
    // still being placed and gets skipped.
    property bool revealed: false

    function close(): void {
        root.revealed = false;
        // Dismiss only this screen; `stats` stays true so popups on the other
        // screens (after `qs ipc call popups open`) are unaffected.
        Popups.dismiss(root.screenName);
    }

    onShouldShowChanged: {
        if (root.shouldShow) {
            revealTimer.restart();
        } else {
            root.revealed = false;
            leaveTimer.stop();
        }
    }

    screen: root.modelData
    anchors.top: true
    anchors.left: true
    implicitWidth: 250
    implicitHeight: content.implicitHeight + 28
    // Position comes from Theme so the bar's own margins, the exclusive zone
    // and the popup gap stay in one place.
    margins.top: Theme.popupTopMargin
    // Left edge of the bar, not offset by the capsule's padding: the popup is
    // a panel and should line up with the bar itself.
    margins.left: Theme.barMargin
    color: "transparent"
    exclusiveZone: 0
    visible: root.shouldShow

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell:stats"

    // Grace period for the trip from the logo down into the card. It is also
    // the "popup was abandoned" timeout: if the pointer never enters the card
    // and never stays on the capsule, no hover event is emitted at all, so
    // without this the popup would stay on screen forever.
    property int openGraceMs: 2500
    // Grace period so slipping off the card for a moment does not close it.
    property int leaveGraceMs: 260

    // True while the pointer is still on the capsule that opened the popup, so
    // clicking the logo and reading without moving the mouse does not make the
    // popup disappear.
    readonly property bool capsuleHovered: root.screenName !== ""
        && Popups.hoveredCapsule === root.screenName

    // Single place that decides whether the popup should stay or go. Called
    // when the card's hover changes and when the capsule's hover changes.
    function recheckPointer(): void {
        if (!root.revealed)
            return;
        if (hoverHandler.hovered || root.capsuleHovered) {
            leaveTimer.stop();
        } else {
            leaveTimer.interval = root.leaveGraceMs;
            leaveTimer.restart();
        }
    }

    onCapsuleHoveredChanged: root.recheckPointer()

    Timer {
        id: revealTimer
        interval: 16
        onTriggered: {
            root.revealed = true;
            if (!hoverHandler.hovered && !root.capsuleHovered) {
                leaveTimer.interval = root.openGraceMs;
                leaveTimer.restart();
            }
        }
    }

    Timer {
        id: leaveTimer
        onTriggered: {
            if (!hoverHandler.hovered && !root.capsuleHovered)
                root.close();
        }
    }

    HoverHandler {
        id: hoverHandler
        onHoveredChanged: {
            console.log("STATS_HOVER", root.screenName, hovered);
            root.recheckPointer();
        }
    }

    Rectangle {
        id: card

        anchors.fill: parent
        radius: Theme.capsuleRadius
        color: Theme.surface0
        border.width: 1
        border.color: Theme.barBorder

        // Enter animation: small rise + fade. Cheap, and it is what makes the
        // popup feel attached to the capsule that opened it.
        opacity: root.revealed ? 1 : 0
        scale: root.revealed ? 1 : 0.96
        transformOrigin: Item.TopLeft

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.animFast
                easing.type: Easing.OutCubic
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: Theme.animNormal
                easing.type: Easing.OutCubic
            }
        }

        ColumnLayout {
            id: content

            anchors.fill: parent
            anchors.margins: 14
            spacing: 13

            // --- CPU ---
            StatRow {
                Layout.fillWidth: true
                icon: Theme.iconCpu
                label: "CPU"
                value: Math.round(cpu.usage) + "%"
                fraction: cpu.usage / 100
            }

            // --- memory ---
            StatRow {
                Layout.fillWidth: true
                icon: Theme.iconMemory
                label: "MEM"
                value: memory.usedGb.toFixed(1) + " / " + memory.totalGb.toFixed(0) + " GB"
                fraction: memory.fraction
            }

            // --- network ---
            StatRow {
                Layout.fillWidth: true
                icon: net.statusIcon
                label: "NET"
                value: net.detailText
                fraction: net.activeWifi ? (net.activeWifi.signalStrength || 0) / 100 : 0
            }
        }

        // Invisible module instances provide the values. They are tiny (a
        // couple of /proc reads every few seconds) and keep the popup from
        // duplicating any polling logic.
        Cpu {
            id: cpu
            visible: false
        }

        Memory {
            id: memory
            visible: false
        }

        NetworkStatus {
            id: net
            visible: false
            iconOnly: true
        }
    }
}
