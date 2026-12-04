import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Session / power overlay, shown on the focused monitor.
//
// Triggered by the Hyprland global shortcut "quickshell:power", which
// hyprland.lua binds to ALT+Escape:
//     hl.bind("ALT + Escape", hl.dsp.global("quickshell:power"))
//
// Keys: Left/Right (and Up/Down) move the highlight between buttons, Enter or
// Space runs the highlighted one, Escape closes. The mouse drives the same
// highlight, so there is only ever one button lit.
//
// Can also be driven from a terminal:
//     qs ipc call power toggle
Scope {
    id: menu

    property bool shown: false

    // ---- 尺寸调节：改这几个值即可 ----
    property int buttonWidth: 120           // 单个按钮宽
    property int buttonHeight: 120          // 单个按钮高
    property int buttonSpacing: 25         // 按钮之间的间距
    property int cardPadding: 25           // 卡片内边距（每边）
    property int iconSize: 40              // 图标字号
    property int labelSize: Theme.fontSize // 文字字号
    property int iconLabelSpacing: 8       // 图标与文字间距

    // Highlighted button, -1 = none. Shared by the mouse (hover) and the
    // keyboard, so the two can never disagree about what Enter will run.
    property int selected: -1

    onShownChanged: menu.selected = -1

    function toggle() {
        menu.shown = !menu.shown;
    }

    function close() {
        menu.shown = false;
    }

    // Detach the action and hide the menu first, so the UI feels instant.
    function run(argv) {
        menu.close();
        Quickshell.execDetached(argv);
    }

    // With nothing selected, Right/Down land on the first button and Left/Up on
    // the last, so the first key press always puts the highlight somewhere.
    function moveSelection(delta) {
        const count = menu.items.length;
        if (count === 0)
            return;
        const from = menu.selected < 0 ? (delta > 0 ? -1 : 0) : menu.selected;
        menu.selected = (((from + delta) % count) + count) % count;
    }

    function activateSelected() {
        if (menu.selected < 0 || menu.selected >= menu.items.length)
            return;
        menu.items[menu.selected].action();
    }

    GlobalShortcut {
        appid: "quickshell"
        name: "power"
        description: "Toggle power menu"
        onPressed: menu.toggle()
    }

    IpcHandler {
        target: "power"

        function toggle(): void { menu.toggle(); }
        function open(): void { menu.shown = true; }
        function close(): void { menu.shown = false; }
    }

    readonly property var items: [
        {
            icon: "\uf023", label: "锁屏",
            action: () => menu.run(["sh", "-c", "~/.scripts/lock-all.sh"]),
        },
        {
            icon: "\uf186", label: "熄屏",
            // Idle.turnOffScreen() hides the menu first and only blanks the panel
            // a moment later, so the click/key release (and the overlay going
            // away) cannot be mistaken for a wake-up and undo it.
            action: () => {
                menu.close();
                Idle.turnOffScreen();
            },
        },
        {
            icon: "\uf021", label: "重启",
            action: () => menu.run(["systemctl", "reboot"]),
        },
        {
            icon: "\uf011", label: "关机",
            action: () => menu.run(["systemctl", "poweroff"]),
        },
        {
            icon: "\uf08b", label: "注销",
            action: () => menu.run(["hyprctl", "dispatch", "hl.dsp.exit()"]),
        },
    ]

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win

            required property ShellScreen modelData

            readonly property bool onFocusedMonitor:
                Hyprland.focusedMonitor !== null
                && Hyprland.focusedMonitor.name === modelData.name

            screen: modelData
            visible: menu.shown && onFocusedMonitor
            color: "transparent"

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusiveZone: 0

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell:power"
            WlrLayershell.keyboardFocus:
                visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            // Dim backdrop; click outside the card to dismiss, Escape too.
            Rectangle {
                id: backdrop

                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.45)
                focus: true
                Keys.onEscapePressed: menu.close()
                Keys.onLeftPressed: menu.moveSelection(-1)
                Keys.onRightPressed: menu.moveSelection(1)
                Keys.onUpPressed: menu.moveSelection(-1)
                Keys.onDownPressed: menu.moveSelection(1)
                Keys.onReturnPressed: menu.activateSelected()
                Keys.onEnterPressed: menu.activateSelected()
                Keys.onSpacePressed: menu.activateSelected()

                MouseArea {
                    anchors.fill: parent
                    onClicked: menu.close()
                }
            }

            // The backdrop holds the keyboard, so claim it explicitly once the
            // surface is mapped (same as WallpaperPicker).
            onVisibleChanged: {
                if (visible)
                    backdrop.forceActiveFocus();
            }

            Rectangle {
                id: card
                anchors.centerIn: parent
                width: row.implicitWidth + menu.cardPadding * 2
                height: row.implicitHeight + menu.cardPadding * 2
                radius: Theme.capsuleRadius + 6
                color: Theme.barBackground
                border.width: 6
                border.color: Theme.surface1

                RowLayout {
                    id: row
                    anchors.centerIn: parent
                    spacing: menu.buttonSpacing

                    Repeater {
                        model: menu.items

                        Rectangle {
                            id: button
                            required property int index
                            required property var modelData

                            readonly property bool highlighted: menu.selected === index

                            implicitWidth: menu.buttonWidth
                            implicitHeight: menu.buttonHeight
                            radius: Theme.capsuleRadius
                            color: button.highlighted ? Theme.surface1 : Theme.surface0
                            border.width: 1
                            border.color: button.highlighted ? Theme.accent : "transparent"

                            Column {
                                anchors.centerIn: parent
                                spacing: menu.iconLabelSpacing

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: button.modelData.icon
                                    color: button.highlighted ? Theme.accent : Theme.foreground
                                    font: Theme.font(menu.iconSize)
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: button.modelData.label
                                    color: Theme.foreground
                                    font: Theme.font(menu.labelSize)
                                }
                            }

                            HoverHandler {
                                onHoveredChanged: {
                                    if (hovered)
                                        menu.selected = button.index;
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: button.modelData.action()
                            }
                        }
                    }
                }
            }
        }
    }
}
