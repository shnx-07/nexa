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
    pub aura_energy: f32,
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
            aura_energy: 0.0,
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
    let mut aura_energy: f32 = 0.0;
    let mut silent_frames: u32 = 0;
    let mut smoothed_bars = vec![0.0f32; 48];
    let mut smoothed_wave = vec![0.0f32; 12];

    // Pre-allocated reusable hot-loop buffers (zero per-frame heap churn at 90 Hz)
    let mut line_buf = String::with_capacity(512);
    let mut raw_bins: Vec<f32> = Vec::with_capacity(64);
    let mut raw_u16: Vec<u16> = Vec::with_capacity(64);
    let mut json_buf: Vec<u8> = Vec::with_capacity(1024);
    let mut out_bars = vec![0.0f32; 48];
    let mut out_wave = vec![0.0f32; 12];

    const THR: f32 = 0.015;
    const INV_THR: f32 = 1.0 / (1.0 - THR);
    const GAMMA: f32 = 1.05;

    let idle_frame = VisualizerFrame::default();

    loop {
        let mut child = match spawn_cava(&conf) {
            Some(c) => c,
            None => {
                json_buf.clear();
                if serde_json::to_writer(&mut json_buf, &idle_frame).is_ok() {
                    json_buf.push(b'\n');
                    if out.write_all(&json_buf).is_err() || out.flush().is_err() {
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

        let mut reader = BufReader::new(stdout_handle);
        let mut pipe_closed = false;

        loop {
            line_buf.clear();
            match reader.read_line(&mut line_buf) {
                Ok(0) | Err(_) => break,
                Ok(_) => {}
            }

            let trimmed = line_buf.trim();
            if trimmed.is_empty() {
                continue;
            }

            // Parse raw mono spectrum bins into reusable Vec (no Vec<&str> alloc)
            raw_u16.clear();
            for part in trimmed.split(';') {
                if !part.is_empty() {
                    if let Ok(val) = part.parse::<u16>() {
                        raw_u16.push(val);
                    }
                }
            }
            if raw_u16.is_empty() {
                continue;
            }

            raw_bins.clear();
            let mut total_raw: f32 = 0.0;
            let bin_total = raw_u16.len();
            let denom = (bin_total.saturating_sub(1)).max(1) as f32;

            for (idx, &val) in raw_u16.iter().enumerate() {
                let norm = (val as f32 / 1000.0).clamp(0.0, 1.0);
                let freq_frac = if bin_total > 1 { idx as f32 / denom } else { 0.0 };
                let eq_tilt = 1.0 + 0.32 * freq_frac;
                let curved = (norm.powf(0.78) * 1.45 * eq_tilt).clamp(0.0, 1.0);
                raw_bins.push(curved);
                total_raw += curved;
            }

            // Check if truly silent
            if total_raw < 0.02 {
                silent_frames += 1;
                if silent_frames > 20 {
                    wave_amp *= 0.85;
                    if wave_amp < 0.05 {
                        wave_amp = 0.0;
                    }
                    aura_energy *= 0.80;
                    if aura_energy < 0.004 {
                        aura_energy = 0.0;
                    }
                    smoothed_bars.fill(0.0);
                    smoothed_wave.fill(0.0);
                    if silent_frames % 15 == 0 {
                        out_bars.fill(0.0);
                        out_wave.fill(0.0);
                        let idle = VisualizerFrame {
                            energy: 0.0,
                            bass: 0.0,
                            mid: 0.0,
                            treble: 0.0,
                            is_beat: false,
                            amp: (wave_amp * 100.0).round() / 100.0,
                            speed: 1.0,
                            aura_energy: (aura_energy * 10000.0).round() / 10000.0,
                            wave_profile: out_wave.clone(),
                            bars: out_bars.clone(),
                        };
                        json_buf.clear();
                        if serde_json::to_writer(&mut json_buf, &idle).is_ok() {
                            json_buf.push(b'\n');
                            if out.write_all(&json_buf).is_err() || out.flush().is_err() {
                                pipe_closed = true;
                                break;
                            }
                        }
                    }
                    thread::sleep(Duration::from_millis(30));
                    continue;
                }
            } else {
                silent_frames = 0;
            }

            // Frequency band split
            let n_bins = raw_bins.len();
            let bass_count = (n_bins / 3).max(1);
            let bass_sum: f32 = raw_bins[0..bass_count].iter().sum();
            let bass = (bass_sum / bass_count as f32).clamp(0.0, 1.0);

            let mid_end = (bass_count + (n_bins * 44 / 100)).min(n_bins);
            let mid_count = mid_end - bass_count;
            let mid_sum: f32 = if mid_count > 0 { raw_bins[bass_count..mid_end].iter().sum() } else { 0.0 };
            let mid = if mid_count > 0 { (mid_sum / mid_count as f32).clamp(0.0, 1.0) } else { 0.0 };

            let treble_count = n_bins - mid_end;
            let treble_sum: f32 = if treble_count > 0 { raw_bins[mid_end..].iter().sum() } else { 0.0 };
            let treble = if treble_count > 0 { (treble_sum / treble_count as f32).clamp(0.0, 1.0) } else { 0.0 };

            let energy = (bass * 0.55 + mid * 0.30 + treble * 0.15).clamp(0.0, 1.0);

            // Beat transient detector
            bass_ema = bass_ema * 0.80 + bass * 0.20;
            let is_beat = bass > (bass_ema * 1.25) && bass > 0.18;

            // Wave dynamic amplitude (3.0..8.5)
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

            let speed = 1.0 + (energy * 0.70).clamp(0.0, 0.70);

            // Resample to 48 bars with threshold + gamma + spatial smooth + asymmetric easing in Rust
            let last_src = n_bins.saturating_sub(1);
            let last_src_f = last_src as f32;
            for i in 0..48 {
                let pos = (i as f32 / 47.0) * last_src_f;
                let i0 = (pos.floor() as usize).min(last_src);
                let i1 = (i0 + 1).min(last_src);
                let frac = pos - i0 as f32;
                let interp = raw_bins[i0] * (1.0 - frac) + raw_bins[i1] * frac;
                let prev_bin = raw_bins[i0.saturating_sub(1)];
                let next_bin = raw_bins[(i1 + 1).min(last_src)];
                let spatial = prev_bin * 0.12 + interp * 0.76 + next_bin * 0.12;

                // Apply threshold & gamma natively in Rust (eliminates JS Math.pow per frame!)
                let shaped = if spatial < THR {
                    0.0
                } else {
                    ((spatial - THR) * INV_THR).powf(GAMMA).clamp(0.0, 1.0)
                };

                let cur = smoothed_bars[i];
                let eased = if shaped > cur {
                    cur * 0.34 + shaped * 0.66
                } else {
                    cur * 0.78 + shaped * 0.22
                };
                smoothed_bars[i] = eased;
                out_bars[i] = (eased * 10000.0).round() / 10000.0;
            }

            // Pre-compute smoothed Aura edge energy from first 8 bass bars (removes QML loop + Behavior)
            let aura_target = (out_bars[0..8].iter().sum::<f32>() / 8.0 * 1.45).clamp(0.0, 1.0);
            aura_energy = if aura_target > aura_energy {
                aura_energy * 0.45 + aura_target * 0.55
            } else {
                aura_energy * 0.86 + aura_target * 0.14
            };

            // 12 dynamic wave profile nodes
            for i in 0..12 {
                let sample_idx = ((i as f32 / 11.0) * last_src_f).round() as usize;
                let sample_idx = sample_idx.min(last_src);
                let target = (raw_bins[sample_idx] * 0.85 + 0.08).clamp(0.0, 1.0);
                let cur = smoothed_wave[i];
                let eased = if target > cur {
                    cur * 0.38 + target * 0.62
                } else {
                    cur * 0.84 + target * 0.16
                };
                smoothed_wave[i] = eased;
                out_wave[i] = (eased * 10000.0).round() / 10000.0;
            }

            // Serialize directly into reusable Vec<u8> buffer using borrowed slices via a compact wrapper
            #[derive(Serialize)]
            struct FrameRef<'a> {
                energy: f32,
                bass: f32,
                mid: f32,
                treble: f32,
                is_beat: bool,
                amp: f32,
                speed: f32,
                aura_energy: f32,
                wave_profile: &'a [f32],
                bars: &'a [f32],
            }

            let frame_ref = FrameRef {
                energy: (energy * 100.0).round() / 100.0,
                bass: (bass * 100.0).round() / 100.0,
                mid: (mid * 100.0).round() / 100.0,
                treble: (treble * 100.0).round() / 100.0,
                is_beat,
                amp: (wave_amp * 100.0).round() / 100.0,
                speed: (speed * 100.0).round() / 100.0,
                aura_energy: (aura_energy * 10000.0).round() / 10000.0,
                wave_profile: &out_wave,
                bars: &out_bars,
            };

            json_buf.clear();
            if serde_json::to_writer(&mut json_buf, &frame_ref).is_ok() {
                json_buf.push(b'\n');
                if out.write_all(&json_buf).is_err() || out.flush().is_err() {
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
