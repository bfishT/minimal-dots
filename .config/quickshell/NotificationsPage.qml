import QtQuick

// Notification page: current notifications, then the history mako keeps.
//
// Phase one is read-only on purpose (see Mako.qml): the panel can dismiss and
// clear, but the daemon stays mako. Only the newest history entries are shown —
// the point of the page is "what did I miss", not a log viewer.
Item {
    id: root

    readonly property int preferredWidth: 420
    // Adaptive like the network page: a couple of notifications should not sit
    // in a half-empty card, and twelve should scroll. `listColumn.height` is the
    // natural height of the rows, so this does not depend on the card size.
    readonly property int preferredHeight: Math.min(470,
        Math.max(300, dndCard.height + listColumn.height + footer.height + content.spacing * 2 + 68))

    readonly property bool live: Popups.clockOpen && root.visible

    onLiveChanged: Mako.active = root.live

    readonly property var entries: {
        const rows = [];
        const liveList = Mako.live || [];
        for (let i = 0; i < liveList.length; ++i) {
            rows.push({
                id: liveList[i].id,
                app: liveList[i].app_name || "",
                summary: liveList[i].summary || "",
                body: liveList[i].body || "",
                urgency: liveList[i].urgency || "normal",
                current: true,
            });
        }
        const history = Mako.historyView || [];
        for (let i = 0; i < history.length && rows.length < 12; ++i) {
            rows.push({
                id: history[i].id,
                app: history[i].app_name || "",
                summary: history[i].summary || "",
                body: history[i].body || "",
                urgency: history[i].urgency || "normal",
                current: false,
            });
        }
        return rows;
    }

    // mako is polled every 2s while this page is open; the arrays are rebuilt
    // even when nothing changed, so the Repeater is fed from `rows`, which is only
    // replaced when the id/state list actually differs.
    readonly property string signature: {
        const list = root.entries;
        const parts = [];
        for (let i = 0; i < list.length; ++i)
            parts.push(String(list[i].id) + (list[i].current ? "n" : "h") + String(list[i].summary));
        return parts.join(",");
    }

    property var rows: []
    onSignatureChanged: root.rows = root.entries
    Component.onCompleted: root.rows = root.entries

    Column {
        id: content

        anchors.fill: parent
        spacing: 10

        PanelCard {
            id: dndCard

            width: parent.width

            Item {
                width: parent.width
                height: 28

                Text {
                    id: dndGlyph

                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: Theme.iconDnd
                    color: Mako.dnd ? Theme.accent : Theme.subtext
                    font: Theme.font(13)
                }

                Column {
                    anchors.left: dndGlyph.right
                    anchors.leftMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0

                    Text {
                        text: "免打扰"
                        color: Theme.foreground
                        font: Theme.font(12)
                    }

                    Text {
                        text: Mako.dnd ? "通知不会弹出" : "通知正常弹出"
                        color: Theme.subtext
                        font: Theme.font(10)
                    }
                }

                Rectangle {
                    id: dndSwitch

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 40
                    height: 22
                    radius: 11
                    color: Mako.dnd ? Theme.accent : Theme.surface2

                    Behavior on color {
                        ColorAnimation { duration: Theme.animFast }
                    }

                    Rectangle {
                        width: 16
                        height: 16
                        radius: 8
                        y: 3
                        x: Mako.dnd ? parent.width - width - 3 : 3
                        color: Theme.background

                        Behavior on x {
                            NumberAnimation {
                                duration: Theme.animFast
                                easing.type: Easing.OutCubic
                            }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Mako.toggleDnd()
                }
            }
        }

        Flickable {
            id: flick

            width: parent.width
            height: Math.max(0, content.height - dndCard.height - footer.height - content.spacing * 2)
            contentWidth: width
            contentHeight: listColumn.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: listColumn

                width: flick.width
                spacing: 2

                Text {
                    width: parent.width
                    visible: root.rows.length === 0
                    text: "没有通知"
                    color: Theme.subtext
                    font: Theme.barFontSmall
                }

                Repeater {
                    model: root.rows

                    Item {
                        id: entry

                        required property var modelData

                        readonly property bool hovered: entryHandler.hovered

                        width: listColumn.width
                        height: Math.max(40, textColumn.height + 12)

                        Rectangle {
                            anchors.fill: parent
                            radius: 8
                            color: entry.hovered ? Theme.surface0 : "transparent"

                            Behavior on color {
                                ColorAnimation { duration: Theme.animFast }
                            }
                        }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.topMargin: 10
                            width: 2
                            height: parent.height - 20
                            radius: 1
                            color: entry.modelData.urgency === "critical" ? Theme.critical
                                : entry.modelData.current ? Theme.accent : Theme.surface2
                        }

                        Column {
                            id: textColumn

                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.right: dismissButton.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1

                            Text {
                                width: parent.width
                                text: entry.modelData.app.length > 0
                                    ? entry.modelData.app + " · " + entry.modelData.summary
                                    : entry.modelData.summary
                                elide: Text.ElideRight
                                color: entry.modelData.current ? Theme.foreground : Theme.subtext
                                font: Theme.font(12)
                            }

                            Text {
                                width: parent.width
                                visible: text.length > 0
                                text: entry.modelData.body
                                elide: Text.ElideRight
                                color: Theme.subtext
                                font: Theme.font(10)
                            }
                        }

                        Item {
                            id: dismissButton

                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22
                            height: 22

                            Text {
                                anchors.centerIn: parent
                                text: "✕"
                                color: dismissMouse.containsMouse ? Theme.foreground : Theme.subtext
                                font: Theme.font(10)
                            }

                            MouseArea {
                                id: dismissMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton
                                cursorShape: Qt.PointingHandCursor
                                // Live entries are closed in mako; history entries
                                // can only be hidden here (no mako API for it).
                                onClicked: {
                                    if (entry.modelData.current)
                                        Mako.dismiss(entry.modelData.id);
                                    else
                                        Mako.hideHistory(entry.modelData.id);
                                }
                            }
                        }

                        HoverHandler {
                            id: entryHandler
                        }
                    }
                }
            }
        }

        Item {
            id: footer

            width: parent.width
            // Only exists while something can be dismissed; a permanently
            // reserved 22px row of nothing made the card look bottom-heavy.
            height: visible ? 22 : 0
            visible: (Mako.live || []).length > 0 || (Mako.historyView || []).length > 0

            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "全部关闭"
                color: clearMouse.containsMouse ? Theme.foreground : Theme.subtext
                font: Theme.barFontSmall
            }

            MouseArea {
                id: clearMouse

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 64
                height: 22
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Mako.dismissAll();
                    Mako.hideAllHistory();
                }
            }
        }
    }
}
