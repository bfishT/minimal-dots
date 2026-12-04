import Quickshell.Io
import QtQuick

Item {
    id: root
    // waybar memory config: interval 30, format "\uf0c9  {used:0.2f}GB"
    property int interval: 30000
    property string current: "--"

    // Numeric form for the stats popup's progress bar.
    property real usedGb: 0
    property real totalGb: 0
    readonly property real fraction: root.totalGb > 0 ? root.usedGb / root.totalGb : 0

    implicitWidth: label.implicitWidth
    implicitHeight: Theme.itemHeight

    Text {
        id: label
        anchors.verticalCenter: parent.verticalCenter
        text: root.current
        color: Theme.foreground
        font: Theme.barFont
    }

    function sample(raw) {
        if (!raw || raw.length === 0)
            return;
        const total = raw.match(/^MemTotal:\s+(\d+) kB/m);
        const avail = raw.match(/^MemAvailable:\s+(\d+) kB/m);
        if (!total || !avail)
            return;
        const usedKb = Number(total[1]) - Number(avail[1]);
        root.usedGb = usedKb / 1048576;
        root.totalGb = Number(total[1]) / 1048576;
        root.current = Theme.iconMemory + "  " + root.usedGb.toFixed(2) + "GB";
    }

    // In-process read, same reasoning as Cpu.qml: no reason to fork `cat`.
    FileView {
        id: memFile
        path: "/proc/meminfo"
        blockLoading: true
        printErrors: false
        onTextChanged: root.sample(memFile.text())
    }

    Component.onCompleted: root.sample(memFile.text())

    Timer {
        interval: root.interval
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: memFile.reload()
    }
}
