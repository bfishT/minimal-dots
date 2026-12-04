import Quickshell
import Quickshell.Networking
import QtQuick

// Wi-Fi list of the network page.
//
// Clicking a saved network connects, clicking the connected one disconnects, and
// clicking a new one expands an inline password field: an unknown SSID cannot be
// joined without a secret, and a modal dialog for that would need its own window
// and keyboard grab inside a panel that already has one.
//
// Scanning is switched by `scanning`, which NetworkPage ties to "panel open AND
// this page displayed". NetworkManager's scanner is a radio doing work, so it is
// never left on.
Item {
    id: root

    // Scanning is opt-in: the list defaults to what the machine already knows
    // (saved + connected). A 20-entry scan result is noise when you are already
    // online over Ethernet.
    property bool scanning: false

    // Only saved/connected networks unless a scan was explicitly requested, and
    // only named ones even then (hidden/empty SSIDs cannot be picked anyway).
    readonly property var visibleNetworks: {
        const all = Net.networks();
        if (!root.scanning)
            return all.filter(network => network.connected || network.known);
        return all.filter(network => String(network.name || "").length > 0);
    }

    // Repeater models are compared by identity: handing it a fresh array on every
    // signal-strength tick destroys and recreates every row. Rebuild only when
    // the set/state changes, which is what `signature` encodes.
    readonly property string signature: {
        const list = root.visibleNetworks;
        const parts = [];
        for (let i = 0; i < list.length; ++i) {
            parts.push(String(list[i].name || "") + (list[i].connected ? "c" : "")
                + (list[i].known ? "k" : "")
                + (list[i].state === ConnectionState.Connecting ? "w" : ""));
        }
        return parts.join(",");
    }

    property var networks: []
    onSignatureChanged: root.networks = root.visibleNetworks

    property string passwordFor: ""
    property string passwordText: ""
    property string errorText: ""

    implicitHeight: column.height
    height: implicitHeight

    // Net refcounts and coalesces the request: the panel exists per screen, so
    // two of these can ask at the same time.
    onScanningChanged: Net.requestScan(root.scanning)

    // Leaving the page (or reloading the shell) must not leave the radio
    // scanning forever. Only hand back the request this instance actually took.
    Component.onDestruction: if (root.scanning) Net.requestScan(false)

    Component.onCompleted: root.networks = root.visibleNetworks

    function activate(network): void {
        root.errorText = "";
        if (network === null || network === undefined)
            return;
        if (network.connected) {
            network.disconnect();
            return;
        }
        if (network.known) {
            network.connect();
            return;
        }
        root.passwordFor = String(network.name || "");
        root.passwordText = "";
    }

    function submit(network): void {
        if (network === null || network === undefined)
            return;
        if (root.passwordText.length === 0) {
            root.errorText = "请输入密码";
            return;
        }
        network.connectWithPsk(root.passwordText);
        root.passwordFor = "";
        root.passwordText = "";
        root.errorText = "";
    }

    function statusText(network): string {
        if (network.connected)
            return "已连接";
        if (network.state === ConnectionState.Connecting)
            return "连接中…";
        if (network.known)
            return "已保存";
        if (network.security === WifiSecurityType.Open)
            return "开放网络";
        return "";
    }

    Column {
        id: column

        width: parent.width
        spacing: 2

        Text {
            width: parent.width
            visible: root.networks.length === 0
            text: !Net.wifiAvailable ? "没有 Wi-Fi 设备"
                : root.scanning ? "正在扫描…" : "没有已保存的网络"
            color: Theme.subtext
            font: Theme.barFontSmall
        }

        Repeater {
            model: root.networks

            Column {
                id: entry

                required property var modelData

                width: column.width
                spacing: 4

                readonly property var network: entry.modelData
                readonly property bool isOpen: root.passwordFor === String(entry.network.name || "")
                readonly property bool hovered: entryHandler.hovered

                Item {
                    id: row

                    width: entry.width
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
                        text: Theme.iconWifi
                        color: entry.network.connected ? Theme.accent : Theme.subtext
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
                            text: String(entry.network.name || "")
                            elide: Text.ElideRight
                            color: Theme.foreground
                            font: Theme.font(12)
                        }

                        Text {
                            width: parent.width
                            visible: text.length > 0
                            text: root.statusText(entry.network)
                            color: entry.network.connected ? Theme.accent : Theme.subtext
                            font: Theme.font(10)
                        }
                    }

                    Text {
                        id: actionLabel

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: entry.network.connected ? "断开"
                            : entry.network.state === ConnectionState.Connecting ? "" : "连接"
                        color: Theme.subtext
                        font: Theme.font(10)
                    }

                    HoverHandler {
                        id: entryHandler
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activate(entry.network)
                    }
                }

                // Inline password field for an unknown SSID.
                Item {
                    id: passwordRow

                    width: entry.width
                    height: entry.isOpen ? 34 : 0
                    visible: height > 0
                    clip: true

                    Behavior on height {
                        NumberAnimation {
                            duration: Theme.animFast
                            easing.type: Easing.OutCubic
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: Theme.surface1
                        border.width: 1
                        border.color: passwordField.activeFocus ? Theme.accent : Theme.barBorder

                        TextInput {
                            id: passwordField

                            anchors.left: parent.left
                            anchors.right: connectButton.left
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 10
                            anchors.rightMargin: 6
                            clip: true
                            echoMode: TextInput.Password
                            text: root.passwordText
                            color: Theme.foreground
                            selectionColor: Theme.accent
                            font: Theme.font(12)
                            focus: entry.isOpen
                            onTextChanged: root.passwordText = text
                            onAccepted: root.submit(entry.network)

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: passwordField.text.length === 0
                                text: "Wi-Fi 密码"
                                color: Theme.subtext
                                font: Theme.font(12)
                            }
                        }

                        Item {
                            id: connectButton

                            anchors.right: parent.right
                            anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            width: 44
                            height: 26

                            Rectangle {
                                anchors.fill: parent
                                radius: 6
                                color: connectMouse.containsMouse ? Theme.activeBg : "transparent"
                            }

                            Text {
                                anchors.centerIn: parent
                                text: "连接"
                                color: Theme.accent
                                font: Theme.font(11)
                            }

                            MouseArea {
                                id: connectMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.submit(entry.network)
                            }
                        }
                    }
                }
            }
        }

        Text {
            width: parent.width
            visible: root.errorText.length > 0
            text: root.errorText
            color: Theme.critical
            font: Theme.barFontSmall
        }
    }
}
