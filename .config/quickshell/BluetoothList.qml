import Quickshell
import Quickshell.Bluetooth
import QtQuick

// Bluetooth device list of the network page.
//
// Discovery is only on while this page is displayed (`scanning`): a Bluetooth
// adapter scanning continuously is a radio doing work for a list nobody is
// looking at.
//
// Pairing is the one interaction that cannot be fully driven from here: BlueZ
// runs an agent and the device may need a confirmation, so `pair()` starts the
// process and the row keeps showing `BluetoothDeviceState` until the adapter
// leaves the pairing state. A second click connects once it is paired.
Item {
    id: root

    property bool scanning: false

    // Bt owns the adapter, the device list and the refcounted discovery request
    // (two panel instances asking at once makes BlueZ answer "Operation already
    // in progress").
    readonly property var adapter: Bt.adapter
    readonly property bool available: Bt.available
    readonly property bool enabled: Bt.enabled
    readonly property var devices: Bt.devices

    // BlueZ reports every device it has ever seen, and for most of them the
    // "name" is just the address again. Showing those turns the list into a
    // wall of MACs (this machine had 20+), so they are hidden unless paired or
    // connected. Trade-off: an unnamed device cannot be paired from here until
    // BlueZ resolves its name, which it does for connectable devices within a
    // few seconds of a scan.
    function looksUnnamed(device): bool {
        const name = String(device.name || "").replace(/[\s:-]/g, "").toUpperCase();
        const address = String(device.address || "").replace(/[\s:-]/g, "").toUpperCase();
        return name.length === 0 || (address.length > 0 && name === address);
    }

    readonly property var shownDevices: root.devices.filter(device => {
        if (device.paired || device.connected)
            return true;
        return root.scanning && !root.looksUnnamed(device);
    })

    // Same identity rule as WifiList: a fresh array per evaluation would rebuild
    // every row whenever BlueZ updates a device (battery, RSSI, state).
    readonly property string signature: {
        const list = root.shownDevices;
        const parts = [];
        for (let i = 0; i < list.length; ++i) {
            parts.push(String(list[i].address || "") + (list[i].connected ? "c" : "")
                + (list[i].paired ? "p" : "")
                + (list[i].pairing ? "P" : "")
                + String(list[i].state) + String(list[i].name || ""));
        }
        return parts.join(",");
    }

    property var rows: []
    onSignatureChanged: root.rows = root.shownDevices

    implicitHeight: column.height
    height: implicitHeight

    Component.onCompleted: root.rows = root.shownDevices

    onScanningChanged: Bt.requestDiscover(root.scanning)

    // Only hand back the request this instance actually took.
    Component.onDestruction: if (root.scanning) Bt.requestDiscover(false)

    function stateText(device): string {
        if (device.connected)
            return "已连接";
        if (device.state === BluetoothDeviceState.Connecting || device.pairing)
            return "连接中…";
        if (device.state === BluetoothDeviceState.Disconnecting)
            return "断开中…";
        if (device.paired)
            return "已配对";
        return "";
    }

    function actionText(device): string {
        if (device.connected)
            return "断开";
        if (device.state === BluetoothDeviceState.Connecting || device.pairing)
            return "";
        if (device.paired)
            return "连接";
        return "配对";
    }

    function activate(device): void {
        if (device.connected) {
            device.disconnect();
            return;
        }
        if (device.paired) {
            device.connect();
            return;
        }
        device.pair();
    }

    Column {
        id: column

        width: parent.width
        spacing: 2

        Row {
            width: parent.width
            height: 22
            spacing: 8

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Theme.iconBluetooth
                color: root.enabled ? Theme.accent : Theme.subtext
                font: Theme.font(12)
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: !root.available ? "蓝牙适配器不可用"
                    : !root.enabled ? "蓝牙已关闭" : "蓝牙已开启"
                color: Theme.subtext
                font: Theme.barFontSmall
            }
        }

        Repeater {
            model: root.rows

            Item {
                id: entry

                required property var modelData

                readonly property var device: entry.modelData
                readonly property bool hovered: entryHandler.hovered

                width: column.width
                height: 36

                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: -6
                    anchors.rightMargin: -6
                    radius: 8
                    color: entry.hovered ? Theme.surface1 : "transparent"

                    Behavior on color {
                        ColorAnimation { duration: Theme.animFast }
                    }
                }

                Text {
                    id: glyph

                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: 18
                    text: Theme.iconBluetooth
                    color: entry.device.connected ? Theme.accent : Theme.subtext
                    font: Theme.font(13)
                }

                Column {
                    anchors.left: glyph.right
                    anchors.leftMargin: 8
                    anchors.right: actionLabel.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1

                    Text {
                        width: parent.width
                        text: String(entry.device.name || entry.device.address || "")
                        elide: Text.ElideRight
                        color: Theme.foreground
                        font: Theme.font(12)
                    }

                    Text {
                        width: parent.width
                        visible: text.length > 0
                        text: {
                            const state = root.stateText(entry.device);
                            if (entry.device.connected && entry.device.batteryAvailable)
                                return state + " · " + Math.round(entry.device.battery * 100) + "%";
                            return state;
                        }
                        color: entry.device.connected ? Theme.accent : Theme.subtext
                        font: Theme.font(10)
                    }
                }

                Text {
                    id: actionLabel

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.actionText(entry.device)
                    color: Theme.subtext
                    font: Theme.font(10)
                }

                HoverHandler {
                    id: entryHandler
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (mouse) => {
                        // Right-click forgets a paired device: the only
                        // destructive action in the list, so it is not on the
                        // left button next to "connect".
                        if (mouse.button === Qt.RightButton) {
                            if (entry.device.paired)
                                entry.device.forget();
                            return;
                        }
                        root.activate(entry.device);
                    }
                }
            }
        }

        Text {
            width: parent.width
            visible: root.enabled && root.rows.length === 0
            text: root.scanning ? "正在扫描…" : "没有已配对的设备"
            color: Theme.subtext
            font: Theme.barFontSmall
        }
    }
}
