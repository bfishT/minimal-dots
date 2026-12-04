import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

pragma Singleton

// Idle handling, backed by the ext-idle-notify protocol (the same mechanism
// hypridle/swayidle use). Turns the displays off after a period of inactivity.
// Waking is the compositor's job: hyprland.lua sets misc:key_press_enables_dpms,
// so a key press relights a blanked panel, and misc:mouse_move_enables_dpms is
// off so pointer motion does not (see the resume comment below).
//
// On this laptop the NVIDIA dGPU drives the panel, so DPMS-off only drops GPU
// draw by ~2W (12W -> 10W); it is NOT a low-power state and the fan keeps
// spinning. Only the suspend stage actually powers the machine down. Enable it
// by setting suspendTimeout below.
//
// NOTE: this Hyprland (Lua config) does not accept the classic
// `hyprctl dispatch dpms off`; the dispatcher must be a Lua expression, so we
// send `hl.dsp.dpms("disable" / "enable")`.
Singleton {
    id: root

    // Seconds of inactivity before the displays are turned off. <= 0 disables.
    property int screenOffTimeout: 300

    // Seconds of inactivity before auto-locking. <= 0 disables.
    // For "lock, then screen off shortly after", set lockTimeout below
    // screenOffTimeout (e.g. lock 300 / screenOff 360).
    property int lockTimeout: 0

    // Command run for auto-lock. Matches the SUPER+U bind.
    property string lockCommand: "~/.scripts/lock-all.sh"

    // Seconds of inactivity before suspending (s2idle). <= 0 disables.
    // This is the only stage that actually powers down the dGPU and quiets
    // the fan. Set e.g. 1800 (30 min) to enable. Inhibitors are respected.
    property int suspendTimeout: 0

    // Manual "keep the screen on" override, surfaced as the eye icon in the
    // bar (IdleInhibitorBar). While true the compositor idle inhibitor is held,
    // so none of the monitors below fire. Persisted to the shell state
    // directory so the choice survives config reloads and shell restarts.
    property bool inhibited: false

    // Whether the panel is currently asleep because of us (idle or the menu's
    // "熄屏" button). Cleared as soon as the idle notification resumes; the
    // compositor does the actual waking, we only track it.
    property bool screenOff: false

    function dpms(on) {
        Quickshell.execDetached(["hyprctl", "dispatch",
            on ? 'hl.dsp.dpms("enable")' : 'hl.dsp.dpms("disable")']);
    }

    // Delay between an explicit "熄屏" request and the dpms dispatch. Such a
    // request always comes from a click or a key press, and Hyprland re-enables
    // DPMS on the matching key event (misc:key_press_enables_dpms), so asking
    // for it in the same frame makes the panel flash off and straight back on.
    property int manualOffDelay: 400

    // Blank the panel on demand (power menu button, keybind). Deferred, so the
    // input that asked for it lands first.
    function turnOffScreen() {
        manualOffTimer.restart();
    }

    Timer {
        id: manualOffTimer
        interval: root.manualOffDelay

        onTriggered: {
            root.screenOff = true;
            root.dpms(false);
        }
    }

    // Screen off on idle. The wake side belongs to the compositor: Hyprland
    // re-enables DPMS itself on the key press that ends the idle period
    // (misc:key_press_enables_dpms in hyprland.lua), so enable only the
    // bookkeeping here. Dispatching dpms("enable") from this handler would make
    // every resume a wake - including plain pointer motion - and that is what
    // used to relight the panel right after it was put to sleep.
    IdleMonitor {
        id: screenOffMonitor
        enabled: root.screenOffTimeout > 0
        timeout: root.screenOffTimeout
        respectInhibitors: true

        onIsIdleChanged: {
            if (isIdle) {
                root.screenOff = true;
                root.dpms(false);
            } else {
                root.screenOff = false;
            }
        }
    }

    // Optional auto-lock. Inhibitors (fullscreen video, games, ...) are
    // respected here too, so playback will not lock the session.
    IdleMonitor {
        id: lockMonitor
        enabled: root.lockTimeout > 0
        timeout: root.lockTimeout
        respectInhibitors: true

        onIsIdleChanged: {
            if (isIdle)
                Quickshell.execDetached(["sh", "-c", root.lockCommand]);
        }
    }

    // Optional suspend. If auto-lock is off, lock first so the session is never
    // resumed unlocked; if it already fired, hyprlock is running, just suspend.
    IdleMonitor {
        id: suspendMonitor
        enabled: root.suspendTimeout > 0
        timeout: root.suspendTimeout
        respectInhibitors: true

        onIsIdleChanged: {
            if (!isIdle)
                return;
            if (root.lockTimeout > 0)
                Quickshell.execDetached(["systemctl", "suspend"]);
            else
                Quickshell.execDetached(["sh", "-c",
                    root.lockCommand + " & sleep 0.4; systemctl suspend"]);
        }
    }

    // Backing store for `inhibited`. blockLoading makes text() a synchronous
    // read during startup; setText writes the new value on every toggle.
    FileView {
        id: inhibitState
        path: Quickshell.statePath("idle-inhibited")
        blockLoading: true
        printErrors: false
    }

    Component.onCompleted: {
        root.inhibited = inhibitState.text().trim() === "1";
    }

    onInhibitedChanged: {
        inhibitState.setText(root.inhibited ? "1" : "0");
    }
}
