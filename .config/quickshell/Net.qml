import Quickshell
import Quickshell.Networking
import QtQuick

pragma Singleton

// Shared networking lookups.
//
// NetworkStatus.qml (bar capsule) and NetworkPage.qml (clock panel) must never
// disagree about what "connected" means, so the three scans live here instead
// of being duplicated. Everything is DBus-event-driven; the only thing the panel
// switches on is the Wi-Fi scanner, and only while its page is visible.
Singleton {
    id: root

    readonly property var wifi: root.findWifi()
    readonly property var wired: root.findWired()
    readonly property var activeWifi: root.wifi !== null
        ? root.findActiveWifi(root.wifi.networks.values) : null

    readonly property bool wifiAvailable: root.wifi !== null && root.wifi !== undefined
    readonly property bool wifiEnabled: Networking.wifiEnabled
    readonly property bool wiredConnected: root.wired !== null && root.wired !== undefined
        && root.wired.connected
    readonly property bool connected: root.activeWifi !== null || root.wiredConnected

    // Which link the system actually routes through. NetworkManager gives a
    // wired device the lower route metric, so a connected Ethernet port wins
    // over Wi-Fi even when both are up — reporting "Wi-Fi" there is wrong, and
    // it is exactly what this machine does (default route via eno1 while Wi-Fi
    // is also associated).
    readonly property bool wiredPrimary: root.wiredConnected
    readonly property var primaryWifi: root.wiredPrimary ? null : root.activeWifi

    // SSID, "有线", or "未连接" — used by the tile subtitle and the bar.
    readonly property string activeName: {
        if (root.wiredPrimary)
            return "有线";
        if (root.activeWifi !== null)
            return String(root.activeWifi.name || "");
        return "未连接";
    }

    readonly property string statusIcon: {
        if (root.wiredPrimary)
            return Theme.iconEthernet;
        if (root.activeWifi !== null)
            return Theme.iconWifi;
        return Theme.iconDisconnected;
    }

    readonly property color statusColor: root.connected ? Theme.subtext : Theme.critical

    // ---- scanner requests -------------------------------------------------
    // One panel per screen means two list instances ask for the scanner at the
    // same time; NetworkManager counts start/stop calls, so the requests are
    // refcounted by owner and coalesced instead of being forwarded one by one.
    // A counter, not a set of owners: see Bt.qml for why object keys do not
    // work. Callers pair one +1 with one -1.
    property int scanRequests: 0

    function requestScan(on): void {
        root.scanRequests = Math.max(0, root.scanRequests + (on ? 1 : -1));
        scanTimer.restart();
    }

    function applyScan(): void {
        if (root.wifi === null || root.wifi === undefined)
            return;
        const wanted = root.scanRequests > 0;
        if (root.wifi.scannerEnabled !== wanted)
            root.wifi.scannerEnabled = wanted;
    }

    Timer {
        id: scanTimer

        interval: 80
        onTriggered: root.applyScan()
    }

    function findWifi() {
        const devices = Networking.devices.values;
        for (let i = 0; i < devices.length; ++i) {
            if (devices[i].type === DeviceType.Wifi)
                return devices[i];
        }
        return null;
    }

    function findWired() {
        const devices = Networking.devices.values;
        for (let i = 0; i < devices.length; ++i) {
            if (devices[i].type === DeviceType.Wired)
                return devices[i];
        }
        return null;
    }

    function findActiveWifi(networks) {
        for (let i = 0; i < networks.length; ++i) {
            if (networks[i].connected)
                return networks[i];
        }
        return null;
    }

    // Copy sorted for display: connected first, then saved, then strongest
    // signal. Returned as a plain array so a Repeater can consume it directly
    // and the ordering does not depend on NetworkManager's iteration order.
    function networks(): var {
        if (root.wifi === null || root.wifi === undefined)
            return [];
        const list = Array.prototype.slice.call(root.wifi.networks.values);
        list.sort((a, b) => {
            if (a.connected !== b.connected)
                return a.connected ? -1 : 1;
            if (a.known !== b.known)
                return a.known ? -1 : 1;
            return (b.signalStrength || 0) - (a.signalStrength || 0);
        });
        return list;
    }
}
