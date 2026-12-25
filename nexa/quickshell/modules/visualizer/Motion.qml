pragma ComponentBehavior: Bound
import QtQuick
import "Singletons"
import "lib/spectrum.js" as SpectrumMath

// The spectrum's motion, kept apart from its drawing: cava's bands (or the
// monitor waveform, for the scope) become eased levels, falling peaks, an "is
// music playing" signal and a rotation. Nothing here knows what a look looks
// like.
//
// One Timer drives it at the configured rate rather than vsync. On silence it
// briefly eases into the chosen rest shape, then stops and leaves that shape
// still. The adaptive tier lowers the live rate under sustained overrun without
// shedding effects.
Item {
    id: motion

    // the look being drawn: only the scope reads a waveform instead of bands.
    property string style: "bars"
    property bool active: true
    // the instance being eased; every per-viz knob is read from here, the budget
    // (fps/adaptive) and master switch stay global on Config.
    required property VizItem cfg

    readonly property bool scope: motion.style === "line"
    readonly property int bands: motion.scope
        ? Math.max(16, Math.min(128, motion.cfg.bars * 2))
        : Math.max(4, Math.min(128, motion.cfg.bars))

    // --- outputs -----------------------------------------------------------
    property var levels: []
    property var velocities: []
    property var peaks: []
    readonly property real energy: motion.maxLevel
    // Master fade. With the idle wave off, the picture releases with the
    // activity signal so a fixed-baseline look (the ring, the orb) clears on
    // silence instead of freezing when the Timer stops.
    readonly property real fade: motion.wantIdleWave ? 1
        : Math.max(0, Math.min(1, (motion.activity - 0.02) / 0.25))
    property real spinDeg: 0

    property real activity: 0
    property real idlePhase: 0
    property real maxLevel: 0

    // --- budget ------------------------------------------------------------
    property real govOverrun: 1
    property int govTier: 0
    property real govSince: 0
    readonly property bool govOn: Config.adaptive
    readonly property int fps: {
        if (!motion.govOn || motion.govTier === 0)
            return Config.fps;
        return motion.govTier === 1 ? Math.min(Config.fps, 30) : Math.min(Config.fps, 24);
    }

    readonly property bool sourceSounding: !Spectrum.silent
        || (motion.scope && !Waveform.silent)
    readonly property bool sounding: motion.sourceSounding || motion.activity > 0.02
    readonly property bool hardFrozen: Performance.visualizerHardFrozen
    readonly property bool wantIdleWave: motion.cfg.idleWave && !motion.hardFrozen
    readonly property bool wantSpin: motion.cfg.spin > 0 && !motion.hardFrozen
    readonly property bool wantPeaks: motion.cfg.peaks
        && (motion.style === "bars" || motion.style === "segments")
    property bool idleSettled: false
    readonly property bool animating: motion.sourceSounding || motion.activity > 0.02
        || (motion.wantIdleWave ? !motion.idleSettled : motion.maxLevel > 0.004)

    // --- ping-pong reusable buffers (zero per-frame GC allocations) --------
    property var _outA: []
    property var _outB: []
    property var _velA: []
    property var _velB: []
    property var _pkA: []
    property var _pkB: []
    property bool _flip: false

    function rawLevel(i) {
        var l = Spectrum.levels;
        var s = SpectrumMath.srcIndex(i, motion.bands, motion.cfg.mirror);
        var v = (l && s < l.length) ? l[s] : 0;
        // Bars are already threshold/gamma curved in Rust (nexad visualizer stream)
        return Math.min(1, v * motion.cfg.gain);
    }
    function idleLevel(i) {
        return 0.012 + 0.02 * (0.5 + 0.5 * Math.sin(
            SpectrumMath.srcIndex(i, motion.bands, motion.cfg.mirror) * 0.4 + motion.idlePhase));
    }

    FrameAnimation {
        id: ticker
        running: motion.active && motion.animating
        property real accum: 0
        readonly property real targetFps: motion.sourceSounding ? motion.fps : Math.max(20, motion.fps / 2)
        onRunningChanged: if (!ticker.running) ticker.accum = 0;
        onTriggered: {
            var dt = Math.min(0.05, Math.max(0.001, frameTime));
            // Always run every VSync frame when fps >= 60 and audio is sounding
            if (Config.fps >= 60 && motion.sourceSounding) {
                motion.tick(dt);
                return;
            }
            ticker.accum += dt;
            var step = 1 / Math.max(15, ticker.targetFps);
            if (ticker.accum < step)
                return;
            var raw = ticker.accum;
            ticker.accum = 0;
            if (motion.govOn)
                motion.governor(raw, step);
            motion.tick(Math.min(0.05, raw));
        }
    }

    // Climb and descend tiers on a slow average of the overrun, with a dwell, so
    // a single hitch never trips a change and the tier cannot oscillate.
    function governor(raw, asked) {
        // A gap far past the asked interval is a resume, not sustained overrun:
        // counting it would trip a tier the instant animation restarts.
        if (raw > asked * 4)
            return;
        var ratio = Math.min(3, asked > 0 ? raw / asked : 1);
        motion.govOverrun += (ratio - motion.govOverrun) * 0.1;
        var now = Date.now();
        if (now - motion.govSince < 2500)
            return;
        if (motion.govOverrun > 1.6 && motion.govTier < 2) {
            motion.govTier += 1;
            motion.govSince = now;
        } else if (motion.govOverrun < 1.15 && motion.govTier > 0) {
            motion.govTier -= 1;
            motion.govSince = now;
        }
    }

    function tick(dt) {
        var goal = motion.sourceSounding ? 1 : 0;
        if (goal > 0)
            motion.idleSettled = false;
        motion.activity += (goal - motion.activity)
            * (1 - Math.exp(-dt / (goal > motion.activity ? 0.05 : 1.1)));
        if (motion.wantIdleWave && motion.sourceSounding)
            motion.idlePhase += dt * (Math.PI * 2 / 6);
        if (motion.wantSpin && motion.sourceSounding)
            motion.spinDeg = (motion.spinDeg + dt * motion.cfg.spin) % 360;

        if (motion.scope) {
            motion.stepScope(dt);
            return;
        }

        var n = motion.bands;
        var prev = motion.levels;
        var velPrev = motion.velocities;
        var idleAmt = motion.wantIdleWave ? (1 - motion.activity) : 0;
        var sm = Math.max(0, Math.min(1, motion.cfg.smoothing));
        // Silky exponential glide matching BarsWaveform/ShaderVisualizer (no bounce/overshoot jitter)
        var dtRatio = Math.min(3.0, Math.max(0.1, dt / 0.016667));
        var riseBase = 0.56 - 0.24 * sm;   // ~0.44 at default smoothing 0.5
        var fallBase = 0.26 - 0.14 * sm;   // ~0.19 at default smoothing 0.5
        var r = 1.0 - Math.pow(1.0 - riseBase, dtRatio);
        var f = 1.0 - Math.pow(1.0 - fallBase, dtRatio);
        motion._flip = !motion._flip;
        var out = motion._flip ? motion._outA : motion._outB;
        if (!out || out.length !== n) {
            out = new Array(n).fill(0);
            if (motion._flip) motion._outA = out;
            else motion._outB = out;
        }
        var mx = 0;
        var maxDelta = 0;
        for (var i = 0; i < n; i++) {
            var target = motion.activity * motion.rawLevel(i) + idleAmt * motion.idleLevel(i);
            var cur = (prev && i < prev.length) ? prev[i] : 0;
            var diff = target - cur;
            var next;
            if (diff > 0.0002 || diff < -0.0002) {
                next = cur + diff * (diff > 0 ? r : f);
            } else {
                next = target;
            }
            if (next < 0) next = 0;
            else if (next > 1) next = 1;
            out[i] = next;
            var ad = Math.abs(next - target);
            if (ad > maxDelta) maxDelta = ad;
            if (next > mx) mx = next;
        }
        motion.levels = out;
        motion.maxLevel = mx;

        if (motion.wantPeaks) {
            var pk = motion.peaks;
            var np = motion._flip ? motion._pkA : motion._pkB;
            if (!np || np.length !== n) {
                np = new Array(n).fill(0);
                if (motion._flip) motion._pkA = np;
                else motion._pkB = np;
            }
            for (var p = 0; p < n; p++) {
                var pc = (pk && p < pk.length) ? pk[p] - dt * 0.5 : 0;
                np[p] = out[p] > pc ? out[p] : Math.max(0, pc);
            }
            motion.peaks = np;
        } else if (motion.peaks.length) {
            motion.peaks = [];
        }

        if (!motion.sourceSounding && motion.activity < 0.003
                && motion.wantIdleWave && maxDelta < 0.0005) {
            var rest = new Array(n);
            for (var r = 0; r < n; r++)
                rest[r] = motion.idleLevel(r);
            motion.levels = rest;
            motion.peaks = [];
            motion.idleSettled = true;
        }
    }

    // The scope carries the real playback waveform, folded down to the band
    // count and centred on 0.5, the slot the shader reads for it.
    //
    // It normalises against a decaying peak the way cava does internally: a
    // waveform read straight off the monitor is a flat line at any ordinary
    // listening volume, since the samples are a few percent of full scale.
    property real scopePeak: 0.15

    // The scope rests on its centre line, 0.5 per band. An empty array reads as
    // 0 in every slot, the bottom of the trace, and the shader draws that as a
    // full-height zig-zag until music plays (a reload in silence never ticks).
    function restScope() {
        var flat = new Array(motion.bands);
        for (var f = 0; f < motion.bands; f++)
            flat[f] = 0.5;
        motion.levels = flat;
        motion.maxLevel = 0;
    }

    function stepScope(dt) {
        var wav = Waveform.samples;
        var n = motion.bands;
        if (!wav || wav.length < 2 || Waveform.silent) {
            motion.restScope();
            if (!motion.sourceSounding && motion.activity < 0.003)
                motion.idleSettled = true;
            return;
        }
        var folded = SpectrumMath.resample(wav, n);
        var frame = 0;
        for (var j = 0; j < n; j++) {
            var m = Math.abs(folded[j]);
            if (m > frame)
                frame = m;
        }
        motion.scopePeak = Math.max(frame, motion.scopePeak - dt * 0.25);
        var norm = motion.cfg.gain / Math.max(0.02, motion.scopePeak);
        var out = new Array(n);
        var mx = 0;
        for (var i = 0; i < n; i++) {
            var v = Math.tanh(folded[i] * norm * 0.9);
            out[i] = SpectrumMath.scopeMap(v);
            var a = Math.abs(v);
            if (a > mx)
                mx = a;
        }
        motion.levels = out;
        motion.maxLevel = mx;
    }

    onHardFrozenChanged: if (motion.hardFrozen) {
        motion.activity = 0;
        motion.maxLevel = 0;
        if (motion.scope)
            motion.restScope();
        else
            motion.levels = [];
        motion.peaks = [];
    }

    // A stopped Timer must leave a resting picture behind, not the last frame
    // of the music.
    onAnimatingChanged: if (!motion.animating) {
        motion.maxLevel = 0;
        if (motion.peaks.length)
            motion.peaks = [];
    }
    onBandsChanged: {
        if (motion.scope)
            motion.restScope();
        else
            motion.levels = [];
        motion.peaks = [];
    }
    onScopeChanged: if (motion.scope && !motion.animating) motion.restScope()
    Component.onCompleted: if (motion.scope) motion.restScope()
    onWantIdleWaveChanged: motion.idleSettled = false

    // Turning the governor off must not leave a stale cap latched: re-enabling
    // adaptive quality starts clean at the full frame rate.
    onGovOnChanged: if (!motion.govOn) {
        motion.govTier = 0;
        motion.govOverrun = 1;
    }
}
