pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Widgets
import "../Singletons"
import "../../../services" as Services
import "../../../NewNexaUI" as NexaUI

// The wallpaper's now-playing sheet: the sleeve leads, this song's lyrics run
// beside it under the line being sung, and the track, its clock, a wavy seek rail
// and the three transport moves close it out. Everything but placement comes from
// two services: Media picks the player, Music carries the daemon-resolved cover
// and lyrics plus the shared playback clock.
//
// The card wears the sleeve's colour, not the theme's: album art is data
// (docs/ui-ux.md), so the accent, the lit part of the rail and the play tile all
// retune per song.
Item {
    id: root

    property string style: "cover"          // cover | glass
    property bool showLyrics: true
    property bool active: true
    property string musicApp: ""            // corner-button launch command (from Config)
    property real s: 1
    property string viz: "bars"             // bars | wave (the no-lyrics visualiser look)
    property real underL: Scheme.wallLstar
    // WidgetSlot pins a hex here to paint this widget's ink; "" keeps the palette ink.
    // Only the theme inks follow it; the per-song accent + plate stay album data.
    property string inkColorA: ""
    property Item wallpaperSource: null
    property rect wallpaperRect: Qt.rect(0, 0, 0, 0)
    property string shape: "wide"           // wide | tall (9:16 canvas)
    property string videoMode: "canvas"     // off | canvas | custom (default: the track's Spotify Canvas, falls back to the cover when none)
    property string videoFile: ""           // custom backdrop file (video/gif)
    readonly property bool tall: root.shape === "tall"
    readonly property string videoSource: root.videoMode === "custom" ? root.videoFile : ""

    readonly property var player: Services.Media.activePlayer
    readonly property bool present: root.player !== null
    readonly property bool playing: Services.Media.isPlaying
    readonly property string title: (root.player && root.player.trackTitle) ? root.player.trackTitle : ""
    readonly property string artist: (root.player && root.player.trackArtist) ? root.player.trackArtist : ""
    readonly property real elapsed: (root.player && root.player.position !== undefined) ? root.player.position : 0
    readonly property real length: (root.player && root.player.length > 0) ? root.player.length : 0
    readonly property bool seekable: root.present && root.length > 0

    readonly property real pad: 16 * root.s
    readonly property real gap: 14 * root.s
    readonly property real coverSize: 168 * root.s
    readonly property real infoH: 42 * root.s
    readonly property real seekH: 38 * root.s

    implicitWidth: root.tall ? 320 * root.s : 560 * root.s
    implicitHeight: root.tall ? Math.round(320 * 16 / 9) * root.s
        : root.pad * 2 + root.coverSize + root.gap + root.infoH + 8 * root.s + root.seekH

    readonly property string artSource: (root.player && root.player.trackArtUrl) ? root.player.trackArtUrl : ""

    function formatStamp(sec) {
        const total = Math.max(0, Math.floor(sec || 0));
        const m = Math.floor(total / 60);
        const s = total % 60;
        return m + ":" + (s < 10 ? "0" + s : "" + s);
    }

    readonly property color accent: Theme.accent
    readonly property color ink: root.inkColorA !== "" ? root.inkColorA : Theme.ink
    readonly property color dim: root.inkColorA !== "" ? Qt.rgba(Qt.color(root.inkColorA).r, Qt.color(root.inkColorA).g, Qt.color(root.inkColorA).b, 0.7) : Theme.inkDim
    readonly property color plate: Theme.surface
    readonly property bool vizShown: root.present

    HoverHandler { id: hover }

    Loader {
        anchors.fill: parent
        active: !root.tall || !root.present
        sourceComponent: root.style === "glass" ? glassPlate : coverPlate
    }
    Component {
        id: coverPlate
        MusicCard {
            art: root.artSource
            accent: root.accent
            s: root.s
            hovered: hover.hovered
            plate: root.plate
            video: root.videoSource
            playing: root.playing
        }
    }
    Component {
        id: glassPlate
        Rectangle {
            radius: Theme.radiusWidget * root.s
            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, hover.hovered ? 0.65 : 0.52)
            border.width: NexaUI.NexaTokens.borderThin
            border.color: Theme.line
        }
    }

    // ── nothing playing ─────────────────────────────────────────────────────
    Column {
        anchors.centerIn: parent
        visible: !root.present
        spacing: 10 * root.s

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "music_note"
            font.family: "Material Symbols Rounded"
            font.pixelSize: 40 * root.s
            color: root.dim
            opacity: 0.7
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Nothing playing"
            color: root.dim
            font.family: Theme.font
            font.pixelSize: 13 * root.s
        }
    }

    // ── the sheet ───────────────────────────────────────────────────────────
    Item {
        id: body
        anchors.fill: parent
        anchors.margins: root.pad
        visible: root.present && !root.tall

        MusicCover {
            id: cover
            x: 0
            y: 0
            width: root.coverSize
            height: root.coverSize
            radius: NexaUI.NexaTokens.radiusMd * root.s
            source: root.artSource
            plate: Theme.tile
            ink: root.dim
            s: root.s
        }
        // now-playing pulse on the sleeve, only while sound is actually moving.
        Rectangle {
            visible: root.present && root.playing
            x: 8 * root.s
            y: cover.height - height - 8 * root.s
            width: pulse.implicitWidth + 14 * root.s
            height: 20 * root.s
            radius: NexaUI.NexaTokens.nexaRounding === 0 ? 0 : (height / 2)
            color: Qt.rgba(0, 0, 0, 0.42)
            MusicPulse {
                id: pulse
                anchors.centerIn: parent
                s: root.s
                live: root.playing
                color: "white"
            }
        }

        // a live audio spectrum takes the side area in the sleeve's colour.
        MusicViz {
            x: cover.width + root.gap
            y: 0
            width: body.width - cover.width - root.gap
            height: root.coverSize
            visible: root.vizShown
            s: root.s
            accent: root.accent
            live: root.playing
            look: root.viz
        }


        Item {
            id: info
            x: 0
            y: root.coverSize + root.gap
            width: body.width
            height: root.infoH

            Column {
                anchors.left: parent.left
                anchors.right: stamp.left
                anchors.rightMargin: 12 * root.s
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2 * root.s

                Text {
                    width: parent.width
                    text: root.title
                    color: root.ink
                    elide: Text.ElideRight
                    font.family: Theme.display
                    font.pixelSize: 20 * root.s
                    font.weight: Font.DemiBold
                }
                Text {
                    width: parent.width
                    visible: text.length > 0
                    text: root.artist
                    color: root.dim
                    elide: Text.ElideRight
                    font.family: Theme.font
                    font.pixelSize: 12.5 * root.s
                }
            }

            Text {
                id: stamp
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 2 * root.s
                visible: root.seekable
                text: root.formatStamp(root.elapsed) + " / " + root.formatStamp(root.length)
                color: root.dim
                font.family: Theme.mono
                font.pixelSize: 11 * root.s
            }
        }

        Item {
            id: controls
            x: 0
            y: info.y + info.height + 8 * root.s
            width: body.width
            height: root.seekH

            MusicSeek {
                anchors.left: parent.left
                anchors.right: moves.left
                anchors.rightMargin: 14 * root.s
                anchors.verticalCenter: parent.verticalCenter
                visible: root.seekable
                s: root.s
                frac: root.length > 0 ? root.elapsed / root.length : 0
                live: root.playing
                accent: root.accent
                track: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.16)
                seekable: root.player !== null && root.player.canSeek
                onSeekRequested: (fraction) => {
                    if (root.player && root.player.canSeek)
                        root.player.position = fraction * root.length;
                }
            }

            // a broadcast has no rail, so its name takes the room instead.
            Text {
                anchors.left: parent.left
                anchors.right: moves.left
                anchors.rightMargin: 14 * root.s
                anchors.verticalCenter: parent.verticalCenter
                visible: !root.seekable
                text: "Live"
                color: root.dim
                elide: Text.ElideRight
                font.family: Theme.mono
                font.pixelSize: 11 * root.s
                font.letterSpacing: 1.1 * root.s
            }

            MusicTransport {
                id: moves
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                s: root.s
                accent: root.accent
                ink: root.ink
                inkOnAccent: Theme.surface
                playing: root.playing
                canPrevious: root.player !== null && root.player.canGoPrevious
                canNext: root.player !== null && root.player.canGoNext
                canToggle: root.player !== null && root.player.canTogglePlaying
                onPrevious: Services.Media.previous()
                onNext: Services.Media.next()
                onToggle: Services.Media.playPause()
            }
        }
    }

    // the 9:16 canvas sheet: a full-bleed backdrop with the now-playing overlaid.
    Loader {
        anchors.fill: parent
        active: root.tall
        visible: root.present && root.tall
        sourceComponent: tallComp
    }
    Component {
        id: tallComp
        MusicTall {
            s: root.s
            inkColorA: root.inkColorA
            accent: root.accent
            plate: root.plate
            videoSource: root.videoSource
            coverSource: root.artSource
            showLyrics: root.showLyrics
        }
    }

    // corner button: opens the music app (default ryotunes / YouTube Music, or
    // whatever the user picked in Desktop Widgets). Above the sheet, so it works
    // whether or not a track is playing.
    Item {
        id: openBtn
        width: 26 * root.s
        height: width
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.pad
        opacity: hover.hovered || tapOpen.pressed ? 1 : 0.5
        Behavior on opacity { NumberAnimation { duration: Theme.quick } }

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: openHover.hovered ? Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.12) : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.quick } }
        }
        Text {
            anchors.centerIn: parent
            text: "music_note"
            font.family: "Material Symbols Rounded"
            font.pixelSize: 16 * root.s
            color: root.ink
        }
        scale: tapOpen.pressed ? 0.9 : 1
        Behavior on scale { NumberAnimation { duration: Theme.quick; easing.type: Theme.ease } }

        HoverHandler { id: openHover; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            id: tapOpen
            onTapped: {
                const cmd = (root.musicApp && root.musicApp.length > 0) ? root.musicApp : (Quickshell.env("HOME") + "/.config/nexa/nexatunes/bin/nexatunes");
                Quickshell.execDetached(cmd.trim().split(/\s+/));
            }
        }
    }
}
