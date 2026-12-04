import Quickshell
import Quickshell.Io
import QtQuick

pragma Singleton

// Cross-component popup state.
//
// The bar lives inside a Variants delegate (one per monitor), while the popup
// windows are separate PanelWindows, so a singleton is the simplest way for a
// capsule click to open something on the focused screen.
Singleton {
    id: root

    // Stats popup (CPU / memory / network) under the left capsule.
    property bool stats: false
    // Which screen's bar opened it. Remembering the screen beats asking
    // Hyprland for the focused monitor: HyprlandMonitor.name delegates to an
    // IPC object that is null until the first monitor event.
    property string statsScreen: ""

    // Screens whose popup has already been dismissed. The popup is per screen
    // but `stats` is global, so a pointer timeout on one screen must not close
    // the popups on the others (which is what clearing `stats` would do).
    property var dismissedScreens: ({})

    // True while a popup should be visible on `screenName`.
    function isShowing(screenName): bool {
        if (!root.stats)
            return false;
        if (root.statsScreen !== "" && root.statsScreen !== screenName)
            return false;
        return root.dismissedScreens[screenName] !== true;
    }

    function dismiss(screenName): void {
        const next = Object.assign({}, root.dismissedScreens);
        next[screenName] = true;
        root.dismissedScreens = next;
    }

    // Every fresh open starts with nothing dismissed.
    function openStats(screenName): void {
        root.clockOpen = false;
        root.dismissedScreens = ({});
        root.statsScreen = screenName === undefined ? "" : screenName;
        root.stats = true;
    }

    function toggleStats(screenName): void {
        const name = screenName === undefined ? "" : screenName;
        // Clicking the logo while its popup is up (and not dismissed) closes;
        // otherwise it reopens, including right after an auto-dismiss.
        if (root.isShowing(name) && root.statsScreen === name) {
            root.closeAll();
            return;
        }
        root.openStats(name);
    }

    // ---- clock panel -----------------------------------------------------
    //
    // Deliberately NOT routed through `stats`/`isShowing()` above. Those
    // model a hover popup: it opens on click, survives while the pointer is on
    // the capsule or the card, and closes when the pointer leaves. The clock
    // panel is click-opened and click-outside-closed, so sharing that state
    // machine produced a panel that could not be dismissed by clicking the
    // clock again (the two hover sources disagree about what "open" means).
    property bool clockOpen: false
    // Which screen's clock capsule opened it. The panel is per screen, but the
    // open flag is global; an empty name means "every screen", which is what
    // the IPC call wants.
    property string clockScreen: ""
    property string clockTab: "overview"
    // The capsule's current width, written by the bar when it is clicked. The
    // panel starts its expand animation from exactly this rectangle, so the
    // clock text length never has to be guessed by the panel.
    property real clockStartWidth: 140

    function isClockShowing(screenName): bool {
        if (!root.clockOpen)
            return false;
        return root.clockScreen === "" || root.clockScreen === screenName;
    }

    function openClock(screenName, startWidth): void {
        if (screenName !== undefined)
            root.clockScreen = screenName;
        if (startWidth !== undefined && startWidth > 0)
            root.clockStartWidth = startWidth;
        // One modal at a time: the clock panel, the wallpaper picker and the
        // stats popup all take exclusive keyboard focus, so leaving two of them
        // up would fight over it (and the second one would sit behind the
        // first).
        root.wallpapers = false;
        root.stats = false;
        root.clockOpen = true;
    }

    function closeClock(): void {
        root.clockOpen = false;
    }

    function toggleClock(screenName, startWidth): void {
        if (root.clockOpen)
            root.closeClock();
        else
            root.openClock(screenName, startWidth);
    }

    function setClockTab(name): void {
        root.clockTab = name;
    }

    // Wallpaper picker. pickerScreen pins it to the monitor that had focus when
    // it opened, so it does not jump monitors when the pointer moves.
    property bool wallpapers: false
    property string pickerScreen: ""

    function toggleWallpapers(): void {
        // See openClock(): only one focus-grabbing overlay at a time.
        root.clockOpen = false;
        root.wallpapers = !root.wallpapers;
    }

    // Which screen's left capsule is currently hovered. The stats popup uses
    // this to stay open while the pointer is still on the logo it was opened
    // from: a hover popup must survive as long as the pointer is on either the
    // capsule or the card, and close when it leaves both.
    property string hoveredCapsule: ""

    function setCapsuleHover(screenName, on): void {
        if (on)
            root.hoveredCapsule = screenName;
        else if (root.hoveredCapsule === screenName)
            root.hoveredCapsule = "";
    }

    function closeAll(): void {
        root.stats = false;
        root.dismissedScreens = ({});
        root.wallpapers = false;
        root.clockOpen = false;
    }

    // `qs ipc call popups toggle` / `open` / `close`.
    // With no screen name the popup is shown on every screen, which is what
    // the CLI wants most of the time.
    IpcHandler {
        target: "popups"

        function toggle(): void {
            if (root.stats)
                root.closeAll();
            else
                root.openStats("");
        }
        function open(): void { root.openStats(""); }
        function close(): void { root.closeAll(); }
        function wallpapers(): void { root.toggleWallpapers(); }
        // Called by ~/.scripts/wallpaper.sh after palette.py has written the
        // new colours, so the bar retints without depending on a file watch.
        function palette(): void { Theme.reload(); }
    }
}
