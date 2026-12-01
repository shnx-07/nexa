use serde::{Deserialize, Serialize};
use std::{
    collections::{HashMap, HashSet},
    env, fs,
    hash::{Hash, Hasher},
    io::{Read, Seek, SeekFrom},
    path::{Path, PathBuf},
    process::Command,
    sync::{
        Arc, Mutex, OnceLock,
        mpsc::{Receiver, Sender, channel},
    },
    thread,
    time::{SystemTime, UNIX_EPOCH},
};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WallpaperEntry {
    pub id: usize,
    pub name: String,
    pub kind: String, // "image", "gif", "video"
    pub path: String,
    pub thumb: String,
    pub proxy: String,
    pub width: u32,
    pub height: u32,
    pub aspect_ratio: f32,
    pub size_bytes: u64,
    #[serde(default)]
    pub mtime_secs: u64,
    pub formatted_size: String,
    pub extension: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub primary_color: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub hue: Option<i32>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WallpaperListPayload {
    pub current_desktop: String,
    pub current_desktop_name: String,
    pub current_lock: String,
    pub current_lock_name: String,
    pub active_desktop_index: i32,
    pub active_lock_index: i32,
    pub slideshow_enabled: bool,
    pub total: usize,
    pub wallpapers: Vec<WallpaperEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct IndexedEntry {
    mtime_secs: u64,
    size_bytes: u64,
    kind: String,
    width: u32,
    height: u32,
    thumb: String,
    proxy: String,
    primary_color: Option<String>,
    hue: Option<i32>,
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct PersistentIndex {
    version: u32,
    entries: HashMap<String, IndexedEntry>,
}

#[derive(Debug, Default, Clone)]
pub struct ListQueryOptions {
    pub filter: Option<String>,
    pub custom_dir: Option<String>,
    pub sort: Option<String>,
    pub search: Option<String>,
    pub hue: Option<i32>,
}

// ============================================================
// DIRECTORIES & CACHING
// ============================================================

pub fn wallpaper_dir() -> PathBuf {
    let home = env::var("HOME").unwrap_or_else(|_| String::from("."));
    PathBuf::from(home).join("Pictures").join("Wallpapers")
}

pub fn slideshow_dir() -> PathBuf {
    wallpaper_dir().join("Slideshow")
}

pub fn cache_root_dir() -> PathBuf {
    let home = env::var("HOME").unwrap_or_else(|_| String::from("."));
    PathBuf::from(home).join(".cache").join("nexa").join("wallpapers")
}

pub fn index_cache_path() -> PathBuf {
    cache_root_dir().join("index_v2.json")
}

pub fn thumb_cache_dir() -> PathBuf {
    cache_root_dir().join("thumbs")
}

pub fn proxy_cache_dir() -> PathBuf {
    cache_root_dir().join("proxies")
}

pub fn classify(path: &Path) -> Option<&'static str> {
    let extension = path.extension()?.to_string_lossy().to_lowercase();
    match extension.as_str() {
        "png" | "jpg" | "jpeg" | "webp" | "bmp" | "avif" => Some("image"),
        "gif" => Some("gif"),
        "mp4" | "mkv" | "mov" | "webm" => Some("video"),
        _ => None,
    }
}

fn fast_path_hash(path: &Path) -> u64 {
    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    path.to_string_lossy().hash(&mut hasher);
    hasher.finish()
}

pub fn hashed_thumb_target(path: &Path) -> PathBuf {
    let cache_dir = thumb_cache_dir();
    let stem = path
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "wall".to_string());
    let clean_stem: String = stem
        .chars()
        .take(36)
        .map(|c| if c.is_ascii_alphanumeric() || c == '-' || c == '_' { c } else { '_' })
        .collect();
    let h = fast_path_hash(path);
    cache_dir.join(format!("{clean_stem}_{h:08x}.jpg"))
}

pub fn resolve_existing_thumb(path: &Path) -> Option<PathBuf> {
    let hashed = hashed_thumb_target(path);
    if hashed.exists() {
        return Some(hashed);
    }
    let name = path.file_name()?.to_string_lossy();
    let cache_dir = thumb_cache_dir();
    let legacy = cache_dir.join(format!("{name}.jpg"));
    if legacy.exists() {
        return Some(legacy);
    }
    let alt_name = if name.contains('_') {
        name.replace('_', ".")
    } else {
        name.replace('.', "_")
    };
    let alt = cache_dir.join(format!("{alt_name}.jpg"));
    if alt.exists() {
        return Some(alt);
    }
    None
}

pub fn needs_thumbnail(kind: &str, size_bytes: u64, width: u32, height: u32) -> bool {
    if kind == "video" || kind == "gif" {
        return true;
    }
    size_bytes > 450 * 1024 || width > 1920 || height > 1200
}

// ============================================================
// FAST METADATA EXTRACTION (Pure Rust Header Parsing)
// ============================================================

pub fn format_size(bytes: u64) -> String {
    if bytes < 1024 {
        format!("{bytes} B")
    } else if bytes < 1024 * 1024 {
        format!("{:.1} KB", bytes as f64 / 1024.0)
    } else {
        format!("{:.1} MB", bytes as f64 / (1024.0 * 1024.0))
    }
}

pub fn probe_image_dimensions(path: &Path) -> (u32, u32) {
    let mut file = match fs::File::open(path) {
        Ok(f) => f,
        Err(_) => return (0, 0),
    };

    let mut header = [0u8; 32];
    let bytes_read = match file.read(&mut header) {
        Ok(n) => n,
        Err(_) => return (0, 0),
    };

    if bytes_read >= 24 && &header[0..8] == b"\x89PNG\r\n\x1a\n" && &header[12..16] == b"IHDR" {
        let width = u32::from_be_bytes([header[16], header[17], header[18], header[19]]);
        let height = u32::from_be_bytes([header[20], header[21], header[22], header[23]]);
        return (width, height);
    }

    if bytes_read >= 10 && (&header[0..6] == b"GIF87a" || &header[0..6] == b"GIF89a") {
        let width = u16::from_le_bytes([header[6], header[7]]) as u32;
        let height = u16::from_le_bytes([header[8], header[9]]) as u32;
        return (width, height);
    }

    if bytes_read >= 12 && &header[0..4] == b"RIFF" && &header[8..12] == b"WEBP" {
        if bytes_read >= 30 && &header[12..16] == b"VP8X" {
            let width =
                (header[24] as u32 | ((header[25] as u32) << 8) | ((header[26] as u32) << 16)) + 1;
            let height =
                (header[27] as u32 | ((header[28] as u32) << 8) | ((header[29] as u32) << 16)) + 1;
            return (width, height);
        }
        if bytes_read >= 30 && &header[12..16] == b"VP8L" && header[20] == 0x2f {
            let b0 = header[21] as u32;
            let b1 = header[22] as u32;
            let b2 = header[23] as u32;
            let b3 = header[24] as u32;
            let width = 1 + (b0 | ((b1 & 0x3f) << 8));
            let height = 1 + (((b1 & 0xc0) >> 6) | (b2 << 2) | ((b3 & 0x0f) << 10));
            return (width, height);
        }
    }

    if bytes_read >= 2 && header[0] == 0xFF && header[1] == 0xD8 {
        if file.seek(SeekFrom::Start(2)).is_ok() {
            let mut marker_buf = [0u8; 4];
            while file.read_exact(&mut marker_buf[0..2]).is_ok() {
                if marker_buf[0] != 0xFF {
                    break;
                }
                let marker = marker_buf[1];
                if marker == 0xD9 || marker == 0xDA {
                    break;
                }
                if file.read_exact(&mut marker_buf[2..4]).is_ok() {
                    let length = u16::from_be_bytes([marker_buf[2], marker_buf[3]]) as usize;
                    if length < 2 {
                        break;
                    }
                    if marker == 0xC0 || marker == 0xC2 {
                        let mut sof = [0u8; 5];
                        if file.read_exact(&mut sof).is_ok() {
                            let height = u16::from_be_bytes([sof[1], sof[2]]) as u32;
                            let width = u16::from_be_bytes([sof[3], sof[4]]) as u32;
                            return (width, height);
                        }
                        break;
                    }
                    let _ = file.seek(SeekFrom::Current((length - 2) as i64));
                } else {
                    break;
                }
            }
        }
    }

    (0, 0)
}

// ============================================================
// IN-PROCESS & DETACHED BACKGROUND THUMBNAIL / PROXY BUILDERS
// ============================================================

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub enum WallpaperTask {
    Thumbnail {
        path: PathBuf,
        target: PathBuf,
        is_video: bool,
    },
    Proxy {
        path: PathBuf,
        target: PathBuf,
    },
}

struct WorkerQueue {
    sender: Sender<WallpaperTask>,
    enqueued: Arc<Mutex<HashSet<PathBuf>>>,
}

static WORKER: OnceLock<WorkerQueue> = OnceLock::new();

fn get_worker() -> &'static WorkerQueue {
    WORKER.get_or_init(|| {
        let (sender, receiver) = channel::<WallpaperTask>();
        let enqueued = Arc::new(Mutex::new(HashSet::new()));
        let enqueued_clone = Arc::clone(&enqueued);

        let _ = thread::Builder::new()
            .name("nexa-wall-worker".into())
            .spawn(move || {
                worker_loop(receiver, enqueued_clone);
            });

        WorkerQueue { sender, enqueued }
    })
}

fn worker_loop(receiver: Receiver<WallpaperTask>, enqueued: Arc<Mutex<HashSet<PathBuf>>>) {
    while let Ok(task) = receiver.recv() {
        match task {
            WallpaperTask::Proxy { path, target } => {
                if !target.exists() {
                    encode_proxy_single(&path, &target);
                }
                if let Ok(mut set) = enqueued.lock() {
                    set.remove(&target);
                }
            }
            WallpaperTask::Thumbnail {
                path,
                target,
                is_video,
            } => {
                if !target.exists() {
                    encode_thumbnail_single(&path, &target, is_video);
                }
                if let Ok(mut set) = enqueued.lock() {
                    set.remove(&target);
                }
            }
        }
    }
}

pub fn encode_proxy_single(input_path: &Path, target: &Path) {
    let vaapi_available = Path::new("/dev/dri/renderD128").exists();
    let mut success = false;

    if vaapi_available {
        let status = Command::new("nice")
            .args([
                "-n",
                "19",
                "ffmpeg",
                "-init_hw_device",
                "vaapi=gpu:/dev/dri/renderD128",
                "-hwaccel",
                "vaapi",
                "-hwaccel_device",
                "gpu",
                "-loglevel",
                "error",
                "-ss",
                "0.0",
                "-i",
            ])
            .arg(input_path)
            .args([
                "-vf",
                "format=nv12,hwupload,scale_vaapi=w=-2:h=480",
                "-c:v",
                "h264_vaapi",
                "-qp",
                "24",
                "-an",
                "-t",
                "15",
                "-y",
            ])
            .arg(target)
            .status();

        if let Ok(s) = status {
            if s.success() {
                success = true;
            }
        }
    }

    if !success {
        let _ = Command::new("nice")
            .args([
                "-n",
                "19",
                "ffmpeg",
                "-loglevel",
                "error",
                "-threads",
                "1",
                "-ss",
                "0.0",
                "-i",
            ])
            .arg(input_path)
            .args([
                "-vf",
                "scale=-2:480,fps=30",
                "-c:v",
                "libx264",
                "-preset",
                "veryfast",
                "-crf",
                "24",
                "-pix_fmt",
                "yuv420p",
                "-an",
                "-t",
                "15",
                "-y",
            ])
            .arg(target)
            .status();
    }
}

pub fn encode_thumbnail_single(input_path: &Path, target: &Path, is_video: bool) {
    if let Some(parent) = target.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let tmp = target.with_extension("tmp.jpg");
    let status = if is_video {
        Command::new("nice")
            .args([
                "-n",
                "19",
                "ffmpeg",
                "-loglevel",
                "error",
                "-threads",
                "1",
                "-ss",
                "00:00:00.5",
                "-i",
            ])
            .arg(input_path)
            .args(["-frames:v", "1", "-vf", "scale='min(640,iw)':-2", "-q:v", "4", "-y"])
            .arg(&tmp)
            .status()
    } else {
        Command::new("nice")
            .args(["-n", "19", "ffmpeg", "-loglevel", "error", "-threads", "1", "-i"])
            .arg(input_path)
            .args(["-frames:v", "1", "-vf", "scale='min(640,iw)':-2", "-q:v", "4", "-y"])
            .arg(&tmp)
            .status()
    };

    if status.map(|s| s.success()).unwrap_or(false) && tmp.exists() {
        let _ = fs::rename(&tmp, target);
    } else {
        let _ = fs::remove_file(&tmp);
    }
}

pub fn ensure_thumbnail(path: &Path, kind: &str) -> PathBuf {
    if let Some(existing) = resolve_existing_thumb(path) {
        return existing;
    }

    let size_bytes = fs::metadata(path).map(|m| m.len()).unwrap_or(0);
    if kind == "image" && size_bytes <= 450 * 1024 {
        return path.to_path_buf();
    }

    let target = hashed_thumb_target(path);
    let _ = fs::create_dir_all(thumb_cache_dir());

    let worker = get_worker();
    if let Ok(mut set) = worker.enqueued.lock() {
        if set.insert(target.clone()) {
            let _ = worker.sender.send(WallpaperTask::Thumbnail {
                path: path.to_path_buf(),
                target: target.clone(),
                is_video: kind == "video" || kind == "gif",
            });
        }
    }

    if target.exists() {
        target
    } else {
        path.to_path_buf()
    }
}

pub fn ensure_proxy(path: &Path, kind: &str) -> Option<PathBuf> {
    if kind != "video" {
        return None;
    }

    let name = path.file_name()?;
    let cache_dir = proxy_cache_dir();
    let name_str = name.to_string_lossy();
    let h = fast_path_hash(path);
    let hashed_proxy = cache_dir.join(format!("{name_str}_{h:08x}.mp4"));
    if hashed_proxy.exists() {
        return Some(hashed_proxy);
    }
    let legacy_proxy = cache_dir.join(format!("{name_str}.mp4"));
    if legacy_proxy.exists() {
        return Some(legacy_proxy);
    }

    let _ = fs::create_dir_all(&cache_dir);
    let worker = get_worker();
    if let Ok(mut set) = worker.enqueued.lock() {
        if set.insert(hashed_proxy.clone()) {
            let _ = worker.sender.send(WallpaperTask::Proxy {
                path: path.to_path_buf(),
                target: hashed_proxy,
            });
        }
    }

    Some(path.to_path_buf())
}

fn thumb_worker_pid_file() -> PathBuf {
    PathBuf::from("/tmp/nexa-wall-thumb-worker.pid")
}

fn is_thumb_worker_alive() -> bool {
    let pid_file = thumb_worker_pid_file();
    if let Ok(raw) = fs::read_to_string(&pid_file) {
        if let Ok(pid) = raw.trim().parse::<i32>() {
            if pid > 1 {
                let alive = unsafe { libc::kill(pid, 0) == 0 };
                if alive {
                    return true;
                }
            }
        }
    }
    false
}

/// Spawns a detached `nexad wallpaper thumb-worker [dir]` if not already running.
pub fn spawn_background_thumb_builder(dir: Option<&Path>) {
    if is_thumb_worker_alive() {
        return;
    }
    let home = env::var("HOME").unwrap_or_else(|_| String::from("/home/shnx"));
    let nexad_bin = PathBuf::from(&home).join(".config/nexa/rust/target/release/nexad");
    let bin_str = if nexad_bin.exists() {
        nexad_bin.to_string_lossy().to_string()
    } else {
        "nexad".to_string()
    };

    if let Some(d) = dir {
        let d_str = d.to_string_lossy().to_string();
        let _ = crate::hyprland::autostart::spawn_detached(
            &bin_str,
            &["wallpaper", "thumb-worker", &d_str],
            &[],
        );
    } else {
        let _ =
            crate::hyprland::autostart::spawn_detached(&bin_str, &["wallpaper", "thumb-worker"], &[]);
    }
}

/// Long-running background thumbnail & proxy generator invoked via `nexad wallpaper thumb-worker`.
pub fn run_thumb_worker(custom_dir: Option<&str>) {
    if is_thumb_worker_alive() {
        return;
    }
    let pid = std::process::id();
    let pid_file = thumb_worker_pid_file();
    let _ = fs::write(&pid_file, pid.to_string());

    let custom_path = custom_dir.map(expand_tilde_path);
    let entries = scan_entries_internal(custom_path.as_deref(), false);

    let _ = fs::create_dir_all(thumb_cache_dir());
    let _ = fs::create_dir_all(proxy_cache_dir());

    let mut work_items: Vec<(PathBuf, PathBuf, String)> = Vec::new();
    for e in &entries {
        let p = PathBuf::from(&e.path);
        if needs_thumbnail(&e.kind, e.size_bytes, e.width, e.height)
            && resolve_existing_thumb(&p).is_none()
        {
            work_items.push((p, hashed_thumb_target(Path::new(&e.path)), e.kind.clone()));
        }
    }

    if !work_items.is_empty() {
        // Two gentle worker threads so thousands of 4K images thumbnail rapidly without starving UI
        let queue = Arc::new(Mutex::new(work_items.into_iter()));
        thread::scope(|s| {
            for _ in 0..2 {
                let q = Arc::clone(&queue);
                s.spawn(move || {
                    loop {
                        let next_item = q.lock().ok().and_then(|mut it| it.next());
                        let Some((src, dst, kind)) = next_item else {
                            break;
                        };
                        if !dst.exists() {
                            encode_thumbnail_single(&src, &dst, kind == "video" || kind == "gif");
                        }
                        if kind == "video" {
                            let h = fast_path_hash(&src);
                            let fname = src
                                .file_name()
                                .map(|n| n.to_string_lossy().to_string())
                                .unwrap_or_default();
                            let proxy_dst = proxy_cache_dir().join(format!("{fname}_{h:08x}.mp4"));
                            let legacy_dst = proxy_cache_dir().join(format!("{fname}.mp4"));
                            if !proxy_dst.exists() && !legacy_dst.exists() {
                                encode_proxy_single(&src, &proxy_dst);
                            }
                        }
                    }
                });
            }
        });

        // Refresh persisted index with newly created thumbnail paths
        let _ = scan_entries_internal(custom_path.as_deref(), false);
    }

    let _ = fs::remove_file(&pid_file);
}

// ============================================================
// PERSISTENT DISK INDEX + PARALLEL SCANNER (10,000+ Wallpapers)
// ============================================================

static SCAN_CACHE: OnceLock<Mutex<HashMap<PathBuf, (SystemTime, Vec<WallpaperEntry>)>>> =
    OnceLock::new();

fn get_scan_cache() -> &'static Mutex<HashMap<PathBuf, (SystemTime, Vec<WallpaperEntry>)>> {
    SCAN_CACHE.get_or_init(|| Mutex::new(HashMap::new()))
}

pub fn clear_index_cache() {
    if let Ok(mut c) = get_scan_cache().lock() {
        c.clear();
    }
    let _ = fs::remove_file(index_cache_path());
}

fn load_persistent_index() -> PersistentIndex {
    let path = index_cache_path();
    if let Ok(raw) = fs::read_to_string(&path) {
        if let Ok(idx) = serde_json::from_str::<PersistentIndex>(&raw) {
            if idx.version == 2 {
                return idx;
            }
        }
    }
    PersistentIndex {
        version: 2,
        entries: HashMap::new(),
    }
}

fn save_persistent_index(idx: &PersistentIndex) {
    let path = index_cache_path();
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if let Ok(json) = serde_json::to_string(idx) {
        let _ = crate::core::fs_utils::atomic_write(&path, json);
    }
}

pub fn hex_to_hue(hex: &str) -> i32 {
    let clean = hex.trim().trim_start_matches('#');
    if clean.len() < 6 {
        return 99;
    }
    let r = u8::from_str_radix(&clean[0..2], 16).unwrap_or(0) as f32 / 255.0;
    let g = u8::from_str_radix(&clean[2..4], 16).unwrap_or(0) as f32 / 255.0;
    let b = u8::from_str_radix(&clean[4..6], 16).unwrap_or(0) as f32 / 255.0;

    let max = r.max(g).max(b);
    let min = r.min(g).min(b);
    let d = max - min;

    if max == 0.0 || d < 0.08 {
        return 99;
    }

    let mut h = if (max - r).abs() < f32::EPSILON {
        ((g - b) / d) % 6.0
    } else if (max - g).abs() < f32::EPSILON {
        (b - r) / d + 2.0
    } else {
        (r - g) / d + 4.0
    } * 60.0;

    if h < 0.0 {
        h += 360.0;
    }

    (((h + 15.0) % 360.0) / 30.0).floor() as i32
}

fn expand_tilde_path(d: &str) -> PathBuf {
    if let Some(stripped) = d.strip_prefix("~/") {
        if let Ok(home) = env::var("HOME") {
            return PathBuf::from(home).join(stripped);
        }
    }
    PathBuf::from(d)
}

fn collect_candidate_files(directory: &Path, recursive: bool) -> Vec<(PathBuf, u64, u64, &'static str)> {
    let mut raw_files = Vec::new();
    let root_wall_dir = wallpaper_dir();
    let slide_dir = slideshow_dir();
    let scanning_root = directory == root_wall_dir;
    let max_depth = if recursive { 4 } else { 1 };

    let walker = walkdir::WalkDir::new(directory)
        .max_depth(max_depth)
        .follow_links(true)
        .into_iter()
        .filter_entry(|e| {
            if e.depth() == 0 {
                return true;
            }
            let name = e.file_name().to_string_lossy();
            if name.starts_with('.')
                || name == "thumbs"
                || name == "proxies"
                || name == "slideshow_thumbs"
                || name == "gif_mp4"
            {
                return false;
            }
            // Keep dedicated Slideshow folder isolated unless explicitly browsing Slideshow
            if scanning_root && e.path() == slide_dir {
                return false;
            }
            true
        });

    for entry in walker.flatten() {
        let path = entry.path();
        if !path.is_file() {
            continue;
        }
        let Some(kind) = classify(path) else {
            continue;
        };
        let (size_bytes, mtime_secs) = match entry.metadata() {
            Ok(m) => {
                let sz = m.len();
                let mt = m
                    .modified()
                    .ok()
                    .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                    .map(|d| d.as_secs())
                    .unwrap_or(0);
                (sz, mt)
            }
            Err(_) => (0, 0),
        };
        raw_files.push((path.to_path_buf(), size_bytes, mtime_secs, kind));
    }
    raw_files
}

fn probe_single_uncached(
    path: &Path,
    size_bytes: u64,
    mtime_secs: u64,
    kind: &'static str,
) -> IndexedEntry {
    let name = path
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_default();

    let (mut width, mut height) = if kind == "image" || kind == "gif" {
        probe_image_dimensions(path)
    } else {
        (0, 0)
    };

    if width == 0 || height == 0 {
        let name_lower = name.to_lowercase();
        if name_lower.contains("3840x2160") || name_lower.contains("4k") {
            width = 3840;
            height = 2160;
        } else if name_lower.contains("2560x1440") || name_lower.contains("2k") {
            width = 2560;
            height = 1440;
        } else {
            width = 1920;
            height = 1080;
        }
    }

    let thumb = resolve_existing_thumb(path)
        .unwrap_or_else(|| path.to_path_buf())
        .display()
        .to_string();

    let proxy = if kind == "video" {
        let h = fast_path_hash(path);
        let hp = proxy_cache_dir().join(format!("{name}_{h:08x}.mp4"));
        let lp = proxy_cache_dir().join(format!("{name}.mp4"));
        if hp.exists() {
            hp.display().to_string()
        } else if lp.exists() {
            lp.display().to_string()
        } else {
            path.display().to_string()
        }
    } else {
        String::new()
    };

    let cached_info = crate::palette::cache::load_cached(path);
    let (primary_color, hue) = if let Some(info) = cached_info {
        let pri = info.palette.primary.clone();
        let h = hex_to_hue(&pri);
        (Some(pri), Some(h))
    } else {
        (None, None)
    };

    IndexedEntry {
        mtime_secs,
        size_bytes,
        kind: kind.to_string(),
        width,
        height,
        thumb,
        proxy,
        primary_color,
        hue,
    }
}

pub fn scan_entries(custom_dir: Option<&Path>) -> Vec<WallpaperEntry> {
    scan_entries_internal(custom_dir, true)
}

fn scan_entries_internal(custom_dir: Option<&Path>, spawn_thumbs: bool) -> Vec<WallpaperEntry> {
    let default_dir = wallpaper_dir();
    let directory = custom_dir.unwrap_or(&default_dir);
    let settings = super::settings::load_settings();
    let recursive = if custom_dir.is_some() && custom_dir == Some(slideshow_dir().as_path()) {
        false
    } else {
        settings.recursive_scan
    };

    if !directory.exists() {
        if custom_dir.is_none() {
            let slide = slideshow_dir();
            if slide.exists() && slide != *directory {
                return scan_entries_internal(Some(&slide), spawn_thumbs);
            }
        }
        return Vec::new();
    }

    // Fast in-process RAM cache check (when running inside a long-lived nexad process)
    let dir_mtime = fs::metadata(directory).and_then(|m| m.modified()).ok();
    if !recursive {
        if let Some(mtime) = dir_mtime {
            if let Ok(cache) = get_scan_cache().lock() {
                if let Some((cached_mtime, cached_entries)) = cache.get(directory) {
                    if *cached_mtime == mtime {
                        return cached_entries.clone();
                    }
                }
            }
        }
    }

    let mut raw_files = collect_candidate_files(directory, recursive);
    if raw_files.is_empty() && custom_dir.is_none() {
        let slide = slideshow_dir();
        if slide.exists() && slide != *directory {
            raw_files = collect_candidate_files(&slide, false);
        }
    }

    if raw_files.is_empty() {
        return Vec::new();
    }

    let mut disk_index = load_persistent_index();
    let mut dirty_index = false;
    let mut missing_thumbs = 0usize;

    // Separate cached hits vs uncached misses
    let mut misses: Vec<(String, PathBuf, u64, u64, &'static str)> = Vec::new();
    for (path, sz, mt, kind) in &raw_files {
        let key = path.to_string_lossy().to_string();
        let hit_valid = if let Some(cached) = disk_index.entries.get(&key) {
            cached.mtime_secs == *mt && cached.size_bytes == *sz
        } else {
            false
        };

        if !hit_valid {
            misses.push((key, path.clone(), *sz, *mt, *kind));
        }
    }

    // Parallel probe across CPU cores for any newly added / changed wallpapers
    if !misses.is_empty() {
        dirty_index = true;
        let worker_count = misses.len().min(8).max(1);
        let chunk_size = misses.len().div_ceil(worker_count);
        let probed_results: Mutex<Vec<(String, IndexedEntry)>> =
            Mutex::new(Vec::with_capacity(misses.len()));

        thread::scope(|s| {
            for chunk in misses.chunks(chunk_size) {
                let out_ref = &probed_results;
                s.spawn(move || {
                    let mut local = Vec::with_capacity(chunk.len());
                    for (key, p, sz, mt, kind) in chunk {
                        let entry = probe_single_uncached(p, *sz, *mt, kind);
                        local.push((key.clone(), entry));
                    }
                    if let Ok(mut guard) = out_ref.lock() {
                        guard.extend(local);
                    }
                });
            }
        });

        if let Ok(results) = probed_results.into_inner() {
            for (k, v) in results {
                disk_index.entries.insert(k, v);
            }
        }
    }

    // Assemble WallpaperEntry vector (refreshing thumb path if background worker finished new thumbs)
    let mut entries: Vec<WallpaperEntry> = Vec::with_capacity(raw_files.len());
    for (path, sz, mt, kind) in raw_files {
        let key = path.to_string_lossy().to_string();
        let name = path
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_default();
        let extension = path
            .extension()
            .map(|e| e.to_string_lossy().to_string())
            .unwrap_or_default();

        let (width, height, mut thumb, proxy, mut primary_color, mut hue) =
            if let Some(idx_e) = disk_index.entries.get(&key) {
                (
                    idx_e.width,
                    idx_e.height,
                    idx_e.thumb.clone(),
                    idx_e.proxy.clone(),
                    idx_e.primary_color.clone(),
                    idx_e.hue,
                )
            } else {
                (1920, 1080, key.clone(), String::new(), None, None)
            };

        // Check if background worker finished generating a fast thumbnail since last scan
        if thumb == key || !Path::new(&thumb).exists() {
            if let Some(found_thumb) = resolve_existing_thumb(&path) {
                let new_t = found_thumb.display().to_string();
                if new_t != thumb {
                    thumb = new_t.clone();
                    if let Some(idx_mut) = disk_index.entries.get_mut(&key) {
                        idx_mut.thumb = new_t;
                        dirty_index = true;
                    }
                }
            } else {
                thumb = key.clone();
                if needs_thumbnail(kind, sz, width, height) {
                    missing_thumbs += 1;
                }
            }
        }

        // Opportunistically pick up newly cached Matugen palette without re-probing missing ones
        if primary_color.is_none() {
            if let Some(info) = crate::palette::cache::load_cached(&path) {
                let pri = info.palette.primary.clone();
                let h = hex_to_hue(&pri);
                primary_color = Some(pri.clone());
                hue = Some(h);
                if let Some(idx_mut) = disk_index.entries.get_mut(&key) {
                    idx_mut.primary_color = Some(pri);
                    idx_mut.hue = Some(h);
                    dirty_index = true;
                }
            }
        }

        let aspect_ratio = if height > 0 {
            (width as f32) / (height as f32)
        } else {
            1.777
        };

        entries.push(WallpaperEntry {
            id: 0,
            name,
            kind: kind.to_string(),
            path: key,
            thumb,
            proxy,
            width,
            height,
            aspect_ratio,
            size_bytes: sz,
            mtime_secs: mt,
            formatted_size: format_size(sz),
            extension,
            primary_color,
            hue,
        });
    }

    // Default deterministic sort by name; caller can sort by Newest/Oldest/Size
    entries.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
    for (idx, item) in entries.iter_mut().enumerate() {
        item.id = idx;
    }

    if dirty_index {
        save_persistent_index(&disk_index);
    }

    if !recursive {
        if let Some(mtime) = dir_mtime {
            if let Ok(mut cache) = get_scan_cache().lock() {
                cache.insert(directory.to_path_buf(), (mtime, entries.clone()));
            }
        }
    }

    if spawn_thumbs && missing_thumbs > 0 {
        spawn_background_thumb_builder(Some(directory));
    }

    entries
}

fn normalize_match_path(p: &str) -> String {
    if p.trim().is_empty() {
        return String::new();
    }
    let clean = p.trim();
    if let Ok(canon) = Path::new(clean).canonicalize() {
        return canon.to_string_lossy().to_string();
    }
    clean.to_string()
}

fn find_matching_index(entries: &[WallpaperEntry], target_path: &str) -> i32 {
    if target_path.is_empty() {
        return -1;
    }
    let target_norm = normalize_match_path(target_path);
    for (idx, e) in entries.iter().enumerate() {
        if e.path == target_path || e.path == target_norm {
            return idx as i32;
        }
    }
    if let Some(fname) = Path::new(&target_norm).file_name().map(|n| n.to_string_lossy()) {
        for (idx, e) in entries.iter().enumerate() {
            if e.name == fname {
                return idx as i32;
            }
        }
    }
    -1
}

// ============================================================
// PUBLIC CLI & JSON DISPATCHERS
// ============================================================

pub fn print_list_json_with_options(opts: &ListQueryOptions) {
    let custom_path = opts.custom_dir.as_deref().map(expand_tilde_path);
    let mut entries = scan_entries(custom_path.as_deref());

    // 1. Media Type Filter
    if let Some(ref f) = opts.filter {
        let f_lower = f.trim().to_lowercase();
        if !f_lower.is_empty() && f_lower != "all" {
            entries.retain(|e| e.kind == f_lower);
        }
    }

    // 2. Search Query Filter
    if let Some(ref q) = opts.search {
        let q_lower = q.trim().to_lowercase();
        if !q_lower.is_empty() {
            entries.retain(|e| e.name.to_lowercase().contains(&q_lower));
        }
    }

    // 3. Hue Bucket Filter
    if let Some(hue_bucket) = opts.hue {
        if hue_bucket >= 0 {
            entries.retain(|e| match e.hue {
                Some(h) => h == hue_bucket,
                None => false,
            });
        }
    }

    // 4. Sorting (Newest, Oldest, Name, Size)
    let sort_mode = opts
        .sort
        .as_deref()
        .unwrap_or("Newest")
        .trim()
        .to_lowercase();
    match sort_mode.as_str() {
        "newest" => {
            entries.sort_by(|a, b| {
                b.mtime_secs
                    .cmp(&a.mtime_secs)
                    .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
            });
        }
        "oldest" => {
            entries.sort_by(|a, b| {
                a.mtime_secs
                    .cmp(&b.mtime_secs)
                    .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
            });
        }
        "size" => {
            entries.sort_by(|a, b| b.size_bytes.cmp(&a.size_bytes));
        }
        _ => {
            // "name"
            entries.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
        }
    }

    for (idx, e) in entries.iter_mut().enumerate() {
        e.id = idx;
    }

    let (current_desktop, current_desktop_name) = super::apply::get_current_desktop();
    let (current_lock, current_lock_name) = super::apply::get_current_lock();
    let active_desktop_index = find_matching_index(&entries, &current_desktop);
    let active_lock_index = find_matching_index(&entries, &current_lock);
    let slideshow_enabled = super::slideshow::load_config().enabled;

    let payload = WallpaperListPayload {
        current_desktop,
        current_desktop_name,
        current_lock,
        current_lock_name,
        active_desktop_index,
        active_lock_index,
        slideshow_enabled,
        total: entries.len(),
        wallpapers: entries,
    };

    if let Ok(json) = serde_json::to_string(&payload) {
        println!("{json}");
    } else {
        println!("{{\"total\":0,\"wallpapers\":[]}}");
    }
}

pub fn print_list_json(filter: Option<&str>, custom_dir: Option<&str>) {
    let settings = super::settings::load_settings();
    let opts = ListQueryOptions {
        filter: filter.map(|s| s.to_string()),
        custom_dir: custom_dir.map(|s| s.to_string()),
        sort: Some(settings.default_sort),
        search: None,
        hue: None,
    };
    print_list_json_with_options(&opts);
}

pub fn print_list(dir: Option<&str>) {
    let custom_path = dir.map(expand_tilde_path);
    for entry in scan_entries(custom_path.as_deref()) {
        println!("{}|{}|{}|{}", entry.kind, entry.path, entry.thumb, entry.proxy);
    }
}

pub fn print_search(query: &str) {
    let query = query.trim().to_lowercase();
    for entry in scan_entries(None) {
        if query.is_empty() || entry.name.to_lowercase().contains(&query) {
            println!("{}|{}|{}|{}", entry.kind, entry.path, entry.thumb, entry.proxy);
        }
    }
}

pub fn print_search_json(query: &str) {
    let settings = super::settings::load_settings();
    let opts = ListQueryOptions {
        filter: None,
        custom_dir: None,
        sort: Some(settings.default_sort),
        search: Some(query.to_string()),
        hue: None,
    };
    print_list_json_with_options(&opts);
}

pub fn refresh() {
    clear_index_cache();
    let wallpapers = scan_entries(None);
    spawn_background_thumb_builder(None);
    println!("indexed={}", wallpapers.len());
}

pub fn generate_slideshow_thumbs() -> Result<(), String> {
    let slide = slideshow_dir();
    if slide.exists() {
        spawn_background_thumb_builder(Some(&slide));
    }
    Ok(())
}
