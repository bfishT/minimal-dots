import Quickshell
import Quickshell.Io
import QtQuick

pragma Singleton

// Design tokens for the whole shell.
//
// Two layers live here:
//
//   1. Metrics (sizes, spacing, radii, fonts) — hand-tuned constants.
//   2. Colours — derived from the current wallpaper by
//      scripts/palette.py, which writes ~/.cache/quickshell/palette.json.
//      This file watches that JSON, so switching the wallpaper retints the
//      bar live. Every colour falls back to a hardcoded value if the JSON
//      is missing, so a broken palette never leaves an invisible bar.
//
// Deliberately NOT a one-to-one port of the old waybar style.css: surfaces
// stay nearly neutral and only `accent` carries the wallpaper hue. Tinting
// the surfaces as well makes the bar melt into a saturated wallpaper.
Singleton {
    id: root

    // ---- palette ---------------------------------------------------------
    readonly property string palettePath: Quickshell.env("HOME") + "/.cache/quickshell/palette.json"
    readonly property string paletteScript: Quickshell.env("HOME") + "/.config/quickshell/scripts/palette.py"

    // Parsed contents of palette.json. Replaced wholesale by reload(), which
    // is what makes every colour binding below update in one go.
    property var pal: ({})

    // Read with `cat` instead of FileView.
    //
    // FileView was set up with watchChanges and never fired again after the
    // first load: palette.py used to write via a tmp file + os.replace(), which
    // swaps the inode and silently kills the inotify watch — and re-registering
    // it afterwards did not work either. palette.py now truncates and rewrites
    // in place (keeping the inode), so a watch would work again, but the
    // explicit `qs ipc call popups palette` from wallpaper.sh stays: it fires
    // after palette.py has exited, so there is no race with a half-written file
    // and no dependence on watch semantics.
    Process {
        id: paletteReader
        command: ["cat", root.palettePath]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.parse(text)
        }
        // A wallpaper change that lands while a read is in flight used to be
        // dropped, leaving the bar on the previous palette until the next one.
        onExited: {
            if (root.reloadPending) {
                root.reloadPending = false;
                root.reload();
            }
        }
    }

    Component.onCompleted: {
        root.reload();
        // No palette yet (fresh install, first boot)? Generate one instead of
        // running on the fallback colours until the wallpaper changes.
        if (!root.pal || !root.pal.colors)
            root.refreshPalette();
    }

    property bool reloadPending: false

    // Re-read palette.json. Cheap enough to call on every wallpaper change.
    // If a read is already in flight, run once more when it exits instead of
    // dropping the request.
    function reload(): void {
        if (paletteReader.running) {
            root.reloadPending = true;
            return;
        }
        root.reloadPending = false;
        paletteReader.running = true;
    }

    function parse(raw): void {
        if (!raw || raw.length === 0)
            return;
        try {
            root.pal = JSON.parse(raw);
        } catch (e) {
            // Keep the last good palette rather than flashing the fallbacks.
            console.warn("Theme: cannot parse palette.json:", e);
        }
    }

    // Regenerate the palette from whatever wallpaper is on screen right now.
    function refreshPalette(): void {
        Quickshell.execDetached(["python3", root.paletteScript]);
    }

    // col(name, fallback) -> colour from the palette with an optional alpha
    // multiplier. Reading `pal` inside here is what wires the binding up.
    function col(name, fallback, alphaScale): color {
        const entry = root.pal && root.pal.colors ? root.pal.colors[name] : null;
        if (!entry || !entry.rgb)
            return fallback;
        const a = Math.max(0, Math.min(1, (entry.a === undefined ? 1 : entry.a) * (alphaScale === undefined ? 1 : alphaScale)));
        return Qt.rgba(entry.rgb[0] / 255, entry.rgb[1] / 255, entry.rgb[2] / 255, a);
    }

    // ---- surfaces --------------------------------------------------------
    property color background: col("barBackground", "#0b0b0e")
    property color barBackground: col("barBackground", Qt.rgba(11 / 255, 11 / 255, 14 / 255, 0.88))
    property color barBorder: col("barBorder", Qt.rgba(1, 1, 1, 0.13))
    property color hairline: col("borderStrong", Qt.rgba(1, 1, 1, 0.22))
    property color surface0: col("surface0", "#1c1b1f")
    property color surface1: col("surface1", "#2a2830")
    property color surface2: col("surface2", "#45455c")
    property color capsuleHover: col("surface0", "#1c1b1f")
    // The clock panel hangs over the desktop rather than over a dimmed backdrop
    // (PowerMenu) or under a blurred layer (WallpaperPicker), so the bar
    // background's 0.88 alpha lets the bar capsule and notification popups bleed
    // through its tabs. 0.97 still reads as glass, without ghosts.
    // Derived from barBackground, which is itself animated on palette changes,
    // so this follows the retint without a Behavior of its own (a readonly
    // property cannot have one).
    readonly property color panelBackground: Qt.rgba(root.barBackground.r,
        root.barBackground.g, root.barBackground.b, 0.99)

    // ---- text ------------------------------------------------------------
    property color foreground: col("foreground", "#e5e1e7")
    property color subtext: col("subtext", "#8a8694")

    // ---- accent ----------------------------------------------------------
    property color accent: col("accent", "#b9a8ff")
    // Selection / hover background. The palette's activeBg is the wallpaper
    // hue at full saturation; opaque it turns a menu row into a slab of the
    // wallpaper. 18% keeps the hue but reads as a tint. col()'s third argument
    // is an alpha multiplier (palette alpha 0.98 * 0.18).
    property color activeBg: col("activeBg", "#595992", 0.18)
    property color activeFg: col("activeFg", "#e2dfff")
    property color splayerPaused: col("subtext", "#8a8694")

    // Semantic colours keep their own hue regardless of the wallpaper.
    property color warning: col("warning", "#d8a657")
    property color critical: col("critical", "#ea6962")

    // Retinting happens when the wallpaper changes; ease into it instead of
    // hard-cutting. Only the colours that cover large areas are animated.
    Behavior on barBackground { ColorAnimation { duration: 420; easing.type: Easing.OutCubic } }
    Behavior on barBorder { ColorAnimation { duration: 420; easing.type: Easing.OutCubic } }
    Behavior on surface0 { ColorAnimation { duration: 420; easing.type: Easing.OutCubic } }
    Behavior on surface1 { ColorAnimation { duration: 420; easing.type: Easing.OutCubic } }
    Behavior on foreground { ColorAnimation { duration: 420; easing.type: Easing.OutCubic } }
    Behavior on subtext { ColorAnimation { duration: 420; easing.type: Easing.OutCubic } }
    Behavior on accent { ColorAnimation { duration: 420; easing.type: Easing.OutCubic } }

    // ---- fonts -----------------------------------------------------------
    // Must be the Nerd Font variant: plain "JetBrainsMono" resolves to the
    // non-Nerd font on this system and drops several glyphs (e.g. U+F028).
    readonly property string fontFamily: "JetBrainsMono Nerd Font"
    readonly property int fontSize: 13
    readonly property int fontSizeLarge: 15
    readonly property int fontSizeSmall: 11

    // Body font for the bar. Modules bind `font: Theme.barFont` instead of
    // repeating family + size in every Text.
    readonly property font barFont: Qt.font({ family: fontFamily, pixelSize: fontSize })
    readonly property font barFontSmall: Qt.font({ family: fontFamily, pixelSize: fontSizeSmall })
    readonly property font barFontLarge: Qt.font({ family: fontFamily, pixelSize: fontSizeLarge })

    // The same tokens with per-use overrides (weight, bold, italic). A separate
    // function is needed because QML rejects `font: Theme.barFont` followed by
    // `font.bold: ...` with "Property has already been assigned a value".
    function font(size: int, overrides): font {
        const spec = { family: root.fontFamily, pixelSize: size };
        if (overrides !== undefined) {
            for (const key in overrides)
                spec[key] = overrides[key];
        }
        return Qt.font(spec);
    }

    // ---- bar metrics -----------------------------------------------------
    // One capsule is barHeight tall; the three capsules share the top edge with
    // barMargin to the screen edge (their horizontal gaps come from the anchors
    // in shell.qml).
    readonly property int barHeight: 34
    // Height of one bar module (a text row). Everything inside a capsule is this
    // tall so the glyphs share a baseline.
    readonly property int itemHeight: 22
    // Distance from the screen edge to the bar. 4 rather than 8: the capsules
    // should hug the top edge, and the visible gap to windows is controlled
    // below instead.
    readonly property int barMargin: 4
    readonly property int capsuleRadius: 12
    readonly property int capsulePadX: 12
    readonly property int itemSpacing: 11

    // ---- clock panel -----------------------------------------------------
    // The panel grows out of the clock capsule: it keeps the capsule's top
    // edge (barMargin) and starts at the capsule's exact rectangle, so the
    // morph reads as the capsule unfolding rather than a window appearing.
    // panelPad is the panel's only inner spacing; each page owns its own
    // preferred width/height (see ClockPanel.qml).
    readonly property int panelPad: 14
    readonly property int panelRadius: capsuleRadius + 8
    // Hyprland's own spacing, mirrored from hyprland.lua (general:gaps_out,
    // general:border_size). Not read from the compositor, so keep in sync.
    readonly property int hyprGapsOut: 8
    readonly property int hyprBorder: 2

    // Visible distance between the bar's bottom edge and any window.
    readonly property int windowGap: 8

    // Measured on this setup (not read from the docs):
    //
    //   reserved area  = exclusiveZone + barMargin
    //   window top     = reserved area + gapsOut + border
    //   bar bottom     = barMargin + barHeight
    //
    // so the visible gap is exclusiveZone - barHeight + gapsOut + border, and
    // the exclusive zone has to be *smaller* than the bar to hit a target gap.
    readonly property int exclusiveZone: Math.max(0,
        barHeight + windowGap - (hyprGapsOut + hyprBorder))

    // Top-anchored layer surfaces land at reserved + margins.top; popups want
    // to sit windowGap below the bar, i.e. at barMargin + barHeight + windowGap.
    readonly property int layerTopBase: exclusiveZone + barMargin
    readonly property int popupTopMargin: Math.max(0,
        barMargin + barHeight + windowGap - layerTopBase)

    // ---- workspace dots --------------------------------------------------
    readonly property int dotSize: 6
    readonly property int dotSizeActive: 10
    readonly property int dotSpacing: 7

    // ---- icons (Nerd Font) ----------------------------------------------
    readonly property string iconLogo: "\uf303"        // arch linux
    readonly property string iconPower: "\uf011"
    readonly property string iconCpu: "\uf2db"
    readonly property string iconMemory: "\uf0c9"
    readonly property string iconWifi: "\uf1eb"
    readonly property string iconEthernet: "\uf0c1"
    readonly property string iconDisconnected: "\uf071"
    readonly property string iconBatteryFull: "\uf578"   // battery-full
    readonly property string iconBattery90: "\uf579"     // battery-three-quarters
    readonly property string iconBattery70: "\uf57a"     // battery-half
    readonly property string iconBattery50: "\uf57b"     // battery-quarter
    readonly property string iconBattery30: "\uf57c"     // battery-empty
    readonly property string iconBatteryLow: "\uf57d"    // battery
    readonly property string iconCharging: "\uf0e7"
    readonly property string iconVolume: "\uf028"
    readonly property string iconVolumeMute: "\uf466"
    readonly property string iconBrightness: "\uf0eb"
    readonly property string iconEye: "\uf06e"
    readonly property string iconEyeSlash: "\uf070"
    readonly property string iconPlay: "\u25b6"
    readonly property string iconPause: "\u23f8"

    // ---- clock panel ----------------------------------------------------
    readonly property string iconBluetooth: "\uf293"
    readonly property string iconMic: "\uf130"
    readonly property string iconMicMute: "\uf131"
    readonly property string iconDnd: "\uf1f6"
    readonly property string iconNight: "\uf186"
    readonly property string iconCalendar: "\uf073"
    readonly property string iconChevronLeft: "\uf053"
    readonly property string iconChevronRight: "\uf054"
    readonly property string iconMusic: "\uf001"
    readonly property string iconStepBack: "\uf048"
    readonly property string iconStepForward: "\uf051"
    // Tab glyphs: clock, sliders, wifi, bell.
    readonly property string iconTabOverview: "\uf017"
    readonly property string iconTabControls: "\uf1de"
    readonly property string iconTabNetwork: "\uf1eb"
    readonly property string iconTabMedia: "\uf001"
    readonly property string iconTabNotifications: "\uf0f3"

    // ---- motion ----------------------------------------------------------
    readonly property int animFast: 120
    readonly property int animNormal: 180
    readonly property int animSlow: 260
}
