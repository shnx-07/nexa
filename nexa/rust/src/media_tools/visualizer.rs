use serde::Serialize;
use std::env;
use std::io::{BufRead, BufReader, Write};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::Duration;

#[derive(Debug, Clone, Serialize)]
pub struct VisualizerFrame {
    pub energy: f32,
    pub bass: f32,
    pub mid: f32,
    pub treble: f32,
    pub is_beat: bool,
    pub amp: f32,
    pub speed: f32,
    pub wave_profile: Vec<f32>,
    pub bars: Vec<f32>,
}

impl Default for VisualizerFrame {
    fn default() -> Self {
        Self {
            energy: 0.0,
            bass: 0.0,
            mid: 0.0,
            treble: 0.0,
            is_beat: false,
            amp: 0.0,
            speed: 1.0,
            wave_profile: vec![0.0; 12],
            bars: vec![0.0; 48],
        }
    }
}

pub fn config_path() -> PathBuf {
    let home = env::var("HOME").unwrap_or_else(|_| ".".to_string());
    PathBuf::from(home)
        .join(".config")
        .join("nexa")
        .join("config")
        .join("cava.conf")
}

pub fn handle_cli(args: &[String]) {
    let mode = args.first().map(|s| s.as_str()).unwrap_or("stream");
    match mode {
        "stream" => run_stream(),
        "get" | "snapshot" => {
            let frame = VisualizerFrame::default();
            if let Ok(json) = serde_json::to_string(&frame) {
                println!("{json}");
            }
        }
        _ => {
            eprintln!("Usage: nexad visualizer [stream|get]");
        }
    }
}

fn spawn_cava(conf: &PathBuf) -> Option<Child> {
    Command::new("cava")
        .arg("-p")
        .arg(conf)
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()
}

pub fn run_stream() {
    let conf = config_path();
    let stdout = std::io::stdout();
    let mut out = stdout.lock();

    let mut bass_ema: f32 = 0.0;
    let mut wave_amp: f32 = 0.0;
    let mut silent_frames: u32 = 0;
    let mut smoothed_bars = vec![0.0f32; 48];
    let mut smoothed_wave = vec![0.0f32; 12];

    loop {
        let mut child = match spawn_cava(&conf) {
            Some(c) => c,
            None => {
                let default_frame = VisualizerFrame::default();
                if let Ok(json) = serde_json::to_string(&default_frame) {
                    if writeln!(out, "{json}").is_err() || out.flush().is_err() {
                        return;
                    }
                }
                thread::sleep(Duration::from_millis(500));
                continue;
            }
        };

        let stdout_handle = match child.stdout.take() {
            Some(h) => h,
            None => {
                let _ = child.kill();
                let _ = child.wait();
                thread::sleep(Duration::from_millis(500));
                continue;
            }
        };

        let reader = BufReader::new(stdout_handle);
        let mut pipe_closed = false;

    for line_res in reader.lines() {
        let line = match line_res {
            Ok(l) => l,
            Err(_) => break,
        };

        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }

        // Parse raw mono spectrum bins (low -> mid -> high) with acoustic curve
        // and gentle high-frequency tilt compensation so vocals & hi-hats read clearly
        let mut raw_bins = Vec::with_capacity(64);
        let mut total_raw: f32 = 0.0;
        let parts: Vec<&str> = trimmed.split(';').filter(|p| !p.is_empty()).collect();
        let bin_total = parts.len().max(1);

        for (idx, part) in parts.into_iter().enumerate() {
            if let Ok(val) = part.parse::<u16>() {
                let norm = (val as f32 / 1000.0).clamp(0.0, 1.0);
                let freq_frac = if bin_total > 1 {
                    idx as f32 / (bin_total - 1) as f32
                } else {
                    0.0
                };
                // Natural music rolls off ~3-6 dB/oct; gentle tilt keeps vocals & treble balanced with bass
                let eq_tilt = 1.0 + 0.32 * freq_frac;
                let curved = (norm.powf(0.78) * 1.45 * eq_tilt).clamp(0.0, 1.0);
                raw_bins.push(curved);
                total_raw += curved;
            }
        }

        if raw_bins.is_empty() {
            continue;
        }

        // Check if truly silent (less than 0.005 total energy)
        if total_raw < 0.02 {
            silent_frames += 1;
            if silent_frames > 20 {
                // Decay wave smoothly to 0
                wave_amp *= 0.85;
                if wave_amp < 0.05 {
                    wave_amp = 0.0;
                }
                // When silent, emit a clean idle frame every 15 frames and sleep 40ms to keep CPU at near-0%
                smoothed_bars.fill(0.0);
                smoothed_wave.fill(0.0);
                if silent_frames % 15 == 0 {
                    let idle = VisualizerFrame {
                        energy: 0.0,
                        bass: 0.0,
                        mid: 0.0,
                        treble: 0.0,
                        is_beat: false,
                        amp: (wave_amp * 100.0).round() / 100.0,
                        speed: 1.0,
                        wave_profile: vec![0.0; 12],
                        bars: vec![0.0; 48],
                    };
                    if let Ok(json) = serde_json::to_string(&idle) {
                        let _ = writeln!(out, "{json}");
                        let _ = out.flush();
                    }
                }
                thread::sleep(Duration::from_millis(30));
                continue;
            }
        } else {
            silent_frames = 0;
        }

        // Frequency band split (mono 30 Hz - 18 kHz logarithmic bins):
        // Sub-bass & Bass (~30-250 Hz: first ~33% of log bins)
        let bass_count = (raw_bins.len() / 3).max(1);
        let bass_sum: f32 = raw_bins[0..bass_count].iter().sum();
        let bass = (bass_sum / bass_count as f32).clamp(0.0, 1.0);

        // Mids & Vocals (~250 Hz - 4 kHz: next ~44% of log bins)
        let mid_end = (bass_count + (raw_bins.len() * 44 / 100)).min(raw_bins.len());
        let mid_count = mid_end - bass_count;
        let mid_sum: f32 = if mid_count > 0 { raw_bins[bass_count..mid_end].iter().sum() } else { 0.0 };
        let mid = if mid_count > 0 { (mid_sum / mid_count as f32).clamp(0.0, 1.0) } else { 0.0 };

        // Treble & Highs (remaining bins)
        let treble_count = raw_bins.len() - mid_end;
        let treble_sum: f32 = if treble_count > 0 { raw_bins[mid_end..].iter().sum() } else { 0.0 };
        let treble = if treble_count > 0 { (treble_sum / treble_count as f32).clamp(0.0, 1.0) } else { 0.0 };

        // Weighted acoustic energy
        let energy = (bass * 0.55 + mid * 0.30 + treble * 0.15).clamp(0.0, 1.0);

        // Beat transient detector
        bass_ema = bass_ema * 0.80 + bass * 0.20;
        let is_beat = bass > (bass_ema * 1.25) && bass > 0.18;

        // Wave dynamic amplitude (smooth scaling between 3.0 and 8.5 pixels)
        let target_amp = if energy > 0.03 {
            (3.0 + energy * 5.5).clamp(3.0, 8.5)
        } else {
            0.0
        };

        if target_amp > wave_amp {
            wave_amp = wave_amp * 0.35 + target_amp * 0.65;
        } else {
            wave_amp = wave_amp * 0.88 + target_amp * 0.12;
        }

        // Dynamic bead drift speed multiplier
        let speed = 1.0 + (energy * 0.70).clamp(0.0, 0.70);

        // Resample to 48 high-precision bars (Bass left -> Vocals middle -> Treble right)
        // with linear interpolation and fluid asymmetric attack/decay (no 0.01 stair-stepping)
        let target_bars_count = 48;
        let mut bars = Vec::with_capacity(target_bars_count);
        let last_src = raw_bins.len().saturating_sub(1) as f32;
        for i in 0..target_bars_count {
            let pos = if target_bars_count > 1 {
                (i as f32 / (target_bars_count - 1) as f32) * last_src
            } else {
                0.0
            };
            let i0 = (pos.floor() as usize).min(raw_bins.len().saturating_sub(1));
            let i1 = (i0 + 1).min(raw_bins.len().saturating_sub(1));
            let frac = pos - i0 as f32;
            let interp = raw_bins[i0] * (1.0 - frac) + raw_bins[i1] * frac;
            let prev_bin = raw_bins[i0.saturating_sub(1)];
            let next_bin = raw_bins[(i1 + 1).min(raw_bins.len().saturating_sub(1))];
            let target = prev_bin * 0.12 + interp * 0.76 + next_bin * 0.12;

            let cur = smoothed_bars[i];
            let eased = if target > cur {
                cur * 0.42 + target * 0.58
            } else {
                cur * 0.82 + target * 0.18
            };
            smoothed_bars[i] = eased;
            bars.push((eased * 10000.0).round() / 10000.0);
        }

        // 12 dynamic wave profile nodes spanning the full spectrum with fluid smoothing
        let mut wave_profile = Vec::with_capacity(12);
        for i in 0..12 {
            let sample_idx = ((i as f32 / 11.0) * last_src).round() as usize;
            let sample_idx = sample_idx.min(raw_bins.len().saturating_sub(1));
            let target = (raw_bins[sample_idx] * 0.85 + 0.08).clamp(0.0, 1.0);
            let cur = smoothed_wave[i];
            let eased = if target > cur {
                cur * 0.38 + target * 0.62
            } else {
                cur * 0.84 + target * 0.16
            };
            smoothed_wave[i] = eased;
            wave_profile.push((eased * 10000.0).round() / 10000.0);
        }

        let frame = VisualizerFrame {
            energy: (energy * 100.0).round() / 100.0,
            bass: (bass * 100.0).round() / 100.0,
            mid: (mid * 100.0).round() / 100.0,
            treble: (treble * 100.0).round() / 100.0,
            is_beat,
            amp: (wave_amp * 100.0).round() / 100.0,
            speed: (speed * 100.0).round() / 100.0,
            wave_profile,
            bars,
        };

        if let Ok(json) = serde_json::to_string(&frame) {
            if writeln!(out, "{json}").is_err() || out.flush().is_err() {
                pipe_closed = true;
                break;
            }
        }
    }

    // Clean exit of child
    let _ = child.kill();
    let _ = child.wait();

    if pipe_closed {
        return;
    }

    thread::sleep(Duration::from_millis(300));
}
}
