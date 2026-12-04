import QtQuick

// Wi-Fi / Ethernet status for the bar capsule.
//
// The actual lookups (and the "what counts as connected" decision) live in
// Net.qml: the clock panel's network page reads the same singleton, so the bar
// and the panel can never disagree. This file is only the rendering.
Item {
    id: root

    // Icon-only mode for the bar capsule; the full text stays available for the
    // stats popup.
    property bool iconOnly: false

    readonly property string statusIcon: Net.statusIcon

    // waybar: format-wifi "\uf1eb  {signalStrength}%", format-ethernet "\uf0c1",
    // format-disconnected "\uf071  Disconnected"
    readonly property string text: {
        if (root.iconOnly)
            return root.statusIcon;
        if (Net.wiredConnected)
            return Theme.iconEthernet;
        if (Net.activeWifi !== null)
            return Theme.iconWifi + "  " + Math.round(Net.activeWifi.signalStrength || 0) + "%";
        return Theme.iconDisconnected + "  Disconnected";
    }

    // Longer description for the stats popup: SSID + signal when on wifi.
    readonly property string detailText: {
        if (Net.wiredConnected) {
            const wifi = Net.activeWifi !== null
                ? " · 无线 " + String(Net.activeWifi.name || "") : "";
            return "有线" + wifi;
        }
        if (Net.activeWifi !== null)
            return String(Net.activeWifi.name || "wifi") + "  "
                + Math.round(Net.activeWifi.signalStrength || 0) + "%";
        return "未连接";
    }

    // Disconnected is the only state worth pointing at.
    readonly property color statusColor: Net.connected ? Theme.subtext : Theme.critical

    implicitWidth: label.implicitWidth
    implicitHeight: Theme.itemHeight

    Text {
        id: label

        anchors.verticalCenter: parent.verticalCenter
        text: root.text
        color: root.iconOnly ? root.statusColor : Theme.foreground
        font: Theme.barFont
    }
}
