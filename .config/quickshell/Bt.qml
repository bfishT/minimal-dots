import Quickshell
import Quickshell.Bluetooth
import QtQuick

pragma Singleton

// Bluetooth state shared by the bar panel pages.
//
// Discovery is refcounted and debounced here because the clock panel exists once
// per screen: two list instances asking `discovering = true`/`false` at the same
// moment makes BlueZ answer "Operation already in progress" (observed), and the
// start/stop pair also lands before the adapter property has round-tripped.
// Coalescing the requests into one call per burst fixes both.
Singleton {
    id: root

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool available: root.adapter !== null && root.adapter !== undefined
    readonly property bool enabled: root.available && root.adapter.enabled

    readonly property var connectedDevice: {
        if (!root.available)
            return null;
        const list = root.adapter.devices.values;
        for (let i = 0; i < list.length; ++i) {
            if (list[i].connected)
                return list[i];
        }
        return null;
    }

    // Connected first, then paired, then whatever discovery has found so far.
    readonly property var devices: {
        if (!root.available)
            return [];
        const list = Array.prototype.slice.call(root.adapter.devices.values);
        list.sort((a, b) => {
            if (a.connected !== b.connected)
                return a.connected ? -1 : 1;
            if (a.paired !== b.paired)
                return a.paired ? -1 : 1;
            return String(a.name || "").localeCompare(String(b.name || ""));
        });
        return list;
    }

    // Counting requests rather than keeping a map keyed by the requesting item:
    // QML objects stringify to "[object Object]" when used as JS keys, so two
    // panel instances would share one key and the count would flap. Every caller
    // pairs one +1 with one -1 (on `scanning` change, plus one on destruction),
    // so the counter is exact without needing identity.
    property int discoverRequests: 0

    function requestDiscover(on): void {
        root.discoverRequests = Math.max(0, root.discoverRequests + (on ? 1 : -1));
        settleTimer.restart();
    }

    function applyDiscovery(): void {
        // A powered-off adapter answers StartDiscovery with "Resource Not Ready",
        // so never ask for discovery unless the radio is actually on.
        if (!root.available || !root.enabled)
            return;
        const wanted = root.discoverRequests > 0;
        if (root.adapter.discovering !== wanted)
            root.adapter.discovering = wanted;
    }

    onEnabledChanged: root.applyDiscovery()

    Timer {
        id: settleTimer

        interval: 80
        onTriggered: root.applyDiscovery()
    }
}
