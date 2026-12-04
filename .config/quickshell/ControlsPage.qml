import Quickshell
import Quickshell.Networking
import Quickshell.Services.Pipewire
import QtQuick

// Control page: the two things you adjust constantly (brightness, volume), the
// six things you switch, and the transport for whatever is playing.
//
// Volume and microphone read the Pipewire nodes directly, with a
// PwObjectTracker: without the tracker the node's properties are a one-shot
// snapshot and the sliders freeze after the first change (same reason as
// PulseAudio.qml).
Item {
    id: root

    readonly property int preferredWidth: 420
    // Content: 60 (sliders) + 202 (3 tile rows) + 10 spacing = 272, plus
    // 2 * panelPad and the tab bar with its spacing. Playback lives on its own
    // page now, so this one stays a control panel.
    readonly property int preferredHeight: 340

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    readonly property bool muted: root.sink !== null && root.sink.audio !== null
        ? root.sink.audio.muted : false
    readonly property real volume: root.sink !== null && root.sink.audio !== null
        ? root.sink.audio.volume : 0
    readonly property bool micMuted: root.source !== null && root.source.audio !== null
        ? root.source.audio.muted : false

    readonly property var adapter: Bt.adapter
    readonly property bool bluetoothAvailable: Bt.available
    readonly property bool bluetoothOn: Bt.enabled
    readonly property var connectedDevice: Bt.connectedDevice

    readonly property var trackedNodes: {
        const nodes = [];
        if (root.sink !== null)
            nodes.push(root.sink);
        if (root.source !== null)
            nodes.push(root.source);
        return nodes;
    }

    function openTab(name): void {
        Popups.setClockTab(name);
    }

    PwObjectTracker {
        objects: root.trackedNodes
    }

    Column {
        anchors.fill: parent
        spacing: 10

        Column {
            width: parent.width
            spacing: 4

            PanelSlider {
                width: parent.width
                icon: Theme.iconBrightness
                value: Brightness.percent / 100
                valueText: Brightness.percent + "%"
                onMoved: (value) => Brightness.setPercent(value * 100)
            }

            PanelSlider {
                width: parent.width
                icon: root.muted ? Theme.iconVolumeMute : Theme.iconVolume
                value: root.muted ? 0 : root.volume
                valueText: root.muted ? "静音" : Math.round(root.volume * 100) + "%"
                enabled: root.sink !== null
                onMoved: (value) => {
                    if (root.sink === null || root.sink.audio === null)
                        return;
                    // Dragging a muted sink means "unmute and set this level".
                    if (root.sink.audio.muted)
                        root.sink.audio.muted = false;
                    root.sink.audio.volume = value;
                }
            }
        }

        Column {
            width: parent.width
            spacing: 8

            Row {
                width: parent.width
                spacing: 8

                PanelTile {
                    width: (parent.width - parent.spacing) / 2
                    icon: Theme.iconWifi
                    title: "Wi-Fi"
                    subtitle: !Net.wifiAvailable ? "没有 Wi-Fi 设备"
                        : !Net.wifiEnabled ? "关"
                        : Net.activeWifi !== null ? String(Net.activeWifi.name || "") : "未连接"
                    checked: Net.wifiEnabled
                    available: Net.wifiAvailable
                    hasAltAction: true
                    onTriggered: Networking.wifiEnabled = !Networking.wifiEnabled
                    onAltTriggered: root.openTab("network")
                }

                PanelTile {
                    width: (parent.width - parent.spacing) / 2
                    icon: root.connectedDevice !== null ? Theme.iconBluetooth : Theme.iconBluetooth
                    title: "蓝牙"
                    subtitle: !root.bluetoothAvailable ? "不可用"
                        : !root.bluetoothOn ? "关"
                        : root.connectedDevice !== null
                            ? (root.connectedDevice.name || "已连接") : "已开启"
                    checked: root.bluetoothOn
                    available: root.bluetoothAvailable
                    hasAltAction: true
                    onTriggered: {
                        if (root.bluetoothAvailable)
                            root.adapter.enabled = !root.adapter.enabled;
                    }
                    onAltTriggered: root.openTab("network")
                }
            }

            Row {
                width: parent.width
                spacing: 8

                PanelTile {
                    width: (parent.width - parent.spacing) / 2
                    icon: Theme.iconDnd
                    title: "免打扰"
                    subtitle: Mako.dnd ? "开" : "关"
                    checked: Mako.dnd
                    onTriggered: Mako.toggleDnd()
                }

                PanelTile {
                    width: (parent.width - parent.spacing) / 2
                    icon: Theme.iconNight
                    title: "夜灯"
                    subtitle: NightLight.label
                    checked: NightLight.enabled
                    available: NightLight.available
                    hasAltAction: NightLight.available
                    onTriggered: NightLight.toggle()
                    onAltTriggered: NightLight.cycle()
                }
            }

            Row {
                width: parent.width
                spacing: 8

                PanelTile {
                    width: (parent.width - parent.spacing) / 2
                    icon: Idle.inhibited ? Theme.iconEye : Theme.iconEyeSlash
                    title: "空闲抑制"
                    subtitle: Idle.inhibited ? "保持常亮" : "正常休眠"
                    checked: Idle.inhibited
                    onTriggered: Idle.inhibited = !Idle.inhibited
                }

                PanelTile {
                    width: (parent.width - parent.spacing) / 2
                    icon: root.micMuted ? Theme.iconMicMute : Theme.iconMic
                    title: "麦克风"
                    subtitle: root.micMuted ? "已静音" : "开"
                    checked: !root.micMuted
                    available: root.source !== null
                    onTriggered: {
                        if (root.source !== null && root.source.audio !== null)
                            root.source.audio.muted = !root.source.audio.muted;
                    }
                }
            }
        }
    }
}
