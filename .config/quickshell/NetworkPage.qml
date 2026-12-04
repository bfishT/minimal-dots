import QtQuick

// Network page: what the machine is actually connected through, then the two
// radios with their detail.
//
// Ethernet first on purpose: this machine is normally online over the wire, and a
// page that leads with a Wi-Fi scan list implies the opposite. Wi-Fi is collapsed
// to a single row while Ethernet is up, and its list only shows saved/connected
// networks until a scan is explicitly requested.
Item {
    id: root

    readonly property int preferredWidth: 420
    // Adaptive: two lists with wildly varying lengths. 240 is "collapsed/empty",
    // 560 is the scroll threshold; rows are fixed-height so this never
    // oscillates, and the card animates between them.
    readonly property int preferredHeight: Math.min(560, Math.max(240, column.height + 68))

    readonly property bool live: Popups.clockOpen && root.visible
    readonly property bool wiredUp: Net.wiredConnected
    readonly property var wired: Net.wired
    readonly property var wiredNetwork: root.wired !== null && root.wired !== undefined
        ? root.wired.network : null

    // Expanded state is a plain property, not a binding: the user has to be able
    // to collapse it again. It starts open only when there is no other link.
    property bool wifiExpanded: false
    property bool wifiScanning: false

    function linkSpeedText(): string {
        if (root.wired === null || root.wired === undefined)
            return "";
        const speed = root.wired.linkSpeed;
        if (!speed || speed <= 0)
            return "";
        return speed >= 1000 ? Math.round(speed / 1000 * 10) / 10 + " Gb/s" : speed + " Mb/s";
    }

    function syncExpanded(): void {
        root.wifiExpanded = !root.wiredUp;
        root.wifiScanning = false;
    }

    Component.onCompleted: root.syncExpanded()

    Connections {
        target: Net

        function onWiredConnectedChanged() {
            root.syncExpanded();
        }
    }

    // The card is clipped by the panel; this keeps a long list scrollable inside
    // its own card instead.
    Flickable {
        id: flick

        anchors.fill: parent
        contentWidth: width
        contentHeight: column.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: column

            width: flick.width
            spacing: 10

            // ---- current link ------------------------------------------------
            PanelCard {
                width: parent.width
                title: "当前链路"

                Item {
                    width: parent.width
                    height: 28

                    Text {
                        id: linkGlyph

                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: Net.connected ? Net.statusIcon : Theme.iconDisconnected
                        color: Net.connected ? Theme.accent : Theme.critical
                        font: Theme.font(13)
                    }

                    Column {
                        anchors.left: linkGlyph.right
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: {
                                if (root.wiredUp)
                                    return "有线" + (root.wiredNetwork !== null && root.wiredNetwork !== undefined
                                        ? " · " + String(root.wiredNetwork.name || "") : "");
                                if (Net.activeWifi !== null)
                                    return "无线 · " + String(Net.activeWifi.name || "");
                                return "未连接";
                            }
                            color: Theme.foreground
                            font: Theme.font(12)
                        }

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: {
                                if (root.wiredUp) {
                                    const speed = root.linkSpeedText();
                                    const wifi = Net.activeWifi !== null
                                        ? "  ·  无线 " + String(Net.activeWifi.name || "") : "";
                                    return String(root.wired.address || "")
                                        + (speed.length > 0 ? "  " + speed : "") + wifi;
                                }
                                if (Net.activeWifi !== null)
                                    return Math.round(Net.activeWifi.signalStrength || 0) + "%  "
                                        + String(Net.wifi.name || "");
                                return "";
                            }
                            color: Theme.subtext
                            font: Theme.font(10)
                        }
                    }
                }
            }

            // ---- Wi-Fi: only rendered when there is a radio at all ----------
            PanelCard {
                width: parent.width
                visible: Net.wifiAvailable

                Item {
                    id: wifiHeader

                    width: parent.width
                    height: 26

                    // Below the row on the right, so the scan control keeps its
                    // own clicks while the rest of the header toggles expansion.
                    MouseArea {
                        anchors.fill: parent
                        enabled: wifiHeader.expandable
                        acceptedButtons: Qt.LeftButton
                        cursorShape: wifiHeader.expandable ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: root.wifiExpanded = !root.wifiExpanded
                    }

                    readonly property bool expandable: root.wiredUp

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Theme.iconWifi
                            color: Net.wifiEnabled ? Theme.accent : Theme.subtext
                            font: Theme.font(13)
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "无线网络"
                            color: Theme.foreground
                            font: Theme.font(12)
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: text.length > 0
                            text: !Net.wifiEnabled ? "已关闭" : (root.wiredUp ? "有线优先" : "")
                            color: Theme.subtext
                            font: Theme.font(10)
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12

                        Text {
                            visible: wifiHeader.expandable && root.wifiExpanded
                            text: root.wifiScanning ? "停止" : "扫描"
                            color: scanMouse.containsMouse ? Theme.foreground : Theme.subtext
                            font: Theme.font(10)

                            MouseArea {
                                id: scanMouse

                                anchors.fill: parent
                                anchors.margins: -5
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.wifiScanning = !root.wifiScanning
                            }
                        }

                        Text {
                            visible: wifiHeader.expandable
                            text: Theme.iconChevronRight
                            rotation: root.wifiExpanded ? 90 : 0
                            color: Theme.subtext
                            font: Theme.font(9)
                        }
                    }
                }

                WifiList {
                    width: parent.width
                    visible: !wifiHeader.expandable || root.wifiExpanded
                    scanning: root.live && root.wifiScanning
                }
            }

            // ---- Bluetooth ---------------------------------------------------
            PanelCard {
                width: parent.width
                title: "蓝牙"

                BluetoothList {
                    width: parent.width
                    // Bluetooth discovery only while this page is displayed.
                    scanning: root.live
                }
            }
        }
    }
}
