import Quickshell
import Quickshell.Io
import QtQuick

pragma Singleton

// Night light, backed by hyprsunset.
//
// hyprsunset is a daemon that owns the colour filter and exposes a `hyprsunset`
// keyword to hyprctl. It is started on first use rather than from autostart: an
// unused feature should not cost a process (or a warm tint) for the whole
// session.
//
// The daemon is *not* trusted to be healthy: one that outlived a Hyprland
// restart leaves its socket behind with nobody listening, and hyprctl answers
// "Couldn't connect to .../.hyprsunset.sock" (exit 3) forever. So a failed
// command restarts the daemon once and retries, and only a second failure marks
// the feature unavailable instead of leading to a permanently dead tile.
Singleton {
    id: root

    // Three presets, cycled by right-click. 6500K is neutral (= off).
    readonly property var steps: [3500, 4500, 5500]
    property int temperature: 6500
    readonly property bool enabled: root.temperature < 6500

    property bool installed: false
    property bool failed: false
    readonly property bool available: root.installed && !root.failed

    // Not part of the public state: how many times the current command has been
    // retried after a restart.
    property int attempts: 0
    property int pendingTemperature: 6500

    readonly property string label: {
        if (!root.installed)
            return "未安装";
        if (root.failed)
            return "不可用";
        return root.enabled ? root.temperature + "K" : "关";
    }

    Component.onCompleted: probe.running = true

    // `qs ipc call nightlight toggle` / `set 4500` — handy for keybinds and for
    // testing without a mouse.
    IpcHandler {
        target: "nightlight"

        function toggle(): void { root.toggle(); }
        function cycle(): void { root.cycle(); }
        function set(kelvin: int): void { root.apply(kelvin); }
        function state(): string {
            return "installed=" + root.installed + " failed=" + root.failed
                + " temp=" + root.temperature + " enabled=" + root.enabled;
        }
    }

    function toggle(): void {
        if (!root.available)
            return;
        root.apply(root.enabled ? 6500 : root.steps[1]);
    }

    function cycle(): void {
        if (!root.available)
            return;
        const index = root.steps.indexOf(root.temperature);
        root.apply(index < 0 || index + 1 >= root.steps.length
            ? root.steps[0] : root.steps[index + 1]);
    }

    function apply(kelvin): void {
        root.pendingTemperature = Math.max(1000, Math.min(6500, kelvin));
        root.attempts = 0;
        root.send(root.pendingTemperature);
    }

    function send(kelvin): void {
        sendProcess.command = ["hyprctl", "hyprsunset", "temperature", String(kelvin)];
        sendProcess.running = true;
    }

    Process {
        id: probe

        command: ["sh", "-c", "command -v hyprsunset >/dev/null 2>&1"]
        onExited: (code) => root.installed = code === 0
    }

    Process {
        id: sendProcess

        command: ["true"]
        onExited: (code) => {
            if (code === 0) {
                root.temperature = root.pendingTemperature;
                root.failed = false;
                root.attempts = 0;
                return;
            }
            if (root.attempts < 1) {
                root.attempts++;
                restartProcess.running = true;
                return;
            }
            root.failed = true;
            root.attempts = 0;
        }
    }

    Process {
        id: restartProcess

        // setsid + background so the daemon is not killed together with this
        // short-lived shell; the sleep gives it time to bind its socket.
        command: ["sh", "-c", "pkill -x hyprsunset; sleep 0.3; setsid hyprsunset >/dev/null 2>&1 & sleep 0.9"]
        onExited: root.send(root.pendingTemperature)
    }
}
