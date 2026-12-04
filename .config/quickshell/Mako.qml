import Quickshell
import Quickshell.Io
import QtQuick

pragma Singleton

// Read-only view of mako, plus its do-not-disturb switch.
//
// Deliberately not a notification server: taking over
// org.freedesktop.Notifications means reimplementing popups, stacking, timeouts,
// actions and DND, and removing mako from autostart in the same restart (two
// daemons cannot own the bus name). `makoctl list -j` / `history -j` answer the
// same question for a panel that is only open for a few seconds at a time.
//
// Every makoctl call is a process, so nothing polls unless the notifications
// page is on screen (`active`). The mode list is refreshed on startup and after
// each toggle, which is what the DND tile reads.
Singleton {
    id: root

    // Set by NotificationsPage while it is the displayed page.
    property bool active: false

    property var live: []
    property var history: []

    // History entries the user deleted from the panel. mako has no per-entry
    // history removal (`makoctl dismiss` only affects live notifications), so the
    // deletion is tracked here; entries stay hidden until the shell reloads.
    property var hiddenHistory: ({})

    readonly property var historyView: (root.history || []).filter(entry => root.hiddenHistory[String(entry.id)] !== true)
    property var modes: []
    property string lastError: ""

    readonly property bool dnd: root.modes.indexOf("do-not-disturb") >= 0

    function refreshLists(): void {
        if (!root.active)
            return;
        if (!listProcess.running)
            listProcess.running = true;
        if (!historyProcess.running)
            historyProcess.running = true;
    }

    function refreshModes(): void {
        if (!modeQuery.running)
            modeQuery.running = true;
    }

    Component.onCompleted: root.refreshModes()

    onActiveChanged: {
        if (root.active) {
            root.refreshLists();
            root.refreshModes();
        } else {
            pollTimer.stop();
        }
    }

    function toggleDnd(): void {
        modeToggle.running = true;
    }

    function hideHistory(id): void {
        const next = Object.assign({}, root.hiddenHistory);
        next[String(id)] = true;
        root.hiddenHistory = next;
    }

    function hideAllHistory(): void {
        const next = Object.assign({}, root.hiddenHistory);
        const list = root.history || [];
        for (let i = 0; i < list.length; ++i)
            next[String(list[i].id)] = true;
        root.hiddenHistory = next;
    }

    function dismiss(id): void {
        Quickshell.execDetached(["makoctl", "dismiss", "-n", String(id)]);
        settleTimer.restart();
    }

    function dismissAll(): void {
        Quickshell.execDetached(["makoctl", "dismiss", "-a"]);
        settleTimer.restart();
    }

    function parseList(raw): var {
        try {
            const parsed = JSON.parse(raw);
            return Array.isArray(parsed) ? parsed : [];
        } catch (e) {
            return [];
        }
    }

    // makoctl is fast, but 2s is enough for a panel that lives for seconds and
    // keeps the process count low while the page is open.
    Timer {
        id: pollTimer

        interval: 2000
        repeat: true
        running: root.active
        onTriggered: root.refreshLists()
    }

    // Dismissal is asynchronous; give mako a moment before re-reading.
    Timer {
        id: settleTimer

        interval: 180
        onTriggered: {
            root.refreshLists();
            root.refreshModes();
        }
    }

    Process {
        id: listProcess
        command: ["makoctl", "list", "-j"]
        stdout: StdioCollector {
            id: listOutput
            waitForEnd: true
            onStreamFinished: root.live = root.parseList(listOutput.text)
        }
    }

    Process {
        id: historyProcess
        command: ["makoctl", "history", "-j"]
        stdout: StdioCollector {
            id: historyOutput
            waitForEnd: true
            onStreamFinished: {
                // Newest first: the panel shows the last five.
                const parsed = root.parseList(historyOutput.text);
                parsed.reverse();
                root.history = parsed;
            }
        }
    }

    Process {
        id: modeQuery
        command: ["makoctl", "mode"]
        stdout: StdioCollector {
            id: modeOutput
            waitForEnd: true
            onStreamFinished: {
                root.modes = modeOutput.text.split("\n").map(line => line.trim()).filter(
                    line => line.length > 0);
            }
        }
    }

    Process {
        id: modeToggle
        command: ["makoctl", "mode", "-t", "do-not-disturb"]
        onExited: root.refreshModes()
    }
}
