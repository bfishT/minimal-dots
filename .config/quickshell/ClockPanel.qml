import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick

// Controller of the clock panel: pages, global shortcut, IPC.
//
// The centre capsule is the anchor: clicking it opens the panel *in place*,
// i.e. the card starts at the capsule's own rectangle and unfolds downward
// (ClockPanelWindow does the geometry). Everything below the tab bar is a page
// with its own preferred size, so the card grows and shrinks as pages change.
//
// `pages` is the tab bar's model and the card's fallback geometry (the width and
// height here are only used for the instant before the page instance exists;
// after that the card reads `preferredWidth`/`preferredHeight` from the page
// itself, which is what lets the network and notification pages resize with
// their content). Adding a page here is enough to widen the panel, because the
// card uses max(pageWidth, tabBar.width + padding).
Scope {
    id: scope

    readonly property var pages: [
        {
            id: "overview",
            icon: Theme.iconTabOverview,
            label: "概览",
            width: 420,
            // Page content + 2 * panelPad + tab bar + its spacing. The card is
            // sized from these, so the numbers are the page's own arithmetic
            // (see the comment in each page file), not a guess.
            height: 498,
        },
        {
            id: "controls",
            icon: Theme.iconTabControls,
            label: "控制",
            width: 420,
            height: 474,
        },
        {
            id: "network",
            icon: Theme.iconTabNetwork,
            label: "网络",
            width: 420,
            height: 540,
        },
        {
            id: "media",
            icon: Theme.iconTabMedia,
            label: "媒体",
            width: 420,
            height: 338,
        },
        {
            id: "notifications",
            icon: Theme.iconTabNotifications,
            label: "通知",
            width: 420,
            height: 470,
        },
    ]

    // Popups.clockTab is a string so the IPC call reads naturally
    // (`qs ipc call clockpanel tab network`); the index is derived, never stored
    // twice.
    readonly property int currentIndex: {
        for (let i = 0; i < scope.pages.length; ++i) {
            if (scope.pages[i].id === Popups.clockTab)
                return i;
        }
        return 0;
    }

    function selectTab(index): void {
        if (index < 0 || index >= scope.pages.length)
            return;
        Popups.setClockTab(scope.pages[index].id);
    }

    // HyprlandMonitor.name delegates to an IPC object that is null until the
    // first monitor event, so it is read through lastIpcObject (same trick as
    // WallpaperPicker).
    readonly property string focusedScreenName: {
        const monitor = Hyprland.focusedMonitor;
        if (!monitor)
            return "";
        const ipc = monitor.lastIpcObject;
        return ipc ? String(ipc.name || "") : "";
    }

    // SUPER+N: toggle on the screen that has focus, not on whichever screen was
    // clicked last.
    function toggle(): void {
        Popups.toggleClock(scope.focusedScreenName);
    }

    GlobalShortcut {
        appid: "quickshell"
        name: "clockpanel"
        description: "Toggle the clock panel"
        onPressed: scope.toggle()
    }

    IpcHandler {
        target: "clockpanel"

        // Empty screen name = every screen, which is what a CLI call wants.
        function open(): void { Popups.openClock(""); }
        function close(): void { Popups.closeClock(); }
        function toggle(): void { scope.toggle(); }
        function tab(name: string): void { Popups.setClockTab(name); }
    }

    Variants {
        model: Quickshell.screens

        ClockPanelWindow {
            pages: scope.pages
            currentIndex: scope.currentIndex
            onTabActivated: (index) => scope.selectTab(index)
        }
    }
}
