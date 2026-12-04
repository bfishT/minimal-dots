import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

// Wallpaper picker: a horizontal filmstrip of thumbnails.
//
// Left/Right (or the wheel) move the selection and slide the strip, Enter
// applies, Escape closes. The selected thumbnail grows and lights up while the
// rest shrink back, which is what makes the strip readable at a glance — without
// it every thumbnail competes equally.
//
// Applying goes through ~/.scripts/wallpaper.sh so swww, the current_wallpaper
// symlink (hyprlock reads it) and the bar palette all move together.
//
// Thumbnails are decoded straight from the full-size files with sourceSize as a
// hint, so there is no cache directory to keep in sync. With a handful of
// wallpapers that beats maintaining generated thumbnails; at a few hundred this
// wants a pre-built cache.
Scope {
    id: scope

    // ---- layout tokens ---------------------------------------------------
    readonly property int thumbW: 224
    readonly property int thumbH: 126
    readonly property int thumbGap: 16
    readonly property int pad: 14
    readonly property int visibleCount: 5

    // Fractions of the cell size: unselected thumbnails sit back, the selected
    // one fills its cell. The gap above is wide enough that growing by 14%
    // never touches a neighbour.
    readonly property real scaleIdle: 0.84
    readonly property real scaleActive: 1.0

    readonly property int viewWidth: thumbW * visibleCount + thumbGap * (visibleCount - 1)
    readonly property int contentWidth: viewWidth + pad * 2
    readonly property int contentHeight: thumbH + pad * 2 + 30

    // ---- state -----------------------------------------------------------
    property var files: []
    property int selected: 0
    property string currentWallpaper: ""
    property string errorText: ""

    readonly property string wallpapersDir: Quickshell.env("HOME") + "/Pictures/Wallpapers"
    readonly property string applyScript: Quickshell.env("HOME") + "/.scripts/wallpaper.sh"

    readonly property string selectedName: {
        if (scope.files.length === 0)
            return scope.errorText.length > 0 ? scope.errorText : "没有找到壁纸";
        return scope.files[Math.min(scope.selected, scope.files.length - 1)].split("/").pop();
    }

    // Which monitor to appear on. HyprlandMonitor.name delegates to an IPC
    // object that is null until the first monitor event, so it is read through
    // lastIpcObject rather than directly.
    readonly property string focusedScreenName: {
        const mon = Hyprland.focusedMonitor;
        if (!mon)
            return "";
        const ipc = mon.lastIpcObject;
        const name = ipc ? ipc.name : "";
        if (name.length > 0)
            return name;
        return Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "";
    }

    function move(delta): void {
        if (scope.files.length === 0)
            return;
        scope.selected = Math.max(0, Math.min(scope.files.length - 1, scope.selected + delta));
    }

    function apply(): void {
        if (scope.files.length === 0)
            return;
        Quickshell.execDetached([scope.applyScript, scope.files[scope.selected], "fade"]);
        Popups.wallpapers = false;
    }

    function refresh(): void {
        if (!lister.running)
            lister.running = true;
        if (!currentQuery.running)
            currentQuery.running = true;
    }

    // Pin the picker to whichever screen had focus at the moment it opened, so
    // it does not jump to another monitor when the pointer wanders across.
    Connections {
        target: Popups

        function onWallpapersChanged() {
            if (Popups.wallpapers) {
                Popups.pickerScreen = scope.focusedScreenName;
                scope.refresh();
            }
        }
    }

    // ---- data ------------------------------------------------------------
    Process {
        id: lister
        command: [
            "sh", "-c",
            "find \"$HOME/Pictures/Wallpapers\" -maxdepth 1 -type f \\(" +
            " -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png'" +
            " -o -iname '*.webp' -o -iname '*.avif' \\) | sort"
        ]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const lines = text.split("\n").map(l => l.trim()).filter(l => l.length > 0);
                scope.files = lines;
                scope.errorText = lines.length > 0 ? "" : "在 " + scope.wallpapersDir + " 里没找到图片";
                for (let i = 0; i < lines.length; ++i) {
                    if (scope.currentWallpaper.length > 0 && lines[i] === scope.currentWallpaper) {
                        scope.selected = i;
                        break;
                    }
                }
            }
        }
    }

    // swww knows what is actually on screen; the symlink can be stale.
    Process {
        id: currentQuery
        command: ["sh", "-c", "swww query | sed -n 's/.*image: //p' | head -1"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: scope.currentWallpaper = text.trim()
        }
    }

    Component.onCompleted: scope.refresh()

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: root

            required property ShellScreen modelData

            readonly property bool shouldShow: Popups.wallpapers
                && Popups.pickerScreen === modelData.name

            screen: modelData
            anchors.left: true
            anchors.bottom: true
            implicitWidth: scope.contentWidth
            implicitHeight: scope.contentHeight
            // Centred. Anchored to the bottom because Hyprland offsets
            // top-anchored surfaces by the bar's reserved area, while the bottom
            // edge has no such offset.
            margins.left: Math.round((modelData.width - scope.contentWidth) / 2)
            margins.bottom: Math.round((modelData.height - scope.contentHeight) / 2)
            color: "transparent"
            exclusiveZone: 0
            visible: root.shouldShow

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.shouldShow ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            WlrLayershell.namespace: "quickshell:wallpapers"

            onVisibleChanged: {
                if (root.visible)
                    keyCatcher.forceActiveFocus();
            }

            // ---- keys ----------------------------------------------------
            Item {
                id: keyCatcher
                anchors.fill: parent
                focus: true

                Keys.onLeftPressed: scope.move(-1)
                Keys.onRightPressed: scope.move(1)
                Keys.onUpPressed: scope.move(-scope.visibleCount)
                Keys.onDownPressed: scope.move(scope.visibleCount)
                Keys.onReturnPressed: scope.apply()
                Keys.onEnterPressed: scope.apply()
                Keys.onEscapePressed: Popups.wallpapers = false
            }

            // ---- panel ---------------------------------------------------
            Rectangle {
                id: card
                anchors.fill: parent
                radius: Theme.capsuleRadius + 6
                // Translucent on purpose: Hyprland blurs layer surfaces in this
                // namespace (see the layer_rule in hyprland.lua), so the panel
                // reads as frosted glass over the wallpaper instead of a solid
                // slab covering it.
                color: Qt.rgba(Theme.barBackground.r, Theme.barBackground.g,
                    Theme.barBackground.b, 0.34)
                border.width: 1
                border.color: Theme.hairline

                // Enter animation: the panel fades and lifts a little instead
                // of snapping into place.
                opacity: root.visible ? 1 : 0
                scale: root.visible ? 1 : 0.97

                Behavior on opacity {
                    NumberAnimation { duration: Theme.animFast }
                }
                Behavior on scale {
                    NumberAnimation {
                        duration: Theme.animNormal
                        easing.type: Easing.OutCubic
                    }
                }

                Item {
                    id: viewport
                    clip: true
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: scope.pad
                    anchors.leftMargin: scope.pad
                    anchors.rightMargin: scope.pad
                    height: scope.thumbH

                    Row {
                        id: strip
                        spacing: scope.thumbGap
                        // Keeps the selection centred; animated so the strip
                        // slides rather than jumps.
                        x: Math.round((viewport.width - scope.thumbW) / 2
                            - scope.selected * (scope.thumbW + scope.thumbGap))

                        Behavior on x {
                            NumberAnimation {
                                duration: 200
                                easing.type: Easing.OutCubic
                            }
                        }

                        Repeater {
                            model: scope.files

                            Item {
                                id: cell
                                required property int index
                                required property string modelData

                                readonly property bool isSelected: index === scope.selected
                                readonly property bool isCurrent: modelData === scope.currentWallpaper
                                // Only decode thumbnails near the selection, and only
                                // while the panel is open. A Repeater creates every
                                // cell up front, so without this every wallpaper on
                                // every monitor would hold a decoded texture for the
                                // whole session.
                                readonly property bool shouldLoad: root.visible
                                    && Math.abs(index - scope.selected) <= scope.visibleCount + 2

                                width: scope.thumbW
                                height: scope.thumbH

                                // Glow behind the selected thumbnail.
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    radius: Theme.capsuleRadius
                                    color: Theme.accent
                                    opacity: cell.isSelected ? 0.22 : 0
                                    visible: opacity > 0

                                    Behavior on opacity {
                                        NumberAnimation { duration: 180 }
                                    }
                                }

                                Rectangle {
                                    id: frame
                                    anchors.fill: parent
                                    radius: Theme.capsuleRadius - 4
                                    color: Theme.background
                                    clip: true

                                    scale: cell.isSelected ? scope.scaleActive : scope.scaleIdle
                                    opacity: cell.isSelected ? 1.0 : 0.55
                                    // Slight lift so the selected one reads as
                                    // "in front" rather than just bigger.
                                    y: cell.isSelected ? -2 : 0

                                    Behavior on scale {
                                        NumberAnimation {
                                            duration: 220
                                            easing.type: Easing.OutCubic
                                        }
                                    }
                                    Behavior on opacity {
                                        NumberAnimation { duration: 180 }
                                    }
                                    Behavior on y {
                                        NumberAnimation {
                                            duration: 220
                                            easing.type: Easing.OutCubic
                                        }
                                    }

                                    Image {
                                        anchors.fill: parent
                                        source: cell.shouldLoad ? "file://" + cell.modelData : ""
                                        sourceSize.width: scope.thumbW * 2
                                        sourceSize.height: scope.thumbH * 2
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                    }
                                }

                                // Selection ring lives outside the clipped
                                // image so it can hug the scaled frame.
                                Rectangle {
                                    anchors.fill: frame
                                    radius: Theme.capsuleRadius - 4
                                    color: "transparent"
                                    border.width: cell.isSelected ? 2 : 1
                                    border.color: cell.isSelected ? Theme.accent : Theme.barBorder
                                    scale: frame.scale
                                    y: frame.y

                                    Behavior on scale {
                                        NumberAnimation {
                                            duration: 220
                                            easing.type: Easing.OutCubic
                                        }
                                    }
                                    Behavior on y {
                                        NumberAnimation {
                                            duration: 220
                                            easing.type: Easing.OutCubic
                                        }
                                    }
                                }

                                // Marker for the wallpaper currently on screen.
                                Rectangle {
                                    visible: cell.isCurrent
                                    width: 6
                                    height: 6
                                    radius: 3
                                    color: Theme.accent
                                    anchors.horizontalCenter: frame.horizontalCenter
                                    anchors.bottom: frame.bottom
                                    anchors.bottomMargin: 6
                                    z: 2
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        if (cell.isSelected)
                                            scope.apply();
                                        else
                                            scope.selected = cell.index;
                                    }
                                    onDoubleClicked: scope.apply()
                                    onWheel: (wheel) => {
                                        scope.move(wheel.angleDelta.y > 0 ? -1 : 1);
                                    }
                                }
                            }
                        }
                    }
                }

                // Hint pill: with the panel now translucent the text needs its
                // own backdrop to stay readable on a bright wallpaper.
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    width: footer.implicitWidth + 26
                    height: footer.implicitHeight + 8
                    radius: height / 2
                    color: Qt.rgba(0, 0, 0, 0.42)

                    Text {
                        id: footer

                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, card.width - 60)
                        elide: Text.ElideMiddle
                        horizontalAlignment: Text.AlignHCenter
                        text: scope.files.length > 0
                            ? scope.selectedName + "   " + (scope.selected + 1) + "/" + scope.files.length
                              + "   ← → 选择 · Enter 应用 · Esc 关闭"
                            : scope.selectedName
                        color: scope.files.length > 0 ? Theme.foreground : Theme.critical
                        font: Theme.barFontSmall
                    }
                }
            }

            // Close when clicking outside the panel.
            HyprlandFocusGrab {
                active: root.visible
                windows: [root]
                onCleared: Popups.wallpapers = false
            }
        }
    }
}
