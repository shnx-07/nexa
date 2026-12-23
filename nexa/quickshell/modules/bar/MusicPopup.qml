import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import "../../NewNexaUI" as NexaUI
import "../../services" as Services

PanelWindow {
    id: root

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-music-popup"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"

    // ============================================================
    // PUBLIC POPUP API (1:1 compatible with TopBar.qml)
    // ============================================================
    property bool open: false
    property real anchorX: -1
    property real anchorY: -1

    function toggle(ax, ay) {
        if (!open) {
            anchorX = (ax !== undefined && ax >= 0) ? ax : -1;
            anchorY = (ay !== undefined && ay >= 0) ? ay : -1;
        }
        open = !open;
        if (open) {
            card.forceActiveFocus();
            root.refreshPlayerStatus();
            if (!posPollProc.running && root.player !== null) posPollProc.running = true;
        }
    }

    function close() {
        open = false;
    }

    visible: root.open || card.opacity > 0.001

    onVisibleChanged: {
        Services.AudioVisualizer.activeRequest = (root.visible && root.isPlaying);
        if (!root.visible) {
            titleText.x = 0;
            artistText.x = 0;
        }
    }

    readonly property string nexadBin: NexaUI.NexaTokens.nexadBin
    readonly property string nexatunesBin: Quickshell.env("HOME") + "/.config/nexa/nexatunes/bin/nexatunes"
    readonly property int barOffset: (Services.BarConfig.height || 44) + Services.BarConfig.gapTop + 8

    // ============================================================
    // MULTI-PLAYER MPRIS SELECTION & BRANDING
    // ============================================================
    property string lockedPlayerIdentity: ""
    property int _mprisTick: 0

    Instantiator {
        model: Mpris.players.values
        delegate: Connections {
            target: modelData
            function onPlaybackStateChanged() { root._mprisTick++; }
            function onTrackTitleChanged() { root._mprisTick++; }
            function onTrackArtistChanged() { root._mprisTick++; }
            function onTrackArtUrlChanged() { root._mprisTick++; }
        }
    }

    Connections {
        target: Mpris.players
        function onValuesChanged() { root._mprisTick++; }
    }

    readonly property var playerList: {
        root._mprisTick;
        const raw = Mpris.players.values;
        if (!raw) return [];
        const valid = [];
        for (let i = 0; i < raw.length; i++) {
            const p = raw[i];
            if (!p) continue;
            const id = (p.identity || "").toLowerCase();
            const t = (p.trackTitle || "").trim();
            const a = (p.trackArtist || "").trim();
            if (id.includes("playerctld") && t === "" && a === "") continue;
            valid.push(p);
        }
        return valid;
    }

    readonly property var player: {
        root._mprisTick;
        const list = root.playerList;
        if (!list || list.length === 0) return Services.Media.activePlayer;
        if (root.lockedPlayerIdentity !== "") {
            for (let i = 0; i < list.length; i++) {
                if (list[i] && list[i].identity === root.lockedPlayerIdentity) {
                    return list[i];
                }
            }
        }
        return Services.Media.activePlayer || list[0];
    }

    readonly property int playerIndex: {
        const list = root.playerList;
        for (let i = 0; i < list.length; i++) {
            if (list[i] === root.player) return i;
        }
        return 0;
    }

    function cyclePlayer() {
        const list = root.playerList;
        if (list.length <= 1) return;
        const nextIdx = (root.playerIndex + 1) % list.length;
        if (list[nextIdx]) {
            root.lockedPlayerIdentity = list[nextIdx].identity || "";
            root.seekGrace = false;
            root.livePos = list[nextIdx].positionSupported ? (list[nextIdx].position || 0) : 0;
            root.refreshPlayerStatus();
            root.triggerCoverFetch();
        }
    }

    readonly property bool isPlaying: {
        root._mprisTick;
        return root.player !== null && root.player.playbackState === MprisPlaybackState.Playing;
    }

    onIsPlayingChanged: {
        Services.AudioVisualizer.activeRequest = (root.visible && root.isPlaying);
    }

    readonly property string rawPlayerName: root.player ? (root.player.identity || "Player") : "No Player"
    readonly property string cleanPlayerName: {
        if (!root.player) return "No Player";
        const raw = (root.player.identity || "Player").trim();
        const lower = raw.toLowerCase();
        if (lower.includes("nexatunes") || lower.includes("ryotunes")) return "Nexatunes";
        if (lower.includes("spotify")) return "Spotify";
        if (lower.includes("firefox")) return "Firefox";
        if (lower.includes("zen")) return "Zen";
        if (lower.includes("chromium")) return "Chromium";
        if (lower.includes("chrome")) return "Chrome";
        if (lower.includes("brave")) return "Brave";
        if (lower.includes("cider") || lower.includes("apple")) return "Apple Music";
        if (lower.includes("amberol")) return "Amberol";
        if (lower.includes("mpv")) return "MPV";
        if (lower.includes("vlc")) return "VLC";
        if (lower.includes("tidal")) return "Tidal";
        return raw;
    }

    function playerIconFor(name) {
        const id = String(name || "").toLowerCase();
        if (id.includes("spotify")) return "󰓇";
        if (id.includes("firefox") || id.includes("zen")) return "󰈹";
        if (id.includes("chrome") || id.includes("chromium") || id.includes("brave")) return "󰊯";
        if (id.includes("apple") || id.includes("cider")) return "󰀵";
        if (id.includes("vlc")) return "󰕼";
        if (id.includes("mpv")) return "󰐎";
        return "󰎆";
    }

    readonly property string trackTitle: {
        root._mprisTick;
        return (root.player && root.player.trackTitle) ? root.player.trackTitle : "";
    }
    readonly property string trackArtist: {
        root._mprisTick;
        return (root.player && root.player.trackArtist) ? root.player.trackArtist : "";
    }
    readonly property string trackAlbum: {
        root._mprisTick;
        return (root.player && root.player.trackAlbum) ? root.player.trackAlbum : "";
    }
    readonly property string rawArtUrl: {
        root._mprisTick;
        return (root.player && root.player.trackArtUrl) ? root.player.trackArtUrl : "";
    }

    // ============================================================
    // HIGH-RES ARTWORK PIPELINE
    // ============================================================
    property string fetchedCoverUrl: ""
    property string _fetchTitle: ""
    property string _fetchArtist: ""

    readonly property string effectiveArtUrl: {
        if (root.fetchedCoverUrl !== "") return root.fetchedCoverUrl;
        if (!root.rawArtUrl) return "";
        let art = root.rawArtUrl;
        if (art.includes("i.scdn.co/image/ab67616d00001e02"))
            art = art.replace("i.scdn.co/image/ab67616d00001e02", "ab67616d0000b273");
        else if (art.includes("i.scdn.co/image/ab67616d00004851"))
            art = art.replace("i.scdn.co/image/ab67616d00004851", "ab67616d0000b273");
        else if (art.includes("hqdefault.jpg"))
            art = art.replace("hqdefault.jpg", "maxresdefault.jpg");
        return art;
    }

    Timer {
        id: coverFetchDebounce
        interval: 120
        repeat: false
        onTriggered: {
            if (!root.player || !root.trackTitle) return;
            root._fetchTitle = root.trackTitle;
            root._fetchArtist = root.trackArtist;
            coverFetchProc.running = false;
            coverFetchProc.running = true;
        }
    }

    Process {
        id: coverFetchProc
        command: [root.nexadBin, "media", "fetch", root._fetchTitle, root._fetchArtist]
        stdout: StdioCollector {
            onStreamFinished: {
                const res = (this.text || "").trim();
                if (res.startsWith("file://") && root.trackTitle === root._fetchTitle) {
                    root.fetchedCoverUrl = res;
                }
            }
        }
    }

    function triggerCoverFetch() {
        if (!root.trackTitle) return;
        if (!root.rawArtUrl || root.rawArtUrl.includes("/tmp/") || root.rawArtUrl.includes("firefox-mpris")) {
            coverFetchDebounce.restart();
        }
    }

    onTrackTitleChanged: {
        root.fetchedCoverUrl = "";
        titleText.x = 0;
        artistText.x = 0;
        triggerCoverFetch();
    }
    onRawArtUrlChanged: triggerCoverFetch()

    // ============================================================
    // PLAYBACK ACTIONS, SHUFFLE & LOOP
    // ============================================================
    property bool vinylMode: true
    property bool showRemainingTime: false
    property bool shuffleActive: false
    property string loopMode: "None" // "None" | "Playlist" | "Track"

    readonly property bool effectiveShuffle: {
        if (root.player && root.player.canShuffle) return !!root.player.shuffle;
        return root.shuffleActive;
    }

    readonly property string effectiveLoop: {
        if (root.player && root.player.canLoop) {
            if (root.player.loopState === MprisLoopState.Track) return "Track";
            if (root.player.loopState === MprisLoopState.Playlist) return "Playlist";
            return "None";
        }
        return root.loopMode;
    }

    Process {
        id: mprisStatusProc
        command: [root.nexadBin, "media", "status", root.rawPlayerName.toLowerCase()]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = (this.text || "").trim().split("|");
                if (parts.length >= 2) {
                    root.shuffleActive = (parts[0].toLowerCase() === "on");
                    root.loopMode = parts[1];
                }
            }
        }
    }

    function refreshPlayerStatus() {
        if (root.player && !mprisStatusProc.running) {
            mprisStatusProc.running = true;
        }
    }

    function playPause() {
        const p = root.player;
        if (!p) return;
        if (p.canTogglePlaying) p.togglePlaying();
        else if (root.isPlaying && p.canPause) p.pause();
        else if (!root.isPlaying && p.canPlay) p.play();
    }

    function goPrev() {
        if (root.player && root.player.canGoPrevious) root.player.previous();
    }

    function goNext() {
        if (root.player && root.player.canGoNext) root.player.next();
    }

    function toggleShuffle() {
        if (!root.player) return;
        const nextVal = !root.effectiveShuffle;
        root.shuffleActive = nextVal;
        if (root.player.canShuffle) root.player.shuffle = nextVal;
        Quickshell.execDetached(["playerctl", "shuffle", "Toggle"]);
    }

    function cycleLoop() {
        if (!root.player) return;
        const cur = root.effectiveLoop;
        const nextLoop = cur === "None" ? "Playlist" : (cur === "Playlist" ? "Track" : "None");
        root.loopMode = nextLoop;
        if (root.player.canLoop) {
            if (nextLoop === "None") root.player.loopState = MprisLoopState.None;
            else if (nextLoop === "Track") root.player.loopState = MprisLoopState.Track;
            else if (nextLoop === "Playlist") root.player.loopState = MprisLoopState.Playlist;
        }
        Quickshell.execDetached(["playerctl", "loop", nextLoop]);
    }

    // ============================================================
    // POSITION, SCRUBBING & RELATIVE SEEK
    // ============================================================
    readonly property real trackPos: (root.player && root.player.positionSupported) ? (root.player.position || 0) : 0
    readonly property real trackLen: root.player ? (root.player.length || 0) : 0
    property bool seeking: false
    property real seekPos: 0
    property real livePos: 0
    property bool seekGrace: false
    readonly property real shownPos: seeking ? seekPos : livePos

    onTrackPosChanged: {
        if (!seeking && !seekGrace) livePos = trackPos;
    }
    onPlayerChanged: {
        seekGrace = false;
        livePos = trackPos;
        refreshPlayerStatus();
        triggerCoverFetch();
    }

    function commitSeekTo(targetSec) {
        if (!root.player || root.trackLen <= 0) return;
        const clamped = Math.max(0, Math.min(root.trackLen, targetSec));
        root.livePos = clamped;
        root.seekGrace = true;
        seekGraceTimer.restart();
        if (root.player.canSeek && root.player.positionSupported) {
            root.player.position = clamped;
        }
        Quickshell.execDetached(["playerctl", "position", clamped.toFixed(2)]);
    }

    function seekRelative(deltaSec) {
        if (!root.player || root.trackLen <= 0) return;
        commitSeekTo(root.shownPos + deltaSec);
    }

    Timer {
        id: seekGraceTimer
        interval: 1400
        repeat: false
        onTriggered: {
            root.seekGrace = false;
            if (!posPollProc.running && root.player !== null) posPollProc.running = true;
        }
    }

    Process {
        id: posPollProc
        command: ["playerctl", "position"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = parseFloat((this.text || "").trim());
                if (!isNaN(v) && v >= 0 && !root.seeking && !root.seekGrace) {
                    root.livePos = root.trackLen > 0 ? Math.min(root.trackLen, v) : v;
                }
            }
        }
    }

    property int _pollTick: 0
    Timer {
        interval: 500
        repeat: true
        running: root.visible && root.isPlaying && root.player !== null && !root.seeking
        onTriggered: {
            if (!root.seekGrace && root.trackLen > 0) {
                root.livePos = Math.min(root.trackLen, root.livePos + 0.5);
            }
            root._pollTick++;
            if (root._pollTick % 6 === 0 && !root.seekGrace && !posPollProc.running) {
                posPollProc.running = true;
            }
        }
    }

    function formatTime(secs) {
        if (!secs || secs < 0 || !isFinite(secs)) return "0:00";
        const s = Math.floor(secs);
        const m = Math.floor(s / 60);
        const r = s % 60;
        return m + ":" + (r < 10 ? "0" + r : String(r));
    }

    // ============================================================
    // LIVE 60FPS AUDIO VISUALIZER ENGINE & CONTINUOUS TURNTABLE
    // ============================================================
    property real discAngle: 0
    property real smoothBass: 0
    property real idlePhase: 0
    property var radialSpectrum: [
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    ]
    property var timelineSpectrum: [
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    ]
    property real _lastAnimTime: 0

    FrameAnimation {
        running: root.visible && (root.isPlaying || root.smoothBass > 0.01)
        onTriggered: {
            const dt = (root._lastAnimTime > 0 && frameTime > root._lastAnimTime)
                ? Math.min(0.05, frameTime - root._lastAnimTime)
                : 0.016;
            root._lastAnimTime = frameTime;

            if (root.isPlaying) {
                root.discAngle = (root.discAngle + dt * 22.0) % 360.0;
                root.idlePhase += dt * 3.4;
            }

            const rawBars = Services.AudioVisualizer.bars || [];
            const rawBass = root.isPlaying ? Number(Services.AudioVisualizer.bass || 0) : 0.0;
            const bassSpeed = rawBass > root.smoothBass ? 24.0 : 9.0;
            root.smoothBass = root.smoothBass + (rawBass - root.smoothBass) * (1.0 - Math.exp(-bassSpeed * dt));

            // Update 40-ray circular spectrum around vinyl
            const nextRadial = root.radialSpectrum.slice();
            const nBins = rawBars.length;
            for (let i = 0; i < 40; i++) {
                // Mirror across circle so opposite sides look balanced and harmonic
                const sym = i < 20 ? (i / 19.0) : ((39 - i) / 19.0);
                const binIdx = nBins > 0 ? Math.min(nBins - 1, Math.floor(sym * (nBins - 1))) : 0;
                const rawVal = (root.isPlaying && nBins > 0) ? Number(rawBars[binIdx] || 0) : 0.0;
                const idleBreath = root.isPlaying
                    ? (0.14 + 0.10 * Math.sin(root.idlePhase + i * 0.48))
                    : 0.0;
                const target = root.isPlaying
                    ? Math.min(1.0, Math.max(idleBreath, Math.pow(Math.max(0, rawVal), 0.82) * 1.18))
                    : 0.0;
                const spd = target > nextRadial[i] ? 26.0 : 11.0;
                nextRadial[i] = nextRadial[i] + (target - nextRadial[i]) * (1.0 - Math.exp(-spd * dt));
            }
            root.radialSpectrum = nextRadial;

            // Update 32-bar waveform timeline spectrum
            const nextWave = root.timelineSpectrum.slice();
            for (let j = 0; j < 32; j++) {
                const posFrac = j < 16 ? (15 - j) / 15.0 : (j - 16) / 15.0;
                const bIdx = nBins > 0 ? Math.min(nBins - 1, Math.floor(posFrac * (nBins - 1))) : 0;
                const rv = (root.isPlaying && nBins > 0) ? Number(rawBars[bIdx] || 0) : 0.0;
                const arch = 0.55 + 0.45 * Math.sin(Math.PI * ((j + 0.5) / 32.0));
                const waveIdle = root.isPlaying
                    ? (0.18 + 0.10 * Math.sin(root.idlePhase * 1.15 + j * 0.42)) * arch
                    : 0.12 * arch;
                const tgt = root.isPlaying
                    ? Math.min(1.0, Math.max(waveIdle, Math.pow(Math.max(0, rv), 0.85) * 1.15 * arch))
                    : 0.12 * arch;
                const wSpd = tgt > nextWave[j] ? 24.0 : 10.0;
                nextWave[j] = nextWave[j] + (tgt - nextWave[j]) * (1.0 - Math.exp(-wSpd * dt));
            }
            root.timelineSpectrum = nextWave;
        }
        onRunningChanged: if (!running) root._lastAnimTime = 0
    }

    // ============================================================
    // BACKDROP CLICK-OUTSIDE & CARET
    // ============================================================
    MouseArea { anchors.fill: parent; onClicked: root.close() }

    PopupCaret {
        cardItem: card
        edge: Services.BarConfig.position
        anchorX: root.anchorX
        anchorY: root.anchorY
    }

    // ============================================================
    // MAIN POPUP CARD
    // ============================================================
    Rectangle {
        id: card
        width: 548
        height: Math.max(256, popupCol.implicitHeight + 34)
        radius: NexaUI.NexaTokens.radiusLg
        color: NexaUI.NexaColors.surface
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.activeBorder
        clip: true
        opacity: root.open ? 1.0 : 0.0
        focus: root.open

        x: Services.BarConfig.position === "left"
            ? (Services.BarConfig.height + Services.BarConfig.gapLeft + 8)
            : (Services.BarConfig.position === "right"
                ? parent.width - width - Services.BarConfig.height - Services.BarConfig.gapRight - 8
                : (root.anchorX >= 0
                    ? Math.max(12, Math.min(parent.width - width - 12, Math.round(root.anchorX - width / 2)))
                    : Math.round((parent.width - width) / 2)))
        y: (Services.BarConfig.position === "left" || Services.BarConfig.position === "right")
            ? (root.anchorY >= 0
                ? Math.max(12, Math.min(parent.height - height - 12, Math.round(root.anchorY - height / 2)))
                : Math.round((parent.height - height) / 2))
            : (Services.BarConfig.position === "bottom"
                ? (parent.height - root.barOffset - height) + (root.open ? 0 : 8)
                : root.barOffset - (root.open ? 0 : 8))

        Behavior on y {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationFast; easing.type: NexaUI.NexaMotion.decelerateEasing }
        }
        Behavior on opacity {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationInstant }
        }

        NexaUI.NexaShadow { targetItem: card; elevation: 3; spread: 0.14 }
        NexaUI.NexaShaderSubstrate { anchors.fill: parent; radius: parent.radius }

        // Keyboard controls while popup is focused
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                root.close();
                event.accepted = true;
            } else if (event.key === Qt.Key_Space || event.key === Qt.Key_K) {
                root.playPause();
                event.accepted = true;
            } else if (event.key === Qt.Key_Left) {
                if (event.modifiers & Qt.ShiftModifier) root.goPrev();
                else root.seekRelative(-5);
                event.accepted = true;
            } else if (event.key === Qt.Key_Right) {
                if (event.modifiers & Qt.ShiftModifier) root.goNext();
                else root.seekRelative(5);
                event.accepted = true;
            } else if (event.key === Qt.Key_S) {
                root.toggleShuffle();
                event.accepted = true;
            } else if (event.key === Qt.Key_L) {
                root.cycleLoop();
                event.accepted = true;
            } else if (event.key === Qt.Key_V) {
                root.vinylMode = !root.vinylMode;
                event.accepted = true;
            } else if (event.key === Qt.Key_Tab) {
                root.cyclePlayer();
                event.accepted = true;
            }
        }

        // Prevent clicks inside card from closing popup
        MouseArea { anchors.fill: parent; onClicked: {} }

        // ========================================================
        // AMBIENT ALBUM ART AURA BACKDROP (Clipped inside rounded card)
        // ========================================================
        Item {
            anchors.fill: parent
            clip: true
            visible: auraImg.status === Image.Ready

            Rectangle {
                id: cardClipMask
                anchors.fill: parent
                radius: card.radius
                visible: false
            }

            Item {
                id: auraSource
                anchors.fill: parent
                visible: false

                Image {
                    id: auraImg
                    width: parent.width * 0.62
                    height: parent.height * 1.15
                    x: -width * 0.16
                    y: 34
                    source: root.effectiveArtUrl
                    sourceSize: Qt.size(160, 160)
                    asynchronous: true
                    fillMode: Image.PreserveAspectCrop
                    visible: false
                }

                FastBlur {
                    anchors.fill: auraImg
                    source: auraImg
                    radius: 68
                    transparentBorder: true
                }

                // Bass-reactive primary ambient accent wash on bottom-left
                Rectangle {
                    width: 220
                    height: 220
                    radius: 110
                    x: -40
                    y: parent.height - 150
                    color: NexaUI.NexaColors.primary
                    opacity: 0.10 + root.smoothBass * 0.16
                }
            }

            OpacityMask {
                anchors.fill: parent
                source: auraSource
                maskSource: cardClipMask
                opacity: root.isPlaying ? (0.22 + root.smoothBass * 0.08) : 0.10
                Behavior on opacity { NumberAnimation { duration: 280 } }
            }
        }

        // ========================================================
        // FOREGROUND CONTENT LAYOUT
        // ========================================================
        ColumnLayout {
            id: popupCol
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 17 }
            spacing: 12

            // ----------------------------------------------------
            // 1. HEADER BAR
            // ----------------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                // Live status indicator + Header Title
                Row {
                    spacing: 8

                    Rectangle {
                        width: 7
                        height: 7
                        radius: 4
                        anchors.verticalCenter: parent.verticalCenter
                        color: root.isPlaying
                            ? NexaUI.NexaColors.primary
                            : (root.player ? NexaUI.NexaColors.mutedText : NexaUI.NexaColors.borderSubtle)
                        scale: root.isPlaying ? (1.0 + root.smoothBass * 0.35) : 1.0
                        opacity: root.isPlaying ? 1.0 : 0.55

                        Rectangle {
                            anchors.centerIn: parent
                            width: 15
                            height: 15
                            radius: 8
                            color: NexaUI.NexaColors.primary
                            opacity: root.isPlaying ? (0.18 + root.smoothBass * 0.25) : 0.0
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.isPlaying ? "NOW PLAYING" : (root.player ? "PAUSED" : "AUDIO DECK")
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 11
                        font.letterSpacing: 2.2
                        font.weight: Font.DemiBold
                        color: NexaUI.NexaColors.text
                    }
                }

                Item { Layout.fillWidth: true }

                // Active Player Pill (Click to cycle when >1 MPRIS player is active)
                Rectangle {
                    visible: root.player !== null
                    implicitHeight: 24
                    implicitWidth: playerPillRow.implicitWidth + 18
                    Layout.preferredHeight: 24
                    Layout.preferredWidth: implicitWidth
                    radius: NexaUI.NexaTokens.radiusPill
                    color: playerPillMa.containsMouse
                        ? NexaUI.NexaColors.surfaceContainerHighest
                        : NexaUI.NexaColors.surfaceContainerHigh
                    border.width: 1
                    border.color: playerPillMa.containsMouse
                        ? NexaUI.NexaColors.border
                        : NexaUI.NexaColors.borderSubtle
                    Behavior on color { ColorAnimation { duration: 120 } }

                    RowLayout {
                        id: playerPillRow
                        anchors.centerIn: parent
                        spacing: 6

                        Text {
                            text: root.playerIconFor(root.cleanPlayerName)
                            font.family: NexaUI.NexaTypography.familyIcon
                            font.pixelSize: 12
                            color: NexaUI.NexaColors.primary
                        }

                        Text {
                            text: root.cleanPlayerName
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: NexaUI.NexaColors.text
                        }

                        Text {
                            visible: root.playerList.length > 1
                            text: (root.playerIndex + 1) + "/" + root.playerList.length + " ⇄"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            color: NexaUI.NexaColors.primary
                        }
                    }

                    MouseArea {
                        id: playerPillMa
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: root.playerList.length > 1
                        cursorShape: root.playerList.length > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: root.cyclePlayer()
                    }
                }

                // Vinyl / Sleeve View Toggle Pill
                Rectangle {
                    visible: root.player !== null
                    implicitWidth: 26
                    implicitHeight: 24
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 24
                    radius: NexaUI.NexaTokens.radiusSm
                    color: modeMa.containsMouse
                        ? NexaUI.NexaColors.surfaceContainerHighest
                        : NexaUI.NexaColors.surfaceContainerHigh
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle

                    Text {
                        anchors.centerIn: parent
                        text: root.vinylMode ? "󰀥" : "󰋩"
                        font.family: NexaUI.NexaTypography.familyIcon
                        font.pixelSize: 13
                        color: modeMa.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                    }

                    MouseArea {
                        id: modeMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.vinylMode = !root.vinylMode
                    }
                }

                // Close Button
                Rectangle {
                    implicitWidth: 24
                    implicitHeight: 24
                    Layout.preferredWidth: 24
                    Layout.preferredHeight: 24
                    radius: 12
                    color: closeMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 12
                        color: closeMa.containsMouse ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                    }

                    MouseArea {
                        id: closeMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.close()
                    }
                }
            }

            // Hairline Divider
            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: NexaUI.NexaColors.border
                opacity: 0.30
            }

            // ----------------------------------------------------
            // 2A. EMPTY STATE (When no media player is active)
            // ----------------------------------------------------
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 168
                visible: root.player === null

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 10

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: 56
                        implicitHeight: 56
                        Layout.preferredWidth: 56
                        Layout.preferredHeight: 56
                        radius: 28
                        color: NexaUI.NexaColors.surfaceContainerHigh
                        border.width: 1
                        border.color: NexaUI.NexaColors.borderSubtle

                        Text {
                            anchors.centerIn: parent
                            text: "󰎆"
                            font.family: NexaUI.NexaTypography.familyIcon
                            font.pixelSize: 24
                            color: NexaUI.NexaColors.primary
                        }
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Nothing playing right now"
                        font.family: NexaUI.NexaTypography.familyBody
                        font.pixelSize: 14
                        font.weight: Font.Medium
                        color: NexaUI.NexaColors.text
                    }

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        implicitHeight: 30
                        implicitWidth: launchRow.implicitWidth + 24
                        Layout.preferredHeight: 30
                        Layout.preferredWidth: implicitWidth
                        radius: NexaUI.NexaTokens.radiusPill
                        color: launchMa.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHigh
                        border.width: 1
                        border.color: NexaUI.NexaColors.primary
                        Behavior on color { ColorAnimation { duration: 130 } }

                        RowLayout {
                            id: launchRow
                            anchors.centerIn: parent
                            spacing: 6

                            Text {
                                text: "󰐊"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 12
                                color: launchMa.containsMouse ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.primary
                            }

                            Text {
                                text: "Launch Nexatunes"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: launchMa.containsMouse ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text
                            }
                        }

                        MouseArea {
                            id: launchMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Quickshell.execDetached([root.nexatunesBin]);
                                root.close();
                            }
                        }
                    }
                }
            }

            // ----------------------------------------------------
            // 2B. ACTIVE MEDIA DECK BODY
            // ----------------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                visible: root.player !== null
                spacing: 20

                // ================================================
                // LEFT STAGE: DUAL-MODE ARTWORK (Turntable Vinyl / Studio Sleeve)
                // ================================================
                Item {
                    id: artStage
                    implicitWidth: 146
                    implicitHeight: 146
                    Layout.preferredWidth: 146
                    Layout.preferredHeight: 146
                    Layout.alignment: Qt.AlignVCenter
                    scale: artTapMa.pressed ? 0.96 : (1.0 + root.smoothBass * 0.025)
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }

                    // Shared High-Res Album Image source
                    Image {
                        id: sharedAlbumImg
                        anchors.fill: parent
                        source: root.effectiveArtUrl
                        sourceSize: Qt.size(292, 292)
                        asynchronous: true
                        mipmap: true
                        smooth: true
                        fillMode: Image.PreserveAspectCrop
                        visible: false
                    }

                    // ── MODE 1: TURNTABLE VINYL + LIVE 40-RAY FFT HALO ──
                    Item {
                        anchors.fill: parent
                        visible: opacity > 0.01
                        opacity: root.vinylMode ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                        // Live 40-ray Radial Audio Spectrum Ring
                        Repeater {
                            model: 40
                            delegate: Item {
                                required property int index
                                readonly property real deg: (index / 40) * 360
                                readonly property real level: Number(root.radialSpectrum[index] || 0)
                                readonly property real barLen: 4 + level * 11

                                anchors.centerIn: parent
                                width: 2
                                height: 2
                                rotation: deg

                                Rectangle {
                                    width: 2.5
                                    height: parent.barLen
                                    radius: 1.25
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: -(59 + parent.barLen)
                                    color: NexaUI.NexaColors.primary
                                    opacity: root.isPlaying ? (0.28 + parent.level * 0.72) : 0.18
                                    antialiasing: true
                                }
                            }
                        }

                        // Spinning Vinyl Platter (continuous angle, stops smoothly in place!)
                        Item {
                            id: vinylDisc
                            anchors.centerIn: parent
                            width: 112
                            height: 112
                            rotation: root.discAngle

                            // Base obsidian vinyl platter
                            Rectangle {
                                anchors.fill: parent
                                radius: 56
                                color: NexaUI.NexaColors.surfaceContainerLowest
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.12)
                            }

                            Rectangle {
                                id: vinylCircleMask
                                anchors.fill: parent
                                radius: 56
                                visible: false
                            }

                            OpacityMask {
                                anchors.fill: parent
                                source: sharedAlbumImg
                                maskSource: vinylCircleMask
                                visible: sharedAlbumImg.status === Image.Ready
                            }

                            // Fallback icon when no cover art exists
                            Text {
                                anchors.centerIn: parent
                                visible: sharedAlbumImg.status !== Image.Ready
                                text: "󰀥"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 38
                                color: NexaUI.NexaColors.mutedText
                                opacity: 0.45
                            }

                            // Concentric vinyl micro-grooves
                            Repeater {
                                model: [50, 41, 32, 23]
                                delegate: Rectangle {
                                    required property int modelData
                                    anchors.centerIn: parent
                                    width: modelData * 2
                                    height: modelData * 2
                                    radius: modelData
                                    color: "transparent"
                                    border.width: 1
                                    border.color: Qt.rgba(0, 0, 0, 0.26)
                                }
                            }

                            // Center metallic spindle & hub
                            Rectangle {
                                anchors.centerIn: parent
                                width: 28
                                height: 28
                                radius: 14
                                color: NexaUI.NexaColors.surface
                                border.width: 1.5
                                border.color: NexaUI.NexaColors.border

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 8
                                    height: 8
                                    radius: 4
                                    color: NexaUI.NexaColors.primary
                                    opacity: root.isPlaying ? 0.9 : 0.45
                                }
                            }
                        }

                        // Non-rotating diagonal vinyl sheen highlight
                        Rectangle {
                            anchors.centerIn: parent
                            width: 112
                            height: 112
                            radius: 56
                            rotation: -35
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.0) }
                                GradientStop { position: 0.46; color: Qt.rgba(1, 1, 1, 0.09) }
                                GradientStop { position: 0.54; color: Qt.rgba(1, 1, 1, 0.09) }
                                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                            }
                        }

                        // Minimalist Studio Tonearm (pivots onto vinyl when playing)
                        Item {
                            id: tonearmPivot
                            x: parent.width - 24
                            y: 12
                            width: 14
                            height: 14
                            transformOrigin: Item.Center
                            rotation: root.isPlaying ? 24 : 3
                            Behavior on rotation {
                                NumberAnimation { duration: 360; easing.type: Easing.InOutCubic }
                            }

                            // Arm shaft
                            Rectangle {
                                x: 6
                                y: 7
                                width: 2
                                height: 52
                                radius: 1
                                color: NexaUI.NexaColors.mutedText
                                opacity: 0.85
                                antialiasing: true

                                // Headshell stylus tip
                                Rectangle {
                                    width: 6
                                    height: 9
                                    radius: 2
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: parent.height - 3
                                    rotation: 16
                                    color: root.isPlaying ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                }
                            }

                            // Pivot base cap
                            Rectangle {
                                anchors.fill: parent
                                radius: 7
                                color: NexaUI.NexaColors.surfaceContainerHighest
                                border.width: 1.5
                                border.color: NexaUI.NexaColors.border
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 4
                                    height: 4
                                    radius: 2
                                    color: NexaUI.NexaColors.primary
                                }
                            }
                        }
                    }

                    // ── MODE 2: CRISP STUDIO ALBUM SLEEVE ──
                    Item {
                        anchors.centerIn: parent
                        width: 132
                        height: 132
                        visible: opacity > 0.01
                        opacity: root.vinylMode ? 0.0 : 1.0
                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                        // Bass-reactive ambient glow behind sleeve
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -3
                            radius: NexaUI.NexaTokens.radiusMd + 3
                            color: NexaUI.NexaColors.primary
                            opacity: root.isPlaying ? (0.14 + root.smoothBass * 0.24) : 0.0
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: NexaUI.NexaTokens.radiusMd
                            color: NexaUI.NexaColors.surfaceContainerLow
                        }

                        Rectangle {
                            id: sleeveMask
                            anchors.fill: parent
                            radius: NexaUI.NexaTokens.radiusMd
                            visible: false
                        }

                        OpacityMask {
                            anchors.fill: parent
                            source: sharedAlbumImg
                            maskSource: sleeveMask
                            visible: sharedAlbumImg.status === Image.Ready
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: sharedAlbumImg.status !== Image.Ready
                            text: "󰎆"
                            font.family: NexaUI.NexaTypography.familyIcon
                            font.pixelSize: 40
                            color: NexaUI.NexaColors.mutedText
                            opacity: 0.45
                        }

                        // Crisp inner glass rim
                        Rectangle {
                            anchors.fill: parent
                            radius: NexaUI.NexaTokens.radiusMd
                            color: "transparent"
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.16)
                        }

                        // Floating live mini-EQ badge on bottom-left of sleeve
                        Rectangle {
                            visible: root.isPlaying
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            anchors.margins: 8
                            height: 20
                            width: 32
                            radius: 10
                            color: Qt.rgba(0, 0, 0, 0.58)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.14)

                            Row {
                                anchors.centerIn: parent
                                spacing: 2.5
                                height: 11

                                Repeater {
                                    model: 4
                                    delegate: Rectangle {
                                        required property int index
                                        readonly property real v: Number(root.timelineSpectrum[index * 5 + 4] || 0.2)
                                        width: 2.5
                                        height: Math.max(3, Math.round(v * 11))
                                        radius: 1.25
                                        anchors.bottom: parent.bottom
                                        color: NexaUI.NexaColors.primary
                                    }
                                }
                            }
                        }
                    }

                    // Click artwork to toggle between Turntable Vinyl & Studio Sleeve
                    MouseArea {
                        id: artTapMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.vinylMode = !root.vinylMode
                    }
                }

                // ================================================
                // RIGHT STAGE: TRACK METADATA, LIVE WAVEFORM SCRUBBER & CONTROLS
                // ================================================
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 9

                    // 1. Track Title & Artist · Album (with clean auto-marquee)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        Item {
                            Layout.fillWidth: true
                            implicitHeight: titleText.implicitHeight
                            clip: true

                            Text {
                                id: titleText
                                text: root.trackTitle !== "" ? root.trackTitle : "Unknown Track"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 18
                                font.weight: Font.DemiBold
                                color: NexaUI.NexaColors.text
                                readonly property real overflow: Math.max(0, implicitWidth - parent.width)
                                x: 0

                                SequentialAnimation on x {
                                    running: root.visible && titleText.overflow > 3
                                    loops: Animation.Infinite
                                    PauseAnimation { duration: 1500 }
                                    NumberAnimation {
                                        to: -titleText.overflow
                                        duration: Math.max(1600, titleText.overflow * 34)
                                        easing.type: Easing.InOutSine
                                    }
                                    PauseAnimation { duration: 1400 }
                                    NumberAnimation {
                                        to: 0
                                        duration: Math.max(1600, titleText.overflow * 34)
                                        easing.type: Easing.InOutSine
                                    }
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            implicitHeight: artistText.implicitHeight
                            clip: true

                            Text {
                                id: artistText
                                text: {
                                    const a = root.trackArtist !== "" ? root.trackArtist : "Unknown Artist";
                                    const alb = root.trackAlbum;
                                    return (alb && alb !== "" && alb !== root.trackTitle)
                                        ? (a + "  ·  " + alb)
                                        : a;
                                }
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                color: NexaUI.NexaColors.mutedText
                                readonly property real overflow: Math.max(0, implicitWidth - parent.width)
                                x: 0

                                SequentialAnimation on x {
                                    running: root.visible && artistText.overflow > 3
                                    loops: Animation.Infinite
                                    PauseAnimation { duration: 1700 }
                                    NumberAnimation {
                                        to: -artistText.overflow
                                        duration: Math.max(1600, artistText.overflow * 34)
                                        easing.type: Easing.InOutSine
                                    }
                                    PauseAnimation { duration: 1500 }
                                    NumberAnimation {
                                        to: 0
                                        duration: Math.max(1600, artistText.overflow * 34)
                                        easing.type: Easing.InOutSine
                                    }
                                }
                            }
                        }
                    }

                    // 2. Interactive Live Audio Spectrum Waveform Scrubber
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Item {
                            id: seekWaveBox
                            Layout.fillWidth: true
                            height: 32

                            readonly property bool canSeekNow: !!(root.player && root.trackLen > 0 && (root.player.canSeek || root.player.positionSupported))
                            readonly property real ratio: root.trackLen > 0
                                ? Math.max(0, Math.min(1, root.shownPos / root.trackLen))
                                : 0
                            readonly property real hoverRatio: seekWaveMouse.containsMouse
                                ? Math.max(0, Math.min(1, seekWaveMouse.mouseX / Math.max(1, width)))
                                : -1

                            // 32-Bar Live Spectrum Waveform Rail
                            Row {
                                id: waveBarsRow
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                height: 24
                                spacing: Math.max(2, (seekWaveBox.width - 32 * 4) / 31)

                                Repeater {
                                    model: 32
                                    delegate: Item {
                                        required property int index
                                        width: 4
                                        height: 24

                                        readonly property real barFrac: (index + 0.5) / 32.0
                                        readonly property bool isPlayed: barFrac <= seekWaveBox.ratio
                                        readonly property bool isHoverPreview: seekWaveBox.hoverRatio >= 0
                                            && ((barFrac <= seekWaveBox.hoverRatio && barFrac > seekWaveBox.ratio)
                                                || (barFrac >= seekWaveBox.hoverRatio && barFrac <= seekWaveBox.ratio))
                                        readonly property real amp: Number(root.timelineSpectrum[index] || 0.14)
                                        readonly property real barH: Math.max(4, Math.round(4 + amp * (seekWaveMouse.containsMouse || root.seeking ? 19 : 16)))

                                        Rectangle {
                                            width: 3.5
                                            height: parent.barH
                                            radius: 1.75
                                            anchors.centerIn: parent
                                            color: parent.isPlayed
                                                ? NexaUI.NexaColors.primary
                                                : (parent.isHoverPreview
                                                    ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.50)
                                                    : NexaUI.NexaColors.surfaceContainerHighest)
                                            opacity: parent.isPlayed ? 0.96 : 0.72
                                            antialiasing: true
                                            Behavior on color { ColorAnimation { duration: 90 } }
                                        }
                                    }
                                }
                            }

                            // Glowing playhead cursor line on hover / scrub
                            Rectangle {
                                visible: seekWaveBox.canSeekNow && (seekWaveMouse.containsMouse || root.seeking)
                                width: 3
                                height: 26
                                radius: 1.5
                                anchors.verticalCenter: parent.verticalCenter
                                x: Math.max(0, Math.min(parent.width - width, parent.width * seekWaveBox.ratio - width / 2))
                                color: NexaUI.NexaColors.text
                                border.width: 1
                                border.color: NexaUI.NexaColors.primary
                            }

                            // Hover / Scrub Time-Preview Floating Pill
                            Rectangle {
                                id: hoverTimeTooltip
                                visible: seekWaveBox.canSeekNow && (seekWaveMouse.containsMouse || root.seeking)
                                z: 5
                                height: 18
                                width: hoverTimeLbl.implicitWidth + 12
                                radius: 9
                                y: -14
                                x: {
                                    const targetFrac = root.seeking ? seekWaveBox.ratio : Math.max(0, seekWaveBox.hoverRatio);
                                    return Math.max(0, Math.min(parent.width - width, parent.width * targetFrac - width / 2));
                                }
                                color: NexaUI.NexaColors.primary
                                opacity: 0.96

                                Text {
                                    id: hoverTimeLbl
                                    anchors.centerIn: parent
                                    text: root.formatTime((root.seeking ? seekWaveBox.ratio : Math.max(0, seekWaveBox.hoverRatio)) * root.trackLen)
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.onPrimary
                                }
                            }

                            MouseArea {
                                id: seekWaveMouse
                                anchors.fill: parent
                                enabled: seekWaveBox.canSeekNow
                                hoverEnabled: true
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

                                function updateSeekAt(mx) {
                                    if (!seekWaveBox.canSeekNow) return;
                                    const r = Math.max(0, Math.min(1, mx / Math.max(1, width)));
                                    root.seekPos = r * root.trackLen;
                                }

                                onPressed: mouse => {
                                    root.seeking = true;
                                    updateSeekAt(mouse.x);
                                }
                                onPositionChanged: mouse => {
                                    if (pressed && root.seeking) updateSeekAt(mouse.x);
                                }
                                onReleased: mouse => {
                                    if (root.seeking && seekWaveBox.canSeekNow) {
                                        updateSeekAt(mouse.x);
                                        root.commitSeekTo(root.seekPos);
                                    }
                                    root.seeking = false;
                                }
                                onCanceled: root.seeking = false
                            }
                        }

                        // Elapsed & Total / Remaining Timestamps
                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                text: root.formatTime(root.shownPos)
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                color: NexaUI.NexaColors.mutedText
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                text: root.trackLen > 0
                                    ? (root.showRemainingTime
                                        ? ("-" + root.formatTime(Math.max(0, root.trackLen - root.shownPos)))
                                        : root.formatTime(root.trackLen))
                                    : "LIVE"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                color: durToggleMa.containsMouse ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText

                                MouseArea {
                                    id: durToggleMa
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.showRemainingTime = !root.showRemainingTime
                                }
                            }
                        }
                    }

                    // 3. Symmetrical Studio Transport Bar (Shuffle | Prev | Play/Pause | Next | Loop)
                    Row {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 10

                        // Shuffle Toggle Pill
                        Rectangle {
                            width: 32
                            height: 32
                            radius: 16
                            anchors.verticalCenter: parent.verticalCenter
                            color: root.effectiveShuffle
                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.20)
                                : (shufMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent")
                            border.width: root.effectiveShuffle ? 1 : 0
                            border.color: NexaUI.NexaColors.primary

                            Text {
                                anchors.centerIn: parent
                                text: "󰒝"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 14
                                color: root.effectiveShuffle
                                    ? NexaUI.NexaColors.primary
                                    : (shufMa.containsMouse ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText)
                            }

                            MouseArea {
                                id: shufMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleShuffle()
                            }
                        }

                        // Previous Track
                        Rectangle {
                            width: 38
                            height: 32
                            radius: 16
                            anchors.verticalCenter: parent.verticalCenter
                            color: prevMa.pressed
                                ? NexaUI.NexaColors.surfaceContainerHighest
                                : (prevMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : NexaUI.NexaColors.surfaceContainerLow)
                            border.width: 1
                            border.color: prevMa.containsMouse ? NexaUI.NexaColors.border : NexaUI.NexaColors.borderSubtle
                            scale: prevMa.pressed ? 0.93 : 1.0
                            Behavior on scale { NumberAnimation { duration: 80 } }

                            Text {
                                anchors.centerIn: parent
                                text: "󰒮"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 15
                                color: NexaUI.NexaColors.text
                            }

                            MouseArea {
                                id: prevMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.goPrev()
                            }
                        }

                        // Hero Play / Pause Pill
                        Rectangle {
                            width: 56
                            height: 34
                            radius: 17
                            anchors.verticalCenter: parent.verticalCenter
                            color: NexaUI.NexaColors.primary
                            scale: playMa.pressed ? 0.93 : (playMa.containsMouse ? 1.03 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }

                            // Beat-reactive outer halo
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -3
                                radius: 20
                                color: "transparent"
                                border.width: 1.5
                                border.color: NexaUI.NexaColors.primary
                                opacity: root.isPlaying ? (0.18 + root.smoothBass * 0.45) : 0.0
                            }

                            Text {
                                anchors.centerIn: parent
                                text: root.isPlaying ? "󰏤" : "󰐊"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 17
                                color: NexaUI.NexaColors.onPrimary
                            }

                            MouseArea {
                                id: playMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.playPause()
                            }
                        }

                        // Next Track
                        Rectangle {
                            width: 38
                            height: 32
                            radius: 16
                            anchors.verticalCenter: parent.verticalCenter
                            color: nextMa.pressed
                                ? NexaUI.NexaColors.surfaceContainerHighest
                                : (nextMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : NexaUI.NexaColors.surfaceContainerLow)
                            border.width: 1
                            border.color: nextMa.containsMouse ? NexaUI.NexaColors.border : NexaUI.NexaColors.borderSubtle
                            scale: nextMa.pressed ? 0.93 : 1.0
                            Behavior on scale { NumberAnimation { duration: 80 } }

                            Text {
                                anchors.centerIn: parent
                                text: "󰒭"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 15
                                color: NexaUI.NexaColors.text
                            }

                            MouseArea {
                                id: nextMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.goNext()
                            }
                        }

                        // Loop Cycle Pill (None -> Playlist -> Track)
                        Rectangle {
                            width: 32
                            height: 32
                            radius: 16
                            anchors.verticalCenter: parent.verticalCenter
                            readonly property bool loopOn: root.effectiveLoop !== "None"
                            color: loopOn
                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.20)
                                : (loopMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent")
                            border.width: loopOn ? 1 : 0
                            border.color: NexaUI.NexaColors.primary

                            Text {
                                anchors.centerIn: parent
                                text: root.effectiveLoop === "Track" ? "󰑘" : "󰑖"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 14
                                color: parent.loopOn
                                    ? NexaUI.NexaColors.primary
                                    : (loopMa.containsMouse ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText)
                            }

                            MouseArea {
                                id: loopMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.cycleLoop()
                            }
                        }
                    }
                }
            }
        }
    }
}
