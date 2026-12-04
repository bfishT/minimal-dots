import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick

// Themed tray context menu, positioned under the tray icon that opened it.
//
// This used to be a PopupWindow with anchor.item/anchor.window (an xdg_popup
// on a layer-shell surface). That works on a fresh start but breaks after the
// shell hot-reloads: the popup keeps its stale parent and the compositor
// ignores the anchor rect, so the menu silently lands at 0,0 — the top-left
// corner of the screen. Two symptoms came out of it:
//
//   * grabFocus: true made Qt try to create a grabbing popup on an xdg_surface
//     that a layer surface cannot host ("Cannot attach popup ... as the popup
//     is not an xdg_surface"), which failed to the same 0,0 fallback.
//   * after any config reload, the anchor was ignored even with grabFocus off.
//
// So the menu is a plain PanelWindow in the overlay layer, positioned with
// layer margins computed from the icon's position in the bar. Same mechanism
// as StatsPopup, which has been reliable across reloads.
PanelWindow {
    id: root

    property var menuHandle: null
    // The tray icon this menu belongs to, and the bar window it lives in.
    property Item anchorItem: null
    property var anchorWindow: null
    // Screen to show on; set by Tray.qml from the bar window.
    property var targetScreen: null

    // The menu is as wide as its widest label (plus the row chrome), clamped to
    // [minMenuWidth, maxMenuWidth]. A fixed 220px looked fine for long labels
    // but left a dead band on the right of short menus like Clash's.
    property int minMenuWidth: 150
    property int maxMenuWidth: 320

    readonly property real contentWidth: (column.naturalWidth || 0)
        + 16            // row left + right margin
        + 22            // check/radio slot + its spacing
        + (column.hasIcon ? 24 : 0)   // icon slot + its spacing
        + 14            // submenu arrow slot
        + 12 + 2        // card padding (6 each side) + 1px border each side
    readonly property real menuWidth: Math.max(root.minMenuWidth,
        Math.min(root.maxMenuWidth, Math.ceil(root.contentWidth)))

    // Position of a top-anchored layer surface is Theme.layerTopBase + margins.top,
    // so Theme.popupTopMargin already puts the menu windowGap below the bar.

    readonly property real screenWidth: root.targetScreen ? root.targetScreen.width : 1920

    // Where to put the menu, in screen coordinates.
    //
    // This is computed imperatively when the menu opens, NOT as a binding.
    // The icon's position inside the bar has to come from mapToItem(), which is
    // a C++ call QML cannot track dependencies for, so `itemPos` as a binding
    // was evaluated exactly once — at construction time, before the bar had laid
    // the tray out — yielding x = 0. The menu then sat in the left corner. It
    // only ever looked correct after a config reload, where the tray happened
    // to be laid out already. Recomputing on open sidesteps the whole problem.
    function syncPosition(): void {
        if (!root.anchorItem || !root.anchorWindow)
            return;
        const p = root.anchorItem.mapToItem(root.anchorWindow.contentItem, 0, 0);
        // On a layer surface this is surface-relative (mapToGlobal does not add
        // the surface origin), so the bar's own left margin has to be added.
        const iconX = Math.round(p.x + Theme.barMargin);
        // Left-align with the icon, pulling back when it would run off the right
        // edge. Right-aligning pushes a wide menu entirely left of a tray icon
        // that sits near the screen edge, which reads as "the menu jumped left".
        root.margins.left = Math.max(0,
            Math.min(iconX, root.screenWidth - root.menuWidth - Theme.barMargin));
    }

    // Auto-dismiss so a right-click never leaves a menu parked on screen.
    // openGraceMs is the time allowed to move the pointer from the tray icon
    // into the menu (crossing the gap, which is not hovering the menu);
    // leaveGraceMs is the countdown after the pointer leaves it.
    property int openGraceMs: 2500
    property int leaveGraceMs: 900
    property bool pointerInside: false

    screen: root.targetScreen
    anchors.top: true
    anchors.left: true
    margins.top: Theme.popupTopMargin
    margins.left: 0
    implicitWidth: root.menuWidth
    implicitHeight: card.height
    color: "transparent"
    exclusiveZone: 0
    visible: false

    WlrLayershell.layer: WlrLayer.Overlay
    // Exclusive while visible, so Escape reaches the card. Navigation stays
    // mouse-only (no arrow-key selection in the tray menu); the surface is
    // short-lived and closes on Escape, a click outside or the pointer timeout,
    // so the keyboard grab does not linger.
    WlrLayershell.keyboardFocus:
        root.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell:traymenu"

    onVisibleChanged: {
        if (root.visible) {
            root.syncPosition();
            root.pointerInside = false;
            dismissTimer.interval = root.openGraceMs;
            dismissTimer.restart();
            // The card holds Escape; nothing else takes focus.
            card.forceActiveFocus();
        } else {
            dismissTimer.stop();
        }
    }

    // The DBusMenu items arrive asynchronously, so the menu can get wider after
    // it is already on screen; re-clamp so it never runs off the right edge.
    onMenuWidthChanged: {
        if (root.visible)
            root.syncPosition();
    }

    Timer {
        id: dismissTimer
        interval: root.openGraceMs
        onTriggered: {
            if (!root.pointerInside)
                root.visible = false;
        }
    }

    // Close on any interaction outside the menu.
    HyprlandFocusGrab {
        active: root.visible
        windows: [root]
        onCleared: root.visible = false
    }

    Rectangle {
        id: card

        width: root.menuWidth
        height: column.implicitHeight + 12
        radius: 12
        color: Theme.surface0
        border.width: 1
        border.color: Theme.surface1

        focus: true
        Keys.onEscapePressed: root.visible = false

        HoverHandler {
            onHoveredChanged: {
                root.pointerInside = hovered;
                if (hovered) {
                    dismissTimer.stop();
                } else {
                    dismissTimer.interval = root.leaveGraceMs;
                    dismissTimer.restart();
                }
            }
        }

        TrayMenuList {
            id: column

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 6
            handle: root.menuHandle
            onTriggered: root.visible = false
        }
    }
}
