import QtQuick

// First page of the clock panel: the one you get when you click the clock.
//
// Time and calendar own the top half (that is what the click was about), the
// three system readings sit at the bottom as thin bars. The readings reuse the
// bar's own Cpu/Memory/Battery items (instantiated invisibly) instead of
// duplicating the /proc and UPower parsing, and reuse the bar clock's tick
// instead of starting a second one-second timer.
Item {
    id: root

    // Read by ClockPanelWindow: the card sizes itself from these.
    readonly property int preferredWidth: 420
    // Content: 46 (clock row) + 12 + 254 (calendar card) + 12 + 106 (readings
    // card) = 430, plus 2 * panelPad (28) and the tab bar with its spacing (40).
    readonly property int preferredHeight: 498

    // The bar clock owns the only 1s timer in the shell; binding to its `now`
    // keeps the panel in lockstep with the capsule instead of drifting.
    Clock {
        id: clockSource

        visible: false
    }

    readonly property var weekdayNames: ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    readonly property string dateText: (clockSource.now.getMonth() + 1) + "月"
        + clockSource.now.getDate() + "日 " + root.weekdayNames[clockSource.now.getDay()]

    Column {
        anchors.fill: parent
        spacing: 12

        Item {
            id: header

            width: parent.width
            height: 46

            Text {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                text: Qt.formatTime(clockSource.now, "HH:mm")
                color: Theme.foreground
                font: Theme.font(34, { weight: Font.Medium })
            }

            Text {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 6
                text: root.dateText
                color: Theme.subtext
                font: Theme.font(12)
            }
        }

        PanelCard {
            width: parent.width

            CalendarGrid {
                width: parent.width
            }
        }

        PanelCard {
            width: parent.width

            MiniBar {
                width: parent.width
                icon: Theme.iconCpu
                label: "CPU"
                value: Math.round(cpu.usage) + "%"
                fraction: cpu.usage / 100
            }

            MiniBar {
                width: parent.width
                icon: Theme.iconMemory
                label: "MEM"
                value: memory.usedGb.toFixed(1) + " / " + memory.totalGb.toFixed(0) + " GB"
                fraction: memory.fraction
            }

            MiniBar {
                width: parent.width
                icon: battery.icon()
                label: "BAT"
                value: battery.hasBattery ? Math.round(battery.percent) + "%"
                    + (battery.charging ? " 充电中" : "") : "无电池"
                fraction: battery.hasBattery ? battery.percent / 100 : 0
                // Same accent as the two rows above. battery.fg turns white when
                // charging, which read as a divider line at the card's edge.
                barColor: battery.hasBattery && battery.percent <= 15 ? Theme.critical
                    : battery.hasBattery && battery.percent <= 30 ? Theme.warning : Theme.accent
            }
        }
    }

    // Invisible value sources, same trick as StatsPopup: one implementation of
    // each reading in the whole shell.
    Cpu {
        id: cpu

        visible: false
    }

    Memory {
        id: memory

        visible: false
    }

    Battery {
        id: battery

        visible: false
    }
}
