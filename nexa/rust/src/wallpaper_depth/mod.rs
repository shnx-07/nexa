use image::{GrayImage, ImageReader, Luma, imageops::FilterType};
use openssl::sha::Sha256;
use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use std::{
    collections::VecDeque,
    env, fs,
    io::{Read, Write},
    os::unix::net::UnixStream,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant, UNIX_EPOCH},
};

const WORK_W: usize = 640;
const WORK_H: usize = 360;
const GRID_COLS: usize = 32;
const GRID_ROWS: usize = 18;
const ENGINE_VERSION: u32 = 4;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RecommendedZone {
    pub id: String,
    pub role: String, // "clean_bg" | "hero_occlude"
    pub x_norm: f32,
    pub y_norm: f32,
    pub w_norm: f32,
    pub h_norm: f32,
    pub mean_depth: f32,
    pub occlusion_ratio: f32,
    pub score: f32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DepthAnalysis {
    pub version: u32,
    pub hash: String,
    pub source_path: String,
    pub depth_png: String,
    pub grid_json: String,
    pub cols: usize,
    pub rows: usize,
    pub subject_threshold: f32,
    pub has_distinct_subject: bool,
    pub subject_coverage: f32,
    pub focus_center_x: f32,
    pub focus_center_y: f32,
    pub mean_depth: f32,
    pub depth_contrast: f32,
    pub elapsed_ms: u64,
    pub grid: Vec<f32>,
    pub gradient_grid: Vec<f32>,
    pub recommended_zones: Vec<RecommendedZone>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct CacheStats {
    entries: usize,
    bytes: u64,
    formatted: String,
}

pub fn default_cache_dir() -> PathBuf {
    let home = env::var("HOME").unwrap_or_else(|_| "/tmp".to_string());
    PathBuf::from(home)
        .join(".cache")
        .join("nexa")
        .join("wallpaper_depth")
}

fn format_bytes(bytes: u64) -> String {
    const KB: f64 = 1024.0;
    const MB: f64 = KB * 1024.0;
    let b = bytes as f64;
    if b >= MB {
        format!("{:.1} MB", b / MB)
    } else if b >= KB {
        format!("{:.0} KB", b / KB)
    } else {
        format!("{bytes} B")
    }
}

fn compute_cache_key(path: &Path) -> Result<String, String> {
    let meta = fs::metadata(path).map_err(|e| format!("Cannot stat {}: {e}", path.display()))?;
    let mtime = meta
        .modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let len = meta.len();

    let mut hasher = Sha256::new();
    hasher.update(format!("v{ENGINE_VERSION}:{}:{len}:{mtime}", path.display()).as_bytes());
    let digest = hasher.finish();
    Ok(hex::encode(&digest[..10]))
}

fn is_animated_or_video(path: &Path) -> bool {
    let ext = path
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    matches!(
        ext.as_str(),
        "gif" | "mp4" | "webm" | "mkv" | "mov" | "avi" | "m4v"
    )
}

fn decode_rgb_640x360(path: &Path) -> Result<Vec<u8>, String> {
    if is_animated_or_video(path) {
        return Err("Animated GIF and Video wallpapers bypass 3D static depth".to_string());
    }

    if let Ok(reader) = ImageReader::open(path) {
        if let Ok(guessed) = reader.with_guessed_format() {
            if let Ok(img) = guessed.decode() {
                let rgb = img
                    .resize_exact(WORK_W as u32, WORK_H as u32, FilterType::Triangle)
                    .to_rgb8();
                return Ok(rgb.into_raw());
            }
        }
    }

    let out = Command::new("ffmpeg")
        .args([
            "-v",
            "error",
            "-i",
            &path.to_string_lossy(),
            "-frames:v",
            "1",
            "-vf",
            &format!("scale={WORK_W}:{WORK_H}"),
            "-f",
            "rawvideo",
            "-pix_fmt",
            "rgb24",
            "-",
        ])
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .output()
        .map_err(|e| format!("Failed to decode {}: {e}", path.display()))?;

    if out.status.success() && out.stdout.len() == WORK_W * WORK_H * 3 {
        Ok(out.stdout)
    } else {
        Err(format!("Unsupported static image format: {}", path.display()))
    }
}

#[inline]
fn srgb_to_lab(r8: u8, g8: u8, b8: u8) -> (f32, f32, f32) {
    let lin = |c: u8| -> f32 {
        let v = c as f32 / 255.0;
        if v <= 0.04045 {
            v / 12.92
        } else {
            ((v + 0.055) / 1.055).powf(2.4)
        }
    };
    let r = lin(r8);
    let g = lin(g8);
    let b = lin(b8);

    let x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047;
    let y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b;
    let z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883;

    let f = |t: f32| -> f32 {
        if t > 0.008856 {
            t.cbrt()
        } else {
            7.787 * t + 16.0 / 116.0
        }
    };
    let fx = f(x);
    let fy = f(y);
    let fz = f(z);

    let l = (116.0 * fy - 16.0).clamp(0.0, 100.0);
    let a = 500.0 * (fx - fy);
    let bb = 200.0 * (fy - fz);
    (l, a, bb)
}

fn box_mean(src: &[f32], w: usize, h: usize, radius: usize) -> Vec<f32> {
    let stride = w + 1;
    let mut sat = vec![0.0f64; (w + 1) * (h + 1)];
    for y in 0..h {
        let mut row_sum = 0.0f64;
        for x in 0..w {
            row_sum += src[y * w + x] as f64;
            sat[(y + 1) * stride + (x + 1)] = sat[y * stride + (x + 1)] + row_sum;
        }
    }

    let mut out = vec![0.0f32; w * h];
    out.par_chunks_mut(w).enumerate().for_each(|(y, row)| {
        let y0 = y.saturating_sub(radius);
        let y1 = (y + radius + 1).min(h);
        for x in 0..w {
            let x0 = x.saturating_sub(radius);
            let x1 = (x + radius + 1).min(w);
            let count = ((x1 - x0) * (y1 - y0)) as f64;
            let sum = sat[y1 * stride + x1] + sat[y0 * stride + x0]
                - sat[y0 * stride + x1]
                - sat[y1 * stride + x0];
            row[x] = (sum / count.max(1.0)) as f32;
        }
    });
    out
}

fn guided_filter(guide: &[f32], p: &[f32], w: usize, h: usize, radius: usize, eps: f32) -> Vec<f32> {
    let n = w * h;
    let mean_i = box_mean(guide, w, h, radius);
    let mean_p = box_mean(p, w, h, radius);

    let mut ip = vec![0.0f32; n];
    let mut ii = vec![0.0f32; n];
    ip.par_iter_mut()
        .zip(ii.par_iter_mut())
        .enumerate()
        .for_each(|(idx, (ip_v, ii_v))| {
            let g = guide[idx];
            *ip_v = g * p[idx];
            *ii_v = g * g;
        });

    let mean_ip = box_mean(&ip, w, h, radius);
    let mean_ii = box_mean(&ii, w, h, radius);

    let mut a = vec![0.0f32; n];
    let mut b = vec![0.0f32; n];
    a.par_iter_mut()
        .zip(b.par_iter_mut())
        .enumerate()
        .for_each(|(idx, (a_v, b_v))| {
            let cov_ip = mean_ip[idx] - mean_i[idx] * mean_p[idx];
            let var_i = (mean_ii[idx] - mean_i[idx] * mean_i[idx]).max(0.0);
            let av = cov_ip / (var_i + eps);
            *a_v = av;
            *b_v = mean_p[idx] - av * mean_i[idx];
        });

    let mean_a = box_mean(&a, w, h, radius);
    let mean_b = box_mean(&b, w, h, radius);

    let mut q = vec![0.0f32; n];
    q.par_iter_mut().enumerate().for_each(|(idx, q_v)| {
        *q_v = (mean_a[idx] * guide[idx] + mean_b[idx]).clamp(0.0, 1.0);
    });
    q
}

///Isolates ONLY the main focal subject (character, person, mountain peak, tree, statue, vehicle)
///while keeping background skies, walls, and wide flat surfaces anchored at 0.0!
pub fn estimate_depth(path: &Path, cache_dir: &Path, force: bool) -> Result<DepthAnalysis, String> {
    let t0 = Instant::now();
    let hash = compute_cache_key(path)?;
    let entry_dir = cache_dir.join(&hash);
    let depth_png_path = entry_dir.join("depth.png");
    let grid_json_path = entry_dir.join("depth_grid.json");

    if !force && depth_png_path.is_file() && grid_json_path.is_file() {
        if let Ok(raw) = fs::read_to_string(&grid_json_path) {
            if let Ok(mut cached) = serde_json::from_str::<DepthAnalysis>(&raw) {
                if cached.version == ENGINE_VERSION {
                    cached.elapsed_ms = t0.elapsed().as_millis() as u64;
                    return Ok(cached);
                }
            }
        }
    }

    let raw_rgb = decode_rgb_640x360(path)?;
    fs::create_dir_all(&entry_dir)
        .map_err(|e| format!("Failed to create cache dir {}: {e}", entry_dir.display()))?;

    let n = WORK_W * WORK_H;
    let mut lab_l = vec![0.0f32; n];
    let mut lab_a = vec![0.0f32; n];
    let mut lab_b = vec![0.0f32; n];
    let mut luma = vec![0.0f32; n];

    for i in 0..n {
        let r = raw_rgb[i * 3];
        let g = raw_rgb[i * 3 + 1];
        let b = raw_rgb[i * 3 + 2];
        let (ll, aa, bb) = srgb_to_lab(r, g, b);
        lab_l[i] = ll;
        lab_a[i] = aa;
        lab_b[i] = bb;
        luma[i] = (ll / 100.0).clamp(0.0, 1.0);
    }

    // 1. Sample Perimeter Background Palette Clusters (Top edge, Left edge, Right edge, and Outer Bottom Corners).
    // Note: Center-bottom (22%..78%) is intentionally excluded from background seeds because characters/trees/peaks stand on the bottom center!
    let mut bg_seeds: Vec<(f32, f32, f32)> = Vec::with_capacity(36);
    let sample_patch = |x0: usize, y0: usize, x1: usize, y1: usize| -> (f32, f32, f32) {
        let mut sl = 0.0f64;
        let mut sa = 0.0f64;
        let mut sb = 0.0f64;
        let mut c = 0.0f64;
        for y in y0..y1.min(WORK_H) {
            for x in x0..x1.min(WORK_W) {
                let idx = y * WORK_W + x;
                sl += lab_l[idx] as f64;
                sa += lab_a[idx] as f64;
                sb += lab_b[idx] as f64;
                c += 1.0;
            }
        }
        let d = c.max(1.0);
        ((sl / d) as f32, (sa / d) as f32, (sb / d) as f32)
    };

    // 12 patches along top border
    for k in 0..12 {
        let x0 = k * WORK_W / 12;
        let x1 = (k + 1) * WORK_W / 12;
        bg_seeds.push(sample_patch(x0, 0, x1, 20));
    }
    // 8 patches along left & right borders
    for k in 0..8 {
        let y0 = k * WORK_H / 8;
        let y1 = (k + 1) * WORK_H / 8;
        bg_seeds.push(sample_patch(0, y0, 26, y1));
        bg_seeds.push(sample_patch(WORK_W - 26, y0, WORK_W, y1));
    }
    // Outer-bottom corners (0..16% and 84..100%)
    bg_seeds.push(sample_patch(0, WORK_H - 26, WORK_W * 16 / 100, WORK_H));
    bg_seeds.push(sample_patch(WORK_W * 84 / 100, WORK_H - 26, WORK_W, WORK_H));

    // 2. Perceptual Color + Luminance Sobel Edge Barrier Map
    let mut edge_barrier = vec![0.0f32; n];
    edge_barrier
        .par_chunks_mut(WORK_W)
        .enumerate()
        .for_each(|(y, row)| {
            let ym = y.saturating_sub(1);
            let yp = (y + 1).min(WORK_H - 1);
            for x in 0..WORK_W {
                let xm = x.saturating_sub(1);
                let xp = (x + 1).min(WORK_W - 1);
                let dlx = lab_l[y * WORK_W + xp] - lab_l[y * WORK_W + xm];
                let dly = lab_l[yp * WORK_W + x] - lab_l[ym * WORK_W + x];
                let dax = lab_a[y * WORK_W + xp] - lab_a[y * WORK_W + xm];
                let day = lab_a[yp * WORK_W + x] - lab_a[ym * WORK_W + x];
                let dbx = lab_b[y * WORK_W + xp] - lab_b[y * WORK_W + xm];
                let dby = lab_b[yp * WORK_W + x] - lab_b[ym * WORK_W + x];
                let mag = (dlx * dlx + dly * dly + 0.65 * (dax * dax + day * day + dbx * dbx + dby * dby)).sqrt();
                row[x] = (mag / 42.0).clamp(0.0, 1.0);
            }
        });

    let detail_local = box_mean(&edge_barrier, WORK_W, WORK_H, 6);

    // 3. Geodesic Border-Connected Backgroundness (4-sweep fast Eikonal propagation from perimeter!)
    // Measures cumulative Lab edge cost to reach any pixel from the outer background frame.
    // Smooth skies, walls, gradients, and open water stay near cost 0; crossing a character/mountain/tree silhouette jumps high!
    let mut geo_cost = vec![1e6f32; n];
    for x in 0..WORK_W {
        geo_cost[x] = 0.0; // top edge
        if x < WORK_W * 15 / 100 || x > WORK_W * 85 / 100 {
            geo_cost[(WORK_H - 1) * WORK_W + x] = 0.0; // outer bottom corners
        }
    }
    for y in 0..WORK_H {
        geo_cost[y * WORK_W] = 0.0;
        geo_cost[y * WORK_W + (WORK_W - 1)] = 0.0;
    }

    let step_cost = |i1: usize, i2: usize| -> f32 {
        let dl = lab_l[i1] - lab_l[i2];
        let da = lab_a[i1] - lab_a[i2];
        let db = lab_b[i1] - lab_b[i2];
        let de = (dl * dl + da * da + db * db).sqrt();
        // Suppress small gradient steps (< 1.8 Lab units) so smooth sky gradients accumulate ~0 cost!
        (de - 1.5).max(0.0) + edge_barrier[i2] * 4.5
    };

    for _pass in 0..3 {
        // Forward sweep (top-left -> bottom-right)
        for y in 0..WORK_H {
            for x in 0..WORK_W {
                let idx = y * WORK_W + x;
                let mut best = geo_cost[idx];
                if x > 0 {
                    best = best.min(geo_cost[idx - 1] + step_cost(idx - 1, idx));
                }
                if y > 0 {
                    best = best.min(geo_cost[idx - WORK_W] + step_cost(idx - WORK_W, idx));
                }
                geo_cost[idx] = best;
            }
        }
        // Backward sweep (bottom-right -> top-left)
        for y in (0..WORK_H).rev() {
            for x in (0..WORK_W).rev() {
                let idx = y * WORK_W + x;
                let mut best = geo_cost[idx];
                if x + 1 < WORK_W {
                    best = best.min(geo_cost[idx + 1] + step_cost(idx + 1, idx));
                }
                if y + 1 < WORK_H {
                    best = best.min(geo_cost[idx + WORK_W] + step_cost(idx + WORK_W, idx));
                }
                geo_cost[idx] = best;
            }
        }
    }

    // 4. Patch-Level Compactness & Global Contrast Saliency (32x18 supercells)
    // Distinguishes compact focal characters/trees/peaks from wide horizontal background bands!
    let mut cell_l = [0.0f32; GRID_COLS * GRID_ROWS];
    let mut cell_a = [0.0f32; GRID_COLS * GRID_ROWS];
    let mut cell_b = [0.0f32; GRID_COLS * GRID_ROWS];
    for gy in 0..GRID_ROWS {
        let y0 = gy * WORK_H / GRID_ROWS;
        let y1 = (gy + 1) * WORK_H / GRID_ROWS;
        for gx in 0..GRID_COLS {
            let x0 = gx * WORK_W / GRID_COLS;
            let x1 = (gx + 1) * WORK_W / GRID_COLS;
            let (ml, ma, mb) = sample_patch(x0, y0, x1, y1);
            let ci = gy * GRID_COLS + gx;
            cell_l[ci] = ml;
            cell_a[ci] = ma;
            cell_b[ci] = mb;
        }
    }

    let mut cell_compact_saliency = [0.0f32; GRID_COLS * GRID_ROWS];
    for i in 0..(GRID_COLS * GRID_ROWS) {
        let mut contrast_sum = 0.0f32;
        let mut sim_w_sum = 0.0f32;
        let mut sim_x_sum = 0.0f32;
        let mut sim_x2_sum = 0.0f32;
        let mut border_touch = 0.0f32;

        for j in 0..(GRID_COLS * GRID_ROWS) {
            let dl = cell_l[i] - cell_l[j];
            let da = cell_a[i] - cell_a[j];
            let db = cell_b[i] - cell_b[j];
            let dist = (dl * dl + da * da + db * db).sqrt();
            contrast_sum += dist;

            let jx = (j % GRID_COLS) as f32 / (GRID_COLS - 1) as f32;
            let jy = j / GRID_COLS;
            let sim = (-dist / 16.0).exp();
            sim_w_sum += sim;
            sim_x_sum += sim * jx;
            sim_x2_sum += sim * jx * jx;
            if jy == 0 || (j % GRID_COLS) == 0 || (j % GRID_COLS) == GRID_COLS - 1 {
                border_touch += sim;
            }
        }

        let mean_x = sim_x_sum / sim_w_sum.max(1e-4);
        let var_x = (sim_x2_sum / sim_w_sum.max(1e-4) - mean_x * mean_x).max(0.0);
        // Wide horizontal background bands have high var_x (~0.08..0.12) and high border_touch
        let compactness = (1.0 - (var_x / 0.105).clamp(0.0, 0.85)) * (1.0 - (border_touch / sim_w_sum.max(1.0) * 1.35).clamp(0.0, 0.88));
        let global_contrast = (contrast_sum / ((GRID_COLS * GRID_ROWS) as f32 * 42.0)).clamp(0.0, 1.0);
        cell_compact_saliency[i] = (global_contrast * compactness * 2.2).clamp(0.0, 1.0);
    }

    // 5. Fuse Focal Subject Probability per Pixel (Strictly Zeroing Connected Backgrounds!)
    let mut raw_focal = vec![0.0f32; n];
    raw_focal.par_iter_mut().enumerate().for_each(|(idx, out_v)| {
        let x = idx % WORK_W;
        let y = idx / WORK_W;
        let xn = x as f32 / (WORK_W - 1) as f32;
        let yn = y as f32 / (WORK_H - 1) as f32;

        // Distance to nearest perimeter background cluster in CIE Lab
        let mut min_de = 1e6f32;
        let pl = lab_l[idx];
        let pa = lab_a[idx];
        let pb = lab_b[idx];
        for &(sl, sa, sb) in &bg_seeds {
            let de = ((pl - sl).powi(2) + (pa - sa).powi(2) + (pb - sb).powi(2)).sqrt();
            if de < min_de {
                min_de = de;
            }
        }
        let border_distinct = ((min_de - 6.5) / 28.0).clamp(0.0, 1.0);

        // Geodesic foreground separation from perimeter
        let geo_fg = ((geo_cost[idx] - 9.0) / 30.0).clamp(0.0, 1.0);

        // Bilinear sample of compact cell saliency
        let gx = ((x * GRID_COLS) / WORK_W).min(GRID_COLS - 1);
        let gy = ((y * GRID_ROWS) / WORK_H).min(GRID_ROWS - 1);
        let compact_sal = cell_compact_saliency[gy * GRID_COLS + gx];

        // Gentle focal framing prior (penalizes extreme top/side screen edges)
        let edge_fade_x = (xn * 9.0).min((1.0 - xn) * 9.0).clamp(0.15, 1.0);
        let edge_fade_top = (yn * 8.0).clamp(0.08, 1.0);
        let frame_weight = edge_fade_x * edge_fade_top;

        let detail = (detail_local[idx] * 2.1).clamp(0.0, 1.0);

        // Include 0.24 * geo_fg directly so dark hair / dark clothing enclosed inside crisp line-art
        // silhouettes is preserved even when the room background also has dark corners!
        let appearance = 0.34 * border_distinct + 0.26 * compact_sal + 0.16 * detail + 0.24 * geo_fg;
        let score = geo_fg * appearance * frame_weight;
        *out_v = (score * 1.65).clamp(0.0, 1.0);
    });

    // Broad guided filter to unify the main character / mountain / tree silhouette
    let smoothed = guided_filter(&luma, &raw_focal, WORK_W, WORK_H, 16, 0.0025);

    // 6. Adaptive Otsu Threshold + Connected-Component Filtering + Interior Hole Fill
    // Eliminates tiny background noise/stars and solidifies character faces/torsos/mountain bodies!
    let mut hist = [0u32; 256];
    let mut max_s = 0.001f32;
    for &v in &smoothed {
        if v > max_s {
            max_s = v;
        }
    }
    for &v in &smoothed {
        let b = ((v / max_s) * 255.0).round() as usize;
        hist[b.min(255)] += 1;
    }

    let total = n as f64;
    let mut sum_all = 0.0f64;
    for (i, &c) in hist.iter().enumerate() {
        sum_all += (i as f64) * (c as f64);
    }
    let mut sum_b = 0.0f64;
    let mut w_b = 0.0f64;
    let mut max_var = 0.0f64;
    let mut otsu_bin = 110usize;
    for (t, &c) in hist.iter().enumerate() {
        w_b += c as f64;
        if w_b == 0.0 {
            continue;
        }
        let w_f = total - w_b;
        if w_f == 0.0 {
            break;
        }
        sum_b += (t as f64) * (c as f64);
        let m_b = sum_b / w_b;
        let m_f = (sum_all - sum_b) / w_f;
        let between = w_b * w_f * (m_b - m_f).powi(2);
        if between > max_var {
            max_var = between;
            otsu_bin = t;
        }
    }

    let binary_thresh = ((otsu_bin as f32 / 255.0).clamp(0.26, 0.62)) * max_s;
    let mut fg_mask = vec![false; n];
    for i in 0..n {
        fg_mask[i] = smoothed[i] >= binary_thresh;
    }

    // Remove small disconnected foreground specks, ceiling fixtures, and minor side-wall props
    let min_comp_pixels = (n / 110).max(320);
    let mut visited = vec![false; n];
    let mut queue = VecDeque::with_capacity(4096);
    struct CompInfo {
        pixels: Vec<usize>,
        min_x: usize,
        max_x: usize,
        center_score: f32,
    }
    let mut comps: Vec<CompInfo> = Vec::new();
    let mut largest_len = 0usize;

    for start in 0..n {
        if !fg_mask[start] || visited[start] {
            continue;
        }
        let mut comp = Vec::new();
        let mut min_x = WORK_W;
        let mut max_x = 0usize;
        let mut min_y = WORK_H;
        let mut max_y = 0usize;
        let mut cx_sum = 0.0f64;
        let mut cy_sum = 0.0f64;

        visited[start] = true;
        queue.push_back(start);
        while let Some(cur) = queue.pop_front() {
            comp.push(cur);
            let cx = cur % WORK_W;
            let cy = cur / WORK_W;
            min_x = min_x.min(cx);
            max_x = max_x.max(cx);
            min_y = min_y.min(cy);
            max_y = max_y.max(cy);
            cx_sum += cx as f64;
            cy_sum += cy as f64;

            if cx > 0 && fg_mask[cur - 1] && !visited[cur - 1] {
                visited[cur - 1] = true;
                queue.push_back(cur - 1);
            }
            if cx + 1 < WORK_W && fg_mask[cur + 1] && !visited[cur + 1] {
                visited[cur + 1] = true;
                queue.push_back(cur + 1);
            }
            if cy > 0 && fg_mask[cur - WORK_W] && !visited[cur - WORK_W] {
                visited[cur - WORK_W] = true;
                queue.push_back(cur - WORK_W);
            }
            if cy + 1 < WORK_H && fg_mask[cur + WORK_W] && !visited[cur + WORK_W] {
                visited[cur + WORK_W] = true;
                queue.push_back(cur + WORK_W);
            }
        }

        let len = comp.len();
        let mean_xn = (cx_sum / len as f64) as f32 / WORK_W as f32;
        let mean_yn = (cy_sum / len as f64) as f32 / WORK_H as f32;
        let dist_center = ((mean_xn - 0.5).powi(2) + (mean_yn - 0.55).powi(2)).sqrt();
        let c_score = (len as f32) * (1.15 - dist_center).clamp(0.35, 1.15);

        let is_ceiling_fixture = min_y <= 2 && max_y < WORK_H * 24 / 100;
        if len >= min_comp_pixels && !is_ceiling_fixture {
            if len > largest_len {
                largest_len = len;
            }
            comps.push(CompInfo {
                pixels: comp,
                min_x,
                max_x,
                center_score: c_score,
            });
        } else {
            for idx in comp {
                fg_mask[idx] = false;
            }
        }
    }

    // Prune secondary edge-clinging wall props (lamps/posters/monitors touching left/right border)
    // when a dominant central focal subject exists!
    let best_score = comps.iter().map(|c| c.center_score).fold(0.0f32, f32::max);
    for c in &comps {
        let touches_side = c.min_x <= 3 || c.max_x >= WORK_W - 4;
        let span_w = c.max_x.saturating_sub(c.min_x);
        let is_minor_side_prop = touches_side && span_w < WORK_W * 38 / 100 && c.pixels.len() * 2 < largest_len;
        let too_weak = c.center_score < best_score * 0.16;
        if is_minor_side_prop || too_weak {
            for &idx in &c.pixels {
                fg_mask[idx] = false;
            }
        }
    }

    // Fast O(N) Morphological Closing (r = 13) to unify dark hair / head crown bays with face & shoulders!
    let mask_f: Vec<f32> = fg_mask.iter().map(|&b| if b { 1.0 } else { 0.0 }).collect();
    let dilated_mean = box_mean(&mask_f, WORK_W, WORK_H, 13);
    let dilated_f: Vec<f32> = dilated_mean.iter().map(|&v| if v > 0.02 { 1.0 } else { 0.0 }).collect();
    let eroded_mean = box_mean(&dilated_f, WORK_W, WORK_H, 13);
    for i in 0..n {
        if eroded_mean[i] >= 0.96 {
            fg_mask[i] = true;
        }
    }

    // Fill enclosed interior holes inside the character/mountain (any background island NOT reaching top/left/right border!)
    let mut ext_bg = vec![false; n];
    for x in 0..WORK_W {
        if !fg_mask[x] {
            ext_bg[x] = true;
            queue.push_back(x);
        }
    }
    for y in 0..WORK_H {
        let l = y * WORK_W;
        let r = y * WORK_W + (WORK_W - 1);
        if !fg_mask[l] && !ext_bg[l] {
            ext_bg[l] = true;
            queue.push_back(l);
        }
        if !fg_mask[r] && !ext_bg[r] {
            ext_bg[r] = true;
            queue.push_back(r);
        }
    }
    while let Some(cur) = queue.pop_front() {
        let cx = cur % WORK_W;
        let cy = cur / WORK_W;
        let neighbors = [
            (cx > 0).then(|| cur - 1),
            (cx + 1 < WORK_W).then(|| cur + 1),
            (cy > 0).then(|| cur - WORK_W),
            (cy + 1 < WORK_H).then(|| cur + WORK_W),
        ];
        for nb in neighbors.into_iter().flatten() {
            if !fg_mask[nb] && !ext_bg[nb] {
                ext_bg[nb] = true;
                queue.push_back(nb);
            }
        }
    }
    // Any non-exterior hole inside the subject silhouette becomes solid subject!
    for i in 0..n {
        if !ext_bg[i] {
            fg_mask[i] = true;
        }
    }

    // 7. Compute 3D Dome Volume Relief Inside the Focal Subject (Chamfer L1 Distance Transform)
    // Makes the center/face of the character or mountain core sit closer in 3D than its outer edge,
    // while the entire background stays strictly 0.0!
    let mut dist = vec![0.0f32; n];
    for i in 0..n {
        dist[i] = if fg_mask[i] { 1e5 } else { 0.0 };
    }
    for y in 0..WORK_H {
        for x in 0..WORK_W {
            let idx = y * WORK_W + x;
            if dist[idx] > 0.0 {
                let mut d = dist[idx];
                if x > 0 {
                    d = d.min(dist[idx - 1] + 1.0);
                }
                if y > 0 {
                    d = d.min(dist[idx - WORK_W] + 1.0);
                }
                dist[idx] = d;
            }
        }
    }
    let mut max_dist = 1.0f32;
    for y in (0..WORK_H).rev() {
        for x in (0..WORK_W).rev() {
            let idx = y * WORK_W + x;
            if dist[idx] > 0.0 {
                let mut d = dist[idx];
                if x + 1 < WORK_W {
                    d = d.min(dist[idx + 1] + 1.0);
                }
                if y + 1 < WORK_H {
                    d = d.min(dist[idx + WORK_W] + 1.0);
                }
                dist[idx] = d;
                if d > max_dist {
                    max_dist = d;
                }
            }
        }
    }

    let mut target_matte = vec![0.0f32; n];
    let mut fg_count = 0usize;
    let mut cx_acc = 0.0f64;
    let mut cy_acc = 0.0f64;
    for i in 0..n {
        if fg_mask[i] {
            fg_count += 1;
            cx_acc += (i % WORK_W) as f64 / WORK_W as f64;
            cy_acc += (i / WORK_W) as f64 / WORK_H as f64;
            let dome = (dist[i] / max_dist.min(48.0)).clamp(0.0, 1.0).sqrt();
            // Base silhouette starts at 0.62 and curves smoothly to 1.0 at subject core
            target_matte[i] = 0.62 + 0.38 * dome;
        } else {
            // Strictly keep background near 0!
            target_matte[i] = 0.0;
        }
    }

    // Precision Fine Guided Matting (`r = 4`) to snap silhouette edges cleanly to hair/branches/mountain ridges!
    let mut refined = guided_filter(&luma, &target_matte, WORK_W, WORK_H, 4, 0.0004);

    // Zero out any residual < 0.06 halo in the background so background pixels NEVER drift!
    let mut sum_d = 0.0f64;
    let mut sum_sq = 0.0f64;
    for v in &mut refined {
        let clean = if *v < 0.07 {
            0.0
        } else {
            ((*v - 0.07) / 0.93).clamp(0.0, 1.0)
        };
        *v = clean;
        sum_d += clean as f64;
        sum_sq += (clean as f64) * (clean as f64);
    }

    let subject_coverage = fg_count as f32 / n as f32;
    let focus_center_x = if fg_count > 0 { (cx_acc / fg_count as f64) as f32 } else { 0.5 };
    let focus_center_y = if fg_count > 0 { (cy_acc / fg_count as f64) as f32 } else { 0.5 };
    let mean_depth = (sum_d / n as f64) as f32;
    let depth_contrast = ((sum_sq / n as f64) - (mean_depth as f64).powi(2)).max(0.0).sqrt() as f32;

    // Because background is strictly 0.0 and focal subject is 0.55..1.0, subjectThreshold is clean and crisp at 0.42!
    let subject_threshold = 0.42f32;
    let has_distinct_subject = (0.015..=0.78).contains(&subject_coverage) && depth_contrast >= 0.10;

    // 8. Save 8-bit Focal Depth Map PNG
    let mut gray = GrayImage::new(WORK_W as u32, WORK_H as u32);
    for y in 0..WORK_H {
        for x in 0..WORK_W {
            let byte = (refined[y * WORK_W + x] * 255.0).round() as u8;
            gray.put_pixel(x as u32, y as u32, Luma([byte]));
        }
    }
    gray.save(&depth_png_path)
        .map_err(|e| format!("Failed saving depth PNG: {e}"))?;

    // 9. Build 32x18 Spatial Focal Grid for Widget Depth Sensing
    let mut grid = vec![0.0f32; GRID_COLS * GRID_ROWS];
    let mut gradient_grid = vec![0.0f32; GRID_COLS * GRID_ROWS];
    for gy in 0..GRID_ROWS {
        let y0 = gy * WORK_H / GRID_ROWS;
        let y1 = ((gy + 1) * WORK_H / GRID_ROWS).max(y0 + 1);
        for gx in 0..GRID_COLS {
            let x0 = gx * WORK_W / GRID_COLS;
            let x1 = ((gx + 1) * WORK_W / GRID_COLS).max(x0 + 1);
            let mut d_acc = 0.0f32;
            let mut g_acc = 0.0f32;
            let mut cnt = 0.0f32;
            for py in y0..y1 {
                for px in x0..x1 {
                    let idx = py * WORK_W + px;
                    d_acc += refined[idx];
                    g_acc += detail_local[idx];
                    cnt += 1.0;
                }
            }
            let cell = gy * GRID_COLS + gx;
            grid[cell] = ((d_acc / cnt) * 1000.0).round() / 1000.0;
            gradient_grid[cell] = ((g_acc / cnt) * 1000.0).round() / 1000.0;
        }
    }

    let recommended_zones = score_widget_zones(&grid, &gradient_grid, subject_threshold);

    let analysis = DepthAnalysis {
        version: ENGINE_VERSION,
        hash,
        source_path: path.to_string_lossy().to_string(),
        depth_png: depth_png_path.to_string_lossy().to_string(),
        grid_json: grid_json_path.to_string_lossy().to_string(),
        cols: GRID_COLS,
        rows: GRID_ROWS,
        subject_threshold,
        has_distinct_subject,
        subject_coverage: (subject_coverage * 1000.0).round() / 1000.0,
        focus_center_x: (focus_center_x * 1000.0).round() / 1000.0,
        focus_center_y: (focus_center_y * 1000.0).round() / 1000.0,
        mean_depth: (mean_depth * 1000.0).round() / 1000.0,
        depth_contrast: (depth_contrast * 1000.0).round() / 1000.0,
        elapsed_ms: t0.elapsed().as_millis() as u64,
        grid,
        gradient_grid,
        recommended_zones,
    };

    let json_str = serde_json::to_string_pretty(&analysis)
        .map_err(|e| format!("JSON serialize error: {e}"))?;
    fs::write(&grid_json_path, json_str)
        .map_err(|e| format!("Failed saving grid JSON: {e}"))?;

    Ok(analysis)
}

fn eval_rect(
    grid: &[f32],
    grad: &[f32],
    subject_threshold: f32,
    gx0: usize,
    gy0: usize,
    gw: usize,
    gh: usize,
) -> (f32, f32, f32, f32) {
    let mut sum_d = 0.0f32;
    let mut sum_g = 0.0f32;
    let mut occ = 0.0f32;
    let mut top_occ = 0.0f32;
    let mut top_cnt = 0.0f32;
    let mut cnt = 0.0f32;
    let half_y = gy0 + (gh / 2).max(1);
    for y in gy0..(gy0 + gh).min(GRID_ROWS) {
        for x in gx0..(gx0 + gw).min(GRID_COLS) {
            let idx = y * GRID_COLS + x;
            let d = grid[idx];
            sum_d += d;
            sum_g += grad[idx];
            if d >= subject_threshold {
                occ += 1.0;
                if y < half_y {
                    top_occ += 1.0;
                }
            }
            if y < half_y {
                top_cnt += 1.0;
            }
            cnt += 1.0;
        }
    }
    let c = cnt.max(1.0);
    (sum_d / c, sum_g / c, occ / c, top_occ / top_cnt.max(1.0))
}

fn score_widget_zones(
    grid: &[f32],
    grad: &[f32],
    subject_threshold: f32,
) -> Vec<RecommendedZone> {
    let mut zones = Vec::new();

    // A) Hero Behind-Subject Clock Pocket (straddles top contour of character/mountain/tree!)
    let cw = 6usize;
    let ch = 3usize;
    let mut best_hero: Option<RecommendedZone> = None;
    for gy in 1..=8 {
        for gx in 1..=(GRID_COLS - cw - 1) {
            let (md, mg, occ, top_occ) = eval_rect(grid, grad, subject_threshold, gx, gy, cw, ch);
            if (0.08..=0.36).contains(&occ) && top_occ <= 0.14 {
                let overlap_quality = 1.0 - ((occ - 0.20).abs() / 0.20).min(1.0);
                let upper_bonus = 1.0 - (gy as f32 / 10.0) * 0.30;
                let score = overlap_quality * 0.68 + upper_bonus * 0.22 + (1.0 - mg).clamp(0.0, 1.0) * 0.10;
                if best_hero.as_ref().is_none_or(|b| score > b.score) {
                    best_hero = Some(RecommendedZone {
                        id: "hero_clock".to_string(),
                        role: "hero_occlude".to_string(),
                        x_norm: gx as f32 / GRID_COLS as f32,
                        y_norm: gy as f32 / GRID_ROWS as f32,
                        w_norm: cw as f32 / GRID_COLS as f32,
                        h_norm: ch as f32 / GRID_ROWS as f32,
                        mean_depth: (md * 1000.0).round() / 1000.0,
                        occlusion_ratio: (occ * 1000.0).round() / 1000.0,
                        score: (score * 1000.0).round() / 1000.0,
                    });
                }
            }
        }
    }
    if let Some(h) = best_hero {
        zones.push(h);
    }

    // B) Top 6 Non-Overlapping Clean Background Pockets (strictly away from the focal character/mountain/tree!)
    let bw = 5usize;
    let bh = 4usize;
    let mut candidates: Vec<(usize, usize, RecommendedZone)> = Vec::new();
    for gy in 1..=(GRID_ROWS - bh - 1) {
        for gx in 1..=(GRID_COLS - bw - 1) {
            let (md, mg, occ, _) = eval_rect(grid, grad, subject_threshold, gx, gy, bw, bh);
            let edge_affinity = if gx <= 3 || gx + bw >= GRID_COLS - 3 { 0.09 } else { 0.0 };
            let score = (1.0 - md) * 0.52
                + (1.0 - occ) * 0.36
                + (1.0 - mg * 2.2).clamp(0.0, 1.0) * 0.12
                + edge_affinity;
            candidates.push((
                gx,
                gy,
                RecommendedZone {
                    id: String::new(),
                    role: "clean_bg".to_string(),
                    x_norm: gx as f32 / GRID_COLS as f32,
                    y_norm: gy as f32 / GRID_ROWS as f32,
                    w_norm: bw as f32 / GRID_COLS as f32,
                    h_norm: bh as f32 / GRID_ROWS as f32,
                    mean_depth: (md * 1000.0).round() / 1000.0,
                    occlusion_ratio: (occ * 1000.0).round() / 1000.0,
                    score: (score * 1000.0).round() / 1000.0,
                },
            ));
        }
    }
    candidates.sort_by(|a, b| b.2.score.partial_cmp(&a.2.score).unwrap_or(std::cmp::Ordering::Equal));

    let mut picked: Vec<(usize, usize)> = Vec::new();
    for (gx, gy, mut z) in candidates {
        let overlaps = picked.iter().any(|&(px, py)| {
            let dx = (gx as isize - px as isize).unsigned_abs();
            let dy = (gy as isize - py as isize).unsigned_abs();
            dx < bw + 1 && dy < bh + 1
        });
        if !overlaps {
            z.id = format!("bg_pocket_{}", picked.len() + 1);
            picked.push((gx, gy));
            zones.push(z);
            if picked.len() >= 6 {
                break;
            }
        }
    }

    zones
}

// ============================================================
// WINDOW-AWARE HYPRLAND SOCKET CURSOR STREAM
// Only tracks cursor when hovering EXPOSED WALLPAPER (never when hovering or working inside an app!)
// ============================================================

#[derive(Deserialize)]
struct HyprWsRef {
    #[serde(default)]
    id: i32,
    #[serde(default)]
    name: String,
}

#[derive(Deserialize)]
struct HyprMonitor {
    #[serde(default)]
    x: i32,
    #[serde(default)]
    y: i32,
    #[serde(default)]
    width: i32,
    #[serde(default)]
    height: i32,
    #[serde(default)]
    reserved: [i32; 4], // [left, top, right, bottom]
    #[serde(rename = "activeWorkspace")]
    active_workspace: HyprWsRef,
    #[serde(rename = "specialWorkspace")]
    special_workspace: HyprWsRef,
}

#[derive(Deserialize)]
struct HyprClient {
    #[serde(default)]
    mapped: bool,
    #[serde(default)]
    hidden: bool,
    #[serde(default)]
    pinned: bool,
    #[serde(default)]
    at: [i32; 2],
    #[serde(default)]
    size: [i32; 2],
    workspace: HyprWsRef,
}

fn hypr_socket_path() -> Option<PathBuf> {
    let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    if let Ok(xdg) = env::var("XDG_RUNTIME_DIR") {
        let p = PathBuf::from(xdg).join("hypr").join(&sig).join(".socket.sock");
        if p.exists() {
            return Some(p);
        }
    }
    let p_tmp = PathBuf::from("/tmp/hypr").join(&sig).join(".socket.sock");
    if p_tmp.exists() {
        return Some(p_tmp);
    }
    None
}

fn hypr_request(sock_path: &Path, cmd: &[u8]) -> Option<String> {
    let mut stream = UnixStream::connect(sock_path).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_millis(80)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(80)));
    stream.write_all(cmd).ok()?;
    let mut out = String::new();
    stream.read_to_string(&mut out).ok()?;
    Some(out)
}

fn query_hypr_cursor(sock_path: &Path) -> Option<(i32, i32)> {
    let s = hypr_request(sock_path, b"cursorpos")?;
    let mut parts = s.trim().split(',');
    let x: i32 = parts.next()?.trim().parse().ok()?;
    let y: i32 = parts.next()?.trim().parse().ok()?;
    Some((x, y))
}

struct DesktopGeometryCache {
    monitors: Vec<HyprMonitor>,
    clients: Vec<HyprClient>,
    last_refresh: Instant,
}

impl DesktopGeometryCache {
    fn new() -> Self {
        Self {
            monitors: Vec::new(),
            clients: Vec::new(),
            last_refresh: Instant::now() - Duration::from_secs(10),
        }
    }

    fn refresh_if_needed(&mut self, sock_path: &Path) {
        if self.last_refresh.elapsed() < Duration::from_millis(160) {
            return;
        }
        self.last_refresh = Instant::now();
        if let Some(m_raw) = hypr_request(sock_path, b"j/monitors") {
            if let Ok(mons) = serde_json::from_str::<Vec<HyprMonitor>>(&m_raw) {
                self.monitors = mons;
            }
        }
        if let Some(c_raw) = hypr_request(sock_path, b"j/clients") {
            if let Ok(cls) = serde_json::from_str::<Vec<HyprClient>>(&c_raw) {
                self.clients = cls;
            }
        }
    }

    /// Returns true ONLY when cursor (cx, cy) is hovering exposed wallpaper
    /// (not inside any open app window, scratchpad, top bar, or dock).
    /// If `empty_ws_only` is true, also requires 0 apps open on the active workspace.
    fn is_cursor_on_wallpaper(&self, cx: i32, cy: i32, empty_ws_only: bool) -> bool {
        let mon = self.monitors.iter().find(|m| {
            cx >= m.x && cx < m.x + m.width.max(1) && cy >= m.y && cy < m.y + m.height.max(1)
        });

        let Some(m) = mon else {
            return true;
        };

        // Ignore cursor inside reserved TopBar / Dock edges
        let [r_left, r_top, r_right, r_bottom] = m.reserved;
        if cx < m.x + r_left
            || cy < m.y + r_top
            || cx > m.x + m.width - r_right
            || cy > m.y + m.height - r_bottom
        {
            return false;
        }

        let active_ws_id = m.active_workspace.id;
        let special_name = m.special_workspace.name.as_str();

        // If a scratchpad / special workspace is open over the monitor, pause background motion
        if !special_name.is_empty() {
            return false;
        }

        let mut visible_apps_on_ws = 0usize;
        for c in &self.clients {
            if !c.mapped || c.hidden || c.size[0] <= 0 || c.size[1] <= 0 {
                continue;
            }
            let on_this_ws = c.pinned || c.workspace.id == active_ws_id;
            if !on_this_ws {
                continue;
            }
            visible_apps_on_ws += 1;

            // Pad window hit-box by 10px so hovering borders/resize handles never triggers wallpaper movement
            let wx0 = c.at[0] - 10;
            let wy0 = c.at[1] - 10;
            let wx1 = c.at[0] + c.size[0] + 10;
            let wy1 = c.at[1] + c.size[1] + 10;
            if cx >= wx0 && cx <= wx1 && cy >= wy0 && cy <= wy1 {
                return false;
            }
        }

        if empty_ws_only && visible_apps_on_ws > 0 {
            return false;
        }

        true
    }
}

fn run_cursor_stream(fps: u32, mode: &str) -> Result<(), String> {
    let sock_path = hypr_socket_path().ok_or_else(|| "Hyprland IPC socket not found".to_string())?;
    let interval = Duration::from_millis((1000 / fps.clamp(15, 90)) as u64);
    let empty_ws_only = mode == "empty-only";
    let check_windows = mode != "always";

    let mut geom = DesktopGeometryCache::new();
    let mut last_x = i32::MIN;
    let mut last_y = i32::MIN;
    let mut was_resting = false;
    let stdout = std::io::stdout();

    loop {
        if let Some((x, y)) = query_hypr_cursor(&sock_path) {
            let on_wallpaper = if check_windows {
                geom.refresh_if_needed(&sock_path);
                geom.is_cursor_on_wallpaper(x, y, empty_ws_only)
            } else {
                true
            };

            if !on_wallpaper {
                if !was_resting {
                    was_resting = true;
                    last_x = i32::MIN;
                    last_y = i32::MIN;
                    let mut handle = stdout.lock();
                    if writeln!(handle, "REST").is_err() || handle.flush().is_err() {
                        break;
                    }
                }
            } else {
                was_resting = false;
                if (x - last_x).abs() >= 2 || (y - last_y).abs() >= 2 {
                    last_x = x;
                    last_y = y;
                    let mut handle = stdout.lock();
                    if writeln!(handle, "{x},{y}").is_err() || handle.flush().is_err() {
                        break;
                    }
                }
            }
        }
        thread::sleep(interval);
    }
    Ok(())
}

fn compute_cache_stats(cache_dir: &Path) -> CacheStats {
    let mut entries = 0usize;
    let mut bytes = 0u64;
    if let Ok(rd) = fs::read_dir(cache_dir) {
        for entry in rd.flatten() {
            if let Ok(ft) = entry.file_type() {
                if ft.is_dir() {
                    entries += 1;
                    if let Ok(sub) = fs::read_dir(entry.path()) {
                        for f in sub.flatten() {
                            if let Ok(m) = f.metadata() {
                                bytes += m.len();
                            }
                        }
                    }
                }
            }
        }
    }
    CacheStats {
        entries,
        bytes,
        formatted: format_bytes(bytes),
    }
}

pub fn dispatch(args: &[String]) {
    if args.is_empty() {
        eprintln!(
            "Usage:\n  nexad wallpaper-depth analyze <image_path> [--force]\n  nexad wallpaper-depth cursor-stream [--fps 45] [--mode wallpaper-hover|empty-only|always]\n  nexad wallpaper-depth cache-stats\n  nexad wallpaper-depth clear-cache"
        );
        return;
    }

    let sub = args[0].as_str();
    let mut cache_dir = default_cache_dir();
    let mut force = false;
    let mut fps = 45u32;
    let mut mode = String::from("wallpaper-hover");
    let mut target_img: Option<PathBuf> = None;

    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--cache-dir" if i + 1 < args.len() => {
                cache_dir = PathBuf::from(&args[i + 1]);
                i += 2;
            }
            "--force" => {
                force = true;
                i += 1;
            }
            "--fps" if i + 1 < args.len() => {
                fps = args[i + 1].parse().unwrap_or(45);
                i += 2;
            }
            "--mode" if i + 1 < args.len() => {
                mode = args[i + 1].clone();
                i += 2;
            }
            other if !other.starts_with("--") && target_img.is_none() => {
                target_img = Some(PathBuf::from(other));
                i += 1;
            }
            _ => {
                i += 1;
            }
        }
    }

    match sub {
        "analyze" => {
            let Some(img_path) = target_img else {
                eprintln!("Missing <image_path>");
                std::process::exit(1);
            };
            match estimate_depth(&img_path, &cache_dir, force) {
                Ok(res) => {
                    println!(
                        "{}",
                        serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string())
                    );
                }
                Err(e) => {
                    eprintln!("{e}");
                    std::process::exit(2);
                }
            }
        }
        "cursor-stream" => {
            if let Err(e) = run_cursor_stream(fps, &mode) {
                eprintln!("{e}");
                std::process::exit(2);
            }
        }
        "cache-stats" => {
            let st = compute_cache_stats(&cache_dir);
            println!(
                "{}",
                serde_json::to_string(&st).unwrap_or_else(|_| "{}".to_string())
            );
        }
        "clear-cache" => {
            let _ = fs::remove_dir_all(&cache_dir);
            let _ = fs::create_dir_all(&cache_dir);
            let st = compute_cache_stats(&cache_dir);
            println!(
                "{}",
                serde_json::to_string(&st).unwrap_or_else(|_| "{}".to_string())
            );
        }
        other => {
            eprintln!("Unknown wallpaper-depth subcommand: {other}");
            std::process::exit(1);
        }
    }
}
