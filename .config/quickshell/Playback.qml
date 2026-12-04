import Quickshell
import Quickshell.Services.Mpris
import QtQuick

pragma Singleton

// Playback state for the media page.
//
// Two things make this more than a thin MPRIS wrapper:
//
// 1. MPRIS only reports a new Position on `Seeked` (the spec excludes Position
//    from PropertiesChanged, and quickshell's MprisPlayer mirrors that), so a
//    progress bar bound to `player.position` sits still. The position here is
//    interpolated from a base snapshot + wall clock and re-based whenever the
//    player reports something real (seek, track change, pause).
//
// 2. SPlayer's MPRIS is a stub: `PlaybackStatus` updates but `Metadata` stays
//    empty and `Position` stays 0 even while playing (verified with busctl), so
//    it can only be driven through its own HTTP API (SPlayerApi.qml). It is
//    treated as an extra source next to the MPRIS players.
//
// The player choice is re-evaluated once a second instead of being bound once: a
// browser tab that starts playing later must take over, and the player that is
// already playing must not be stolen away mid-song by another one appearing.
Singleton {
    id: root

    // ---- MPRIS players ---------------------------------------------------
    readonly property var mprisPlayers: {
        const list = Mpris.players.values;
        const out = [];
        for (let i = 0; i < list.length; ++i) {
            const candidate = list[i];
            if (!candidate)
                continue;
            // playerctld mirrors whichever player is "active"; with nothing
            // controlled it reports empty metadata and would mask the real one.
            if (String(candidate.dbusName || "").indexOf("playerctld") >= 0)
                continue;
            // SPlayer also registers an MPRIS name, but it never publishes
            // metadata; the source list would show a second, empty "SPlayer"
            // chip next to the HTTP one.
            if (String(candidate.dbusName || "").indexOf("splayer") >= 0)
                continue;
            out.push(candidate);
        }
        return out;
    }

    // Resolved MPRIS player (null when SPlayer is driving). Kept in sync() rather
    // than derived, so the scoring below can be sticky without a binding loop.
    property var player: null

    // null = automatic, otherwise a chip from `sources`.
    property var selected: null

    // Position at `baseStamp`, in seconds.
    property real basePosition: 0
    property double baseStamp: 0
    property string trackKey: ""
    // Incremented every second; `position` depends on it so the interpolated
    // value is re-evaluated without the base changing.
    property int tick: 0
    // Previous playing state: `isPlayingChanged` arrives after the property has
    // already flipped, so asking `playing` inside the handler is too late.
    property bool wasPlaying: false

    function titleOf(player): string {
        return player === null ? "" : String(player.trackTitle || "");
    }

    readonly property bool hasMprisTitle: root.player !== null && root.titleOf(root.player).length > 0

    // SPlayer publishes no metadata over MPRIS, so its HTTP API takes over when
    // MPRIS has nothing to show.
    readonly property bool useSPlayer: root.selected !== null
        ? String(root.selected.kind) === "splayer"
        : (SPlayerApi.hasTrack && !root.hasMprisTitle)

    readonly property var sources: {
        const out = [];
        if (SPlayerApi.hasTrack)
            out.push({ kind: "splayer", label: "SPlayer", player: null });
        for (let i = 0; i < root.mprisPlayers.length; ++i) {
            out.push({
                kind: "mpris",
                label: String(root.mprisPlayers[i].identity || "播放器"),
                player: root.mprisPlayers[i],
            });
        }
        return out;
    }

    // ---- resolved state --------------------------------------------------
    readonly property bool hasPlayer: root.useSPlayer
        ? SPlayerApi.hasTrack
        : (root.player !== null && (root.player.isPlaying || root.hasMprisTitle))

    readonly property bool playing: root.useSPlayer
        ? SPlayerApi.playing
        : (root.player !== null && root.player.isPlaying)

    readonly property real rate: !root.useSPlayer && root.player !== null && root.player.rate > 0
        ? root.player.rate : 1

    readonly property real length: root.useSPlayer
        ? SPlayerApi.length
        : (root.player !== null ? root.player.length : 0)

    readonly property real position: {
        root.tick;
        if (!root.hasPlayer)
            return 0;
        let value = root.basePosition;
        if (root.playing)
            value += (Date.now() - root.baseStamp) / 1000 * root.rate;
        if (root.length > 0)
            value = Math.min(value, root.length);
        return Math.max(0, value);
    }

    readonly property real progress: root.length > 0 ? root.position / root.length : 0

    readonly property string title: root.useSPlayer
        ? SPlayerApi.title
        : (root.player !== null ? String(root.player.trackTitle || "") : "")
    readonly property string artist: root.useSPlayer
        ? SPlayerApi.artist
        : (root.player !== null ? String(root.player.trackArtist || "") : "")
    readonly property string album: root.useSPlayer
        ? SPlayerApi.album
        : (root.player !== null ? String(root.player.trackAlbum || "") : "")
    readonly property string artUrl: root.useSPlayer
        ? SPlayerApi.cover
        : (root.player !== null ? String(root.player.trackArtUrl || "") : "")
    readonly property string sourceName: root.useSPlayer
        ? "SPlayer"
        : (root.player !== null ? String(root.player.identity || "") : "")

    // SPlayer's control API has no seek route, so its progress is read-only.
    readonly property bool canSeek: !root.useSPlayer && root.player !== null
        && root.player.canSeek && root.length > 0
    readonly property bool canGoNext: root.useSPlayer
        ? SPlayerApi.hasTrack
        : (root.player !== null && root.player.canGoNext)
    readonly property bool canGoPrevious: root.useSPlayer
        ? SPlayerApi.hasTrack
        : (root.player !== null && root.player.canGoPrevious)
    readonly property bool canToggle: root.useSPlayer
        ? SPlayerApi.hasTrack
        : (root.player !== null && root.player.canTogglePlaying)
    readonly property bool canRaise: !root.useSPlayer && root.player !== null && root.player.canRaise

    function isActiveSource(source): bool {
        if (source === null || source === undefined)
            return false;
        if (String(source.kind) === "splayer")
            return root.useSPlayer;
        return !root.useSPlayer && root.player === source.player;
    }

    function fmt(seconds): string {
        if (!seconds || seconds < 0 || !isFinite(seconds))
            return "0:00";
        const total = Math.floor(seconds);
        return Math.floor(total / 60) + ":" + String(total % 60).padStart(2, "0");
    }

    function keyFor(player): string {
        if (player === null)
            return "";
        return String(player.uniqueId) + "|" + root.titleOf(player);
    }

    // Scoring keeps a playing player, then one with a title, then the current
    // one. Called from sync() only.
    function pickMprisPlayer() {
        let best = null;
        let bestScore = 0;
        for (let i = 0; i < root.mprisPlayers.length; ++i) {
            const candidate = root.mprisPlayers[i];
            let score = 0;
            if (candidate.isPlaying)
                score += 100;
            if (root.titleOf(candidate).length > 0)
                score += 50;
            if (candidate === root.player)
                score += 10;
            if (candidate.length > 0)
                score += 5;
            if (score > bestScore) {
                best = candidate;
                bestScore = score;
            }
        }
        return best;
    }

    function resetBase(seconds, key): void {
        root.basePosition = Math.max(0, seconds || 0);
        root.baseStamp = Date.now();
        root.trackKey = key === undefined ? "" : key;
    }

    // Current position of whichever source is driving, as a rebase seed.
    function sourcePosition(): real {
        return root.useSPlayer ? SPlayerApi.position : (root.player !== null ? root.player.position : 0);
    }

    function sync(): void {
        const next = root.selected !== null
            ? (String(root.selected.kind) === "mpris" ? root.selected.player : null)
            : (root.hasMprisTitle && root.player !== null && root.player.isPlaying
                ? root.player : root.pickMprisPlayer());

        if (next !== root.player) {
            root.player = next;
            root.resetBase(root.sourcePosition(), root.useSPlayer ? "" : root.keyFor(next));
            root.wasPlaying = root.playing;
            root.tick++;
            return;
        }

        if (root.useSPlayer) {
            root.tick++;
            return;
        }

        if (root.player === null) {
            root.tick++;
            return;
        }

        const key = root.keyFor(root.player);
        if (key !== root.trackKey) {
            root.resetBase(root.player.position, key);
        }
        root.wasPlaying = root.playing;
        root.tick++;
    }

    function onPlayingChanged(nowPlaying): void {
        if (nowPlaying === root.wasPlaying)
            return;
        if (root.wasPlaying) {
            // Paused: freeze at the interpolated value. Trusting the player's own
            // position would jump back to wherever the last Seeked landed.
            const elapsed = (Date.now() - root.baseStamp) / 1000 * root.rate;
            root.basePosition = Math.max(0, root.basePosition + elapsed);
        }
        root.baseStamp = Date.now();
        root.wasPlaying = nowPlaying;
        root.tick++;
    }

    function selectSource(source): void {
        if (source === null || source === undefined)
            root.selected = null;
        else if (root.isActiveSource(source))
            root.selected = null; // clicking the active chip returns to auto
        else
            root.selected = source;
        root.sync();
    }

    function seek(seconds): void {
        if (!root.canSeek)
            return;
        const target = Math.max(0, Math.min(root.length, seconds));
        root.player.position = target;
        root.resetBase(target, root.keyFor(root.player));
        root.tick++;
    }

    function toggle(): void {
        if (root.useSPlayer) {
            SPlayerApi.toggle();
            return;
        }
        if (root.canToggle)
            root.player.togglePlaying();
    }

    function next(): void {
        if (root.useSPlayer) {
            SPlayerApi.next();
            return;
        }
        if (root.canGoNext)
            root.player.next();
    }

    function previous(): void {
        if (root.useSPlayer) {
            SPlayerApi.previous();
            return;
        }
        if (root.canGoPrevious)
            root.player.previous();
    }

    function raise(): void {
        if (root.canRaise)
            root.player.raise();
    }

    Component.onCompleted: root.sync()

    onUseSPlayerChanged: {
        root.resetBase(root.sourcePosition(), "");
        root.tick++;
    }

    Timer {
        // One second is enough for a progress bar and costs nothing (no process,
        // no DBus round trip).
        interval: 1000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.sync()
    }

    Connections {
        target: root.player

        // The player only reports a position on seek; anything reported here is
        // more trustworthy than the interpolation.
        function onPositionChanged() {
            if (root.player === null || root.useSPlayer)
                return;
            const reported = root.player.position;
            if (Math.abs(reported - root.position) > 1.5)
                root.resetBase(reported, root.keyFor(root.player));
            else
                root.tick++;
        }

        function onIsPlayingChanged() {
            if (root.player === null || root.useSPlayer)
                return;
            root.onPlayingChanged(root.player.isPlaying);
        }

        function onTrackTitleChanged() {
            if (root.player === null || root.useSPlayer)
                return;
            root.resetBase(root.player.position, root.keyFor(root.player));
        }
    }

    // SPlayer's API is polled, so every poll carries a fresh position: use it as
    // the new base and let the interpolation fill the gap between polls.
    Connections {
        target: SPlayerApi

        function onPositionChanged() {
            if (!root.useSPlayer)
                return;
            root.basePosition = SPlayerApi.position;
            root.baseStamp = Date.now();
            root.tick++;
        }

        function onPlayingChanged() {
            if (!root.useSPlayer)
                return;
            root.onPlayingChanged(SPlayerApi.playing);
        }

        function onTitleChanged() {
            if (!root.useSPlayer || SPlayerApi.title.length === 0)
                return;
            root.resetBase(SPlayerApi.position, "splayer|" + SPlayerApi.title);
        }
    }
}
