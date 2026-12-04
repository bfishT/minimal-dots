//@ pragma IconTheme Tela-circle-grey

import Quickshell
import Quickshell.Hyprland
import QtQuick
import QtQuick.Layouts

// Three floating capsules instead of one full-width strip:
//
//   [ logo | workspaces | network | now-playing ]   [ 12:34 周五 ]   [ tray | idle | bright | vol | batt | power ]
//
// The `//@ pragma IconTheme` line above is load-bearing: it pins the tray
// icons (fcitx5 included) to ~/.icons/Tela-circle-grey. Without it Qt falls
// back to the icon theme from qt5ct/GTK (Tela-circle-green) and the tray
// changes colour. Do not drop it while reordering this file.
//
// Why the change: a single 30px strip with eight equal-weight modules had no
// visual hierarchy — the CPU percentage sat at the same size and brightness as
// the clock, and the left half (all text) was twice as wide as the right (all
// icons). Splitting into capsules gives every group a boundary, lets the clock
// be the only large text, and moves the numbers nobody needs at a glance
// (CPU/memory) into the popup under the logo.
ShellRoot {
    id: root

    // Singletons are referenced so they stay alive for the whole shell.
    readonly property var idle: Idle
    readonly property var power: Power

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: barWindow

            required property ShellScreen modelData

            screen: modelData
            anchors.top: true
            anchors.left: true
            anchors.right: true
            implicitHeight: Theme.barHeight
            margins.top: Theme.barMargin
            margins.left: Theme.barMargin
            margins.right: Theme.barMargin
            // Computed in Theme so the visible gap to windows is a single
            // number (windowGap) instead of a side effect of the margin.
            exclusiveZone: Theme.exclusiveZone
            color: "transparent"

            // ---- left: launcher + workspaces + network + now playing ------
            Capsule {
                id: leftCapsule

                anchors.left: parent.left
                anchors.top: parent.top
                hoverable: true
                // Highlight only the capsule that actually opened the popup.
                open: Popups.isShowing(barWindow.modelData.name)
                // Lets the popup tell "pointer still on the logo" apart from
                // "pointer left the whole thing".
                onHoveredChanged: Popups.setCapsuleHover(barWindow.modelData.name, hovered)

                Text {
                    id: logo

                    text: Theme.iconLogo
                    color: Theme.accent
                    font: Theme.barFontLarge

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -6
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Popups.toggleStats(barWindow.modelData.name)
                    }
                }

                Workspaces {
                    monitorName: barWindow.modelData.name
                }

                // Network moved to the right capsule: the left side is
                // navigation and context, the right side is status.
                ActiveWindow {
                    maxWidth: 260
                }

                // Hidden (and thus zero-width) unless something is playing, so
                // the capsule grows and shrinks with the track.
                SPlayer {
                    maxChars: 24
                }
            }

            // ---- centre: clock -------------------------------------------
            Capsule {
                id: clockCapsule

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                // Hover tint + open highlight, same affordance as the logo: the
                // capsule that owns a panel says so while the panel is up.
                hoverable: true
                clickable: true
                open: Popups.clockOpen && Popups.clockScreen === barWindow.modelData.name
                // While the panel is up this capsule *is* the panel (same
                // rectangle at rest), so hide it: otherwise its clock text shows
                // through the card's translucent background.
                opacity: Popups.isClockShowing(barWindow.modelData.name) ? 0 : 1

                Behavior on opacity {
                    NumberAnimation { duration: Theme.animFast }
                }

                // The capsule width is handed to the panel: it starts its expand
                // animation from exactly this rectangle.
                onClicked: Popups.toggleClock(barWindow.modelData.name, clockCapsule.width)

                Clock {}
            }

            // ---- right: tray + system controls + session ------------------
            Capsule {
                anchors.right: parent.right
                anchors.top: parent.top

                Tray {}

                NetworkStatus {
                    iconOnly: true
                }

                PulseAudio {}

                Backlight {}

                Battery {}

                // Sits at the normal item spacing: the extra group gap made it
                // look detached from the readings and glued to the power button.
                IdleInhibitorBar {
                    targetWindow: barWindow
                }

                Text {
                    text: Theme.iconPower
                    color: Theme.foreground
                    font: Theme.font(14)

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -6
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: powerMenu.toggle()
                    }
                }
            }
        }
    }

    // Detail popup under the left capsule, one per screen. StatsPopup has a
    // required `modelData`, so it has to live inside a Variants: a bare
    // `StatsPopup {}` silently creates one window on whichever monitor happened
    // to be first and puts the popup on the wrong screen.
    Variants {
        model: Quickshell.screens

        StatsPopup {}
    }

    // Wallpaper filmstrip (SUPER+Y).
    WallpaperPicker {}

    // Clock panel, opened by clicking the centre capsule or SUPER+N. The Scope
    // registers the global shortcut and creates one window per screen.
    ClockPanel {}

    // Session menu, also bound to ALT+Escape via the "quickshell:power"
    // global shortcut.
    PowerMenu {
        id: powerMenu
    }
}
