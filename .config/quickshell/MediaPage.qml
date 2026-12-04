import QtQuick

// Media page: the one place where playback is more than "what is playing".
//
// It reads Playback.qml rather than the MPRIS player directly, because MPRIS
// does not push Position updates (see the comment there) — a progress bar bound
// to `player.position` sits still. Playback also owns the player selection, so a
// browser tab that starts playing later is reflected here without the page
// having to re-scan the bus.
Item {
    id: root

    readonly property int preferredWidth: 420
    // cover 132 + 12 + progress 34 + 12 + transport 44 + 12 + sources 24 = 270,
    // plus 2 * panelPad and the tab bar with its spacing.
    readonly property int preferredHeight: 338

    // While dragging, the bar follows the pointer instead of Playback.position;
    // seeking on release avoids a DBus round trip per mouse move.
    property bool dragging: false
    property real dragFraction: 0

    readonly property real shownProgress: root.dragging ? root.dragFraction : Playback.progress

    // SPlayer is polled over HTTP (its MPRIS has no metadata), so polling is tied
    // to this page being on screen rather than to the whole session.
    readonly property bool live: Popups.clockOpen && root.visible
    onLiveChanged: SPlayerApi.enabled = root.live

    function seekToFraction(fraction): void {
        Playback.seek(Math.max(0, Math.min(1, fraction)) * Playback.length);
    }

    Column {
        anchors.fill: parent
        spacing: 12

        // ---- cover + track info ------------------------------------------
        Item {
            id: header

            width: parent.width
            height: 132

            Rectangle {
                id: cover

                width: 132
                height: 132
                radius: 10
                color: Theme.surface1
                clip: true

                Image {
                    anchors.fill: parent
                    source: Playback.artUrl
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 264
                    sourceSize.height: 264
                }

                Text {
                    anchors.centerIn: parent
                    visible: Playback.artUrl.length === 0
                    text: Theme.iconMusic
                    color: Theme.subtext
                    font: Theme.font(28)
                }
            }

            Column {
                anchors.left: cover.right
                anchors.leftMargin: 14
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5

                Text {
                    width: parent.width
                    text: Playback.hasPlayer
                        ? (Playback.title.length > 0 ? Playback.title : "未知曲目")
                        : "没有正在播放的媒体"
                    elide: Text.ElideRight
                    color: Theme.foreground
                    font: Theme.font(15, { weight: Font.Medium })
                }

                Text {
                    width: parent.width
                    text: Playback.artist
                    visible: text.length > 0
                    elide: Text.ElideRight
                    color: Theme.subtext
                    font: Theme.font(12)
                }

                Text {
                    width: parent.width
                    text: Playback.album
                    visible: text.length > 0
                    elide: Text.ElideRight
                    color: Theme.subtext
                    font: Theme.font(11)
                }

                Text {
                    width: parent.width
                    text: Playback.sourceName
                    visible: text.length > 0
                    elide: Text.ElideRight
                    color: Theme.subtext
                    font: Theme.font(10)
                }
            }
        }

        // ---- progress -----------------------------------------------------
        Item {
            id: progressBlock

            width: parent.width
            height: 34

            Item {
                id: track

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 14

                readonly property real handleX: Math.max(0, Math.min(groove.width - handle.width,
                    groove.width * root.shownProgress - handle.width / 2))

                Rectangle {
                    id: groove

                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 4
                    radius: 2
                    color: Theme.surface2
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.round(groove.width * root.shownProgress)
                    height: 4
                    radius: 2
                    color: Playback.hasPlayer ? Theme.accent : Theme.surface2
                }

                Rectangle {
                    id: handle

                    anchors.verticalCenter: parent.verticalCenter
                    x: track.handleX
                    width: 10
                    height: 10
                    radius: 5
                    color: Theme.foreground
                    // SPlayer's API has no seek route: do not draw a handle that
                    // cannot be dragged.
                    visible: Playback.canSeek
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: Playback.canSeek
                    cursorShape: Qt.PointingHandCursor

                    function fractionAt(x): real {
                        return Math.max(0, Math.min(1, x / groove.width));
                    }

                    onPressed: (mouse) => {
                        root.dragging = true;
                        root.dragFraction = fractionAt(mouse.x);
                    }
                    onPositionChanged: (mouse) => {
                        if (pressed)
                            root.dragFraction = fractionAt(mouse.x);
                    }
                    onReleased: {
                        if (root.dragging)
                            root.seekToFraction(root.dragFraction);
                        root.dragging = false;
                    }
                    onCanceled: root.dragging = false
                }
            }

            Text {
                anchors.left: parent.left
                anchors.top: track.bottom
                anchors.topMargin: 2
                text: Playback.fmt(root.dragging
                    ? root.dragFraction * Playback.length : Playback.position)
                color: Theme.subtext
                font: Theme.font(10)
            }

            Text {
                anchors.right: parent.right
                anchors.top: track.bottom
                anchors.topMargin: 2
                text: Playback.fmt(Playback.length)
                color: Theme.subtext
                font: Theme.font(10)
            }
        }

        // ---- transport ----------------------------------------------------
        Item {
            width: parent.width
            height: 44

            Row {
                id: transport

                anchors.centerIn: parent
                spacing: 10

                Repeater {
                    model: [
                        {
                            glyph: Theme.iconStepBack,
                            action: "previous",
                            available: Playback.canGoPrevious,
                            accent: false,
                        },
                        {
                            glyph: Playback.playing ? Theme.iconPause : Theme.iconPlay,
                            action: "toggle",
                            available: Playback.canToggle,
                            accent: true,
                        },
                        {
                            glyph: Theme.iconStepForward,
                            action: "next",
                            available: Playback.canGoNext,
                            accent: false,
                        },
                    ]

                    Item {
                        id: button

                        required property var modelData

                        readonly property bool hovered: buttonMouse.containsMouse

                        width: button.modelData.accent ? 44 : 36
                        height: width
                        opacity: button.modelData.available ? 1 : 0.3

                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: button.modelData.accent
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                                : (button.hovered ? Theme.surface1 : "transparent")

                            Behavior on color {
                                ColorAnimation { duration: Theme.animFast }
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            text: button.modelData.glyph
                            color: button.modelData.accent ? Theme.accent : Theme.foreground
                            font: Theme.font(button.modelData.accent ? 15 : 13)
                        }

                        MouseArea {
                            id: buttonMouse

                            anchors.fill: parent
                            enabled: button.modelData.available
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (button.modelData.action === "previous")
                                    Playback.previous();
                                else if (button.modelData.action === "next")
                                    Playback.next();
                                else
                                    Playback.toggle();
                            }
                        }
                    }
                }
            }
        }

        // ---- source chooser ------------------------------------------------
        Item {
            width: parent.width
            height: 24

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                Repeater {
                    model: Playback.sources

                    Rectangle {
                        id: chip

                        required property var modelData

                        readonly property bool current: Playback.isActiveSource(chip.modelData)

                        width: Math.min(120, label.implicitWidth + 18)
                        height: 22
                        radius: 11
                        color: chip.current
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                            : (chipMouse.containsMouse ? Theme.surface1 : "transparent")
                        border.width: 1
                        border.color: chip.current
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.5)
                            : "transparent"

                        Text {
                            id: label

                            anchors.centerIn: parent
                            width: parent.width - 16
                            text: String(chip.modelData.label || "")
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                            color: chip.current ? Theme.accent : Theme.subtext
                            font: Theme.font(10)
                        }

                        MouseArea {
                            id: chipMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Playback.selectSource(chip.modelData)
                        }
                    }
                }
            }

            Item {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 70
                height: 22
                visible: Playback.canRaise

                Text {
                    anchors.centerIn: parent
                    text: "唤出播放器"
                    color: raiseMouse.containsMouse ? Theme.foreground : Theme.subtext
                    font: Theme.font(10)
                }

                MouseArea {
                    id: raiseMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Playback.raise()
                }
            }
        }
    }
}
