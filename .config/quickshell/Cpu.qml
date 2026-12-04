import Quickshell.Io
import QtQuick

Item {
    id: root
    property int interval: 2000
    property real usage: 0

    implicitWidth: label.implicitWidth
    implicitHeight: Theme.itemHeight

    Text {
        id: label
        anchors.verticalCenter: parent.verticalCenter
        text: Theme.iconCpu + " \u2009" + Math.round(root.usage) + "%"
        color: Theme.foreground
        font: Theme.barFont
    }

    property real lastIdle: 0
    property real lastTotal: 0

    function sample(raw) {
        if (!raw || raw.length === 0)
            return;
        // Only the first "cpu ..." aggregate line matters.
        const first = raw.trim().split("\n")[0];
        const f = first.trim().split(/\s+/).slice(1).map(Number);
        if (f.length < 5)
            return;
        const idle = f[3] + (f[4] || 0);
        const total = f.reduce((a, b) => a + b, 0);
        if (root.lastTotal > 0) {
            const dt = total - root.lastTotal;
            if (dt > 0) {
                const value = 100 * (1 - (idle - root.lastIdle) / dt);
                root.usage = Math.max(0, Math.min(100, value));
            }
        }
        root.lastIdle = idle;
        root.lastTotal = total;
    }

    // Read /proc/stat in-process instead of spawning `cat` on every tick. The
    // old Process forked once per interval for the whole session (43k children
    // a day) just to read a 3KB pseudo-file.
    FileView {
        id: statFile
        path: "/proc/stat"
        blockLoading: true
        printErrors: false
        onTextChanged: root.sample(statFile.text())
    }

    Component.onCompleted: root.sample(statFile.text())

    Timer {
        interval: root.interval
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: statFile.reload()
    }
}
