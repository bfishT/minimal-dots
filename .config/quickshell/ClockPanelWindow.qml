import Quickshell
import Quickshell.Wayland
import QtQuick

// One clock panel window per screen.
//
// The panel *is* the clock capsule: the capsule's own rectangle grows into the
// card, with the top edge pinned to the bar's top edge (Theme.barMargin) instead
// of dropping below the bar. The capsule is therefore covered while the panel is
// open, which is why the header carries its own clock and an explicit close
// button.
//
// The window is a full-screen transparent layer that never resizes: it holds the
// click-outside catcher plus the card. Resizing a layer surface every frame to
// follow the animation tears and janks, and a card-sized surface could not both
// catch clicks outside itself and stay in place.
//
// The other performance rule lives here too: the card's *visual* rectangle
// animates, but the content container is laid out at the final size and only
// clipped. Every Text in the pages has `elide`, so re-laying them out on each
// animation frame means text shaping dozens of times per frame — that was the
// visible stutter when switching pages.
PanelWindow {
    id: win

    required property ShellScreen modelData

    // Page metadata and the requested page come from ClockPanel (the Scope),
    // because the tab bar lives in this window but the state does not.
    property var pages: []
    property int currentIndex: 0
    signal tabActivated(int index)

    readonly property string screenName: win.modelData !== null ? win.modelData.name : ""
    readonly property bool open: Popups.isClockShowing(win.screenName)

    // `open` is the request; `closing`/`revealed` are the animation state. The
    // window must stay mapped while the card shrinks back into the capsule.
    property bool closing: false
    property bool revealed: false

    function beginClose(): void {
        if (!win.visible)
            return;
        win.revealed = false;
        win.closing = true;
        closeTimer.restart();
    }

    // Size comes from the page *instance*, not from the page definition, so a
    // page can change its own height with its content (the network page does:
    // two lists, length 0..20).
    readonly property var displayedPage: host.displayedPage
    readonly property var displayedPageObject: pageArea.children.length > host.displayedIndex
        ? pageArea.children[host.displayedIndex] : null
    readonly property real pageWidth: win.displayedPageObject !== null
        ? win.displayedPageObject.preferredWidth
        : (win.displayedPage !== null ? win.displayedPage.width : 420)
    readonly property real pageHeight: win.displayedPageObject !== null
        ? win.displayedPageObject.preferredHeight
        : (win.displayedPage !== null ? win.displayedPage.height : 420)

    readonly property real maximumHeight: win.modelData !== null
        ? win.modelData.height - Theme.barMargin - 16
        : 600
    readonly property real targetHeight: Math.min(win.pageHeight, win.maximumHeight)
    // The header is part of the minimum width: tabs + clock + close button. That
    // is the "grows with the number of page buttons" rule.
    readonly property real headerWidth: tabs.implicitWidth + 10 + headerClockText.implicitWidth
        + 10 + closeButton.width
    readonly property real targetWidth: Math.max(win.pageWidth, win.headerWidth + Theme.panelPad * 2)

    screen: win.modelData
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "transparent"
    // -1 (ExclusionMode.Ignore): the surface covers the whole output instead of
    // being pushed below the bar's reserved zone.
    exclusiveZone: -1
    visible: win.open || win.closing

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus:
        win.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell:clockpanel"

    onOpenChanged: {
        if (win.open) {
            closeTimer.stop();
            win.closing = false;
            revealTimer.restart();
        } else {
            win.beginClose();
        }
    }

    Component.onCompleted: {
        // The window is constructed for every screen at startup; only the
        // screen that opened it should reveal itself.
        if (win.open) {
            win.closing = false;
            revealTimer.restart();
        }
    }

    onVisibleChanged: {
        if (win.visible)
            keyCatcher.forceActiveFocus();
    }

    // One frame after the surface is mapped: animating on the same frame the
    // surface is placed skips the animation (same reason as StatsPopup).
    Timer {
        id: revealTimer
        interval: 16
        onTriggered: {
            host.reveal();
            win.revealed = true;
        }
    }

    // Long enough for the card to finish shrinking (Theme.animFast + 40) plus
    // the content fade.
    Timer {
        id: closeTimer
        interval: Theme.animFast + 160
        onTriggered: win.closing = false
    }

    PanelPageHost {
        id: host

        pages: win.pages
        currentIndex: win.currentIndex
    }

    // Small clock for the header. Instantiating the bar clock (invisible) reuses
    // its one-second timer instead of starting another one, which is also what
    // OverviewPage does.
    Clock {
        id: headerClock

        visible: false
    }

    // Click-outside catcher. Transparent on purpose: a dimmed backdrop makes the
    // panel read as a modal dialog instead of a capsule that unfolded.
    MouseArea {
        id: backdrop

        anchors.fill: parent
        z: 0
        acceptedButtons: Qt.LeftButton
        onClicked: Popups.closeClock()
    }

    // Holds the keyboard for Esc / Ctrl+Tab / digit shortcuts. An Item without a
    // MouseArea does not swallow pointer input.
    Item {
        id: keyCatcher

        anchors.fill: parent
        z: 2
        focus: true

        Keys.onEscapePressed: Popups.closeClock()

        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Tab && (event.modifiers & Qt.ControlModifier)) {
                const count = win.pages.length;
                const step = (event.modifiers & Qt.ShiftModifier) ? -1 : 1;
                win.tabActivated(((win.currentIndex + step) % count + count) % count);
                event.accepted = true;
                return;
            }
            if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                const index = event.key - Qt.Key_1;
                if (index < win.pages.length) {
                    win.tabActivated(index);
                    event.accepted = true;
                }
            }
        }
    }

    Rectangle {
        id: card

        x: Math.round((win.width - width) / 2)
        // Top edge stays on the bar's row: the capsule unfolds in place instead
        // of a new one appearing below it.
        y: Theme.barMargin
        width: win.revealed ? win.targetWidth : Popups.clockStartWidth
        height: win.revealed ? win.targetHeight : Theme.barHeight
        radius: win.revealed ? Theme.panelRadius : Theme.capsuleRadius
        color: Theme.panelBackground
        border.width: 1
        border.color: Theme.surface1
        clip: true
        z: 1

        Behavior on width {
            NumberAnimation {
                duration: Theme.animFast + 40
                easing.type: Easing.OutCubic
            }
        }
        Behavior on height {
            NumberAnimation {
                duration: Theme.animFast + 40
                easing.type: Easing.OutCubic
            }
        }
        Behavior on radius {
            NumberAnimation {
                duration: Theme.animFast + 40
                easing.type: Easing.OutCubic
            }
        }

        // Click shield: a click on the card's own padding must not fall through
        // to the backdrop and close the panel.
        MouseArea {
            anchors.fill: parent
            z: 0
        }

        // Fixed to the final size and only clipped by the animating card. Do not
        // bind this to the card's width/height: that is what made the pages
        // re-lay out on every frame.
        Item {
            id: content

            x: Theme.panelPad
            y: Theme.panelPad
            width: win.targetWidth - 2 * Theme.panelPad
            height: win.targetHeight - 2 * Theme.panelPad
            opacity: win.revealed ? host.contentOpacity : 0
            z: 1

            Column {
                anchors.fill: parent
                spacing: 10

                Item {
                    id: headerRow

                    width: parent.width
                    height: 30

                    PanelTabs {
                        id: tabs

                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        pages: win.pages
                        currentIndex: win.currentIndex
                        interactive: win.revealed && !host.animating
                        onActivated: (index) => win.tabActivated(index)
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        // The bar clock is covered by the card, so the panel
                        // carries the time on every page — except the overview,
                        // where the page's own 34px clock is right below it.
                        Text {
                            id: headerClockText

                            anchors.verticalCenter: parent.verticalCenter
                            // opacity, not visible: a Row skips invisible
                            // children, which would slide the close button left
                            // on the overview page.
                            opacity: host.displayedIndex === 0 ? 0 : 1
                            text: Qt.formatTime(headerClock.now, "HH:mm")
                            color: Theme.subtext
                            font: Theme.font(12)
                        }

                        Item {
                            id: closeButton

                            width: 22
                            height: 22

                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: closeMouse.containsMouse ? Theme.surface1 : "transparent"

                                Behavior on color {
                                    ColorAnimation { duration: Theme.animFast }
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                text: "\uf00d"
                                color: closeMouse.containsMouse ? Theme.foreground : Theme.subtext
                                font: Theme.font(10)
                            }

                            MouseArea {
                                id: closeMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Popups.closeClock()
                            }
                        }
                    }
                }

                // Pages are siblings toggled by visibility instead of a
                // StackLayout: a StackLayout sizes *all* of its children on any
                // size change, which would undo the fixed-size content above.
                Item {
                    id: pageArea

                    width: parent.width
                    height: Math.max(0, parent.height - headerRow.height - parent.spacing)
                    clip: true

                    OverviewPage {
                        anchors.fill: parent
                        visible: host.displayedIndex === 0
                    }

                    ControlsPage {
                        anchors.fill: parent
                        visible: host.displayedIndex === 1
                    }

                    NetworkPage {
                        anchors.fill: parent
                        visible: host.displayedIndex === 2
                    }

                    MediaPage {
                        anchors.fill: parent
                        visible: host.displayedIndex === 3
                    }

                    NotificationsPage {
                        anchors.fill: parent
                        visible: host.displayedIndex === 4
                    }
                }
            }
        }
    }
}
