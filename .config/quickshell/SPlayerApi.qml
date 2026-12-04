import Quickshell
import Quickshell.Io
import QtQuick

pragma Singleton

// SPlayer over its own HTTP control API.
//
// Why not MPRIS: SPlayer's MPRIS is a stub. Verified with
// `busctl get-property ... Player Metadata` while it was *playing*: it reports
// `PlaybackStatus: Playing` but `Metadata` is an empty dictionary and `Position`
// stays 0, so a media UI driven by MPRIS shows "unknown track" with a dead
// progress bar. Its local API (port 25884, the same one SPlayer.qml/V1 used)
// does have title, artist, album, cover, currentTime and duration.
//
// Polling only runs while `enabled` (the media page sets it), because every poll
// is a curl process.
Singleton {
    id: root

    readonly property string baseUrl: "http://127.0.0.1:25884"

    property bool enabled: false

    property bool reachable: false
    property bool hasTrack: false
    property bool playing: false
    property string title: ""
    property string artist: ""
    property string album: ""
    property string cover: ""
    // Seconds, like the MPRIS interface, so Playback can treat both the same.
    property real position: 0
    property real length: 0

    // The API has no seek route (404/400 for every spelling tried), so the
    // progress bar is read-only for this source.
    readonly property bool canSeek: false

    function clear(): void {
        root.hasTrack = false;
        root.playing = false;
        root.title = "";
        root.artist = "";
        root.album = "";
        root.cover = "";
        root.position = 0;
        root.length = 0;
    }

    function apply(raw): void {
        let body = null;
        try {
            body = JSON.parse(raw);
        } catch (e) {
            root.clear();
            return;
        }
        const data = body && body.code === 200 ? body.data : null;
        if (!data || (!data.name && !data.playName)) {
            root.clear();
            return;
        }
        root.hasTrack = true;
        root.playing = !!data.playStatus;
        root.title = String(data.name || data.playName || "");
        const artists = data.artists || [];
        root.artist = artists.length > 0 ? String(artists[0].name || "")
            : String(data.artistName || "");
        root.album = String((data.album && data.album.name) || data.albumName || "");
        root.cover = String(data.cover || (data.album && data.album.cover) || "");
        root.position = (data.currentTime || 0) / 1000;
        root.length = (data.duration || 0) / 1000;
    }

    function poll(): void {
        if (!root.enabled || info.running)
            return;
        info.running = true;
    }

    function send(path): void {
        control.command = ["curl", "-sf", "-m", "1", root.baseUrl + "/api/control/" + path];
        control.running = true;
    }

    function toggle(): void {
        // Optimistic so the button flips immediately; the poll below settles the
        // real state.
        root.playing = !root.playing;
        root.send("toggle");
    }

    function next(): void {
        root.send("next");
    }

    function previous(): void {
        root.send("prev");
    }

    onEnabledChanged: {
        if (root.enabled)
            root.poll();
        else
            pollTimer.stop();
    }

    Timer {
        id: pollTimer

        // Fast while playing, slow while paused (same reasoning as SPlayer.qml:
        // the idle poll only exists to notice playback starting).
        interval: root.playing ? 1000 : 4000
        repeat: true
        running: root.enabled
        triggeredOnStart: true
        onTriggered: root.poll()
    }

    Timer {
        id: settleTimer

        interval: 250
        onTriggered: root.poll()
    }

    Process {
        id: info

        command: ["curl", "-sf", "-m", "1", root.baseUrl + "/api/control/song-info"]
        stdout: StdioCollector {
            id: infoOutput
            waitForEnd: true
            onStreamFinished: root.apply(infoOutput.text)
        }
        onExited: (code) => {
            root.reachable = code === 0;
            if (code !== 0)
                root.clear();
        }
    }

    Process {
        id: control

        command: ["true"]
        onExited: settleTimer.restart()
    }
}
