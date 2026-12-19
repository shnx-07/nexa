use serde::{Deserialize, Serialize};
use std::{
    collections::{HashMap, HashSet},
    env, fs,
    io::Write,
    os::unix::{fs::PermissionsExt, process::CommandExt},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::{Arc, Mutex, OnceLock},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use walkdir::{DirEntry, WalkDir};

// ============================================================
// SEARCH ENTRY DEFINITIONS
// ============================================================

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SearchEntry {
    pub id: usize,
    pub kind: String, // "app", "appimage", "file", "folder"
    pub name: String,
    pub path: String, // Canonical absolute path
    #[serde(default)]
    pub location: String,
    pub exec: String,
    pub icon: String,
    #[serde(default)]
    pub terminal: bool,
    #[serde(default)]
    pub generic_name: String,
    #[serde(default)]
    pub keywords: String,
    #[serde(default)]
    pub description: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SearchResult {
    pub id: usize,
    pub kind: String,
    pub name: String,
    pub path: String,
    #[serde(default)]
    pub location: String,
    pub exec: String,
    pub icon: String,
    pub score: i32,
    #[serde(default)]
    pub terminal: bool,
    #[serde(default)]
    pub description: String,
}

// ============================================================
// PATHS & DIRECTORIES
// ============================================================

fn home_dir() -> PathBuf {
    env::var("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from("/tmp"))
}

fn cache_dir() -> PathBuf {
    home_dir().join(".cache").join("nexa")
}

fn cache_path() -> PathBuf {
    cache_dir().join("search-index.json")
}

fn apps_cache_path() -> PathBuf {
    cache_dir().join("search-apps.json")
}

fn files_cache_path() -> PathBuf {
    cache_dir().join("search-files.json")
}

fn frecency_cache_path() -> PathBuf {
    cache_dir().join("search-frecency.json")
}

// ============================================================
// IN-MEMORY DAEMON INDEX & FRECENCY ENGINE
// ============================================================

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
struct FrecencyRecord {
    count: u32,
    last_used: u64,
}

struct CachedIndexState {
    entries: Arc<Vec<SearchEntry>>,
    apps_mtime: Option<SystemTime>,
    files_mtime: Option<SystemTime>,
    last_stat_check: Instant,
    last_dir_check: Instant,
}

static INDEX_CACHE: OnceLock<Mutex<Option<CachedIndexState>>> = OnceLock::new();
static FRECENCY_CACHE: OnceLock<Mutex<Option<HashMap<String, FrecencyRecord>>>> = OnceLock::new();

fn now_unix_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn file_mtime(path: &Path) -> Option<SystemTime> {
    fs::metadata(path).ok().and_then(|m| m.modified().ok())
}

fn load_frecency_map() -> HashMap<String, FrecencyRecord> {
    let cell = FRECENCY_CACHE.get_or_init(|| Mutex::new(None));
    if let Ok(mut guard) = cell.lock() {
        if let Some(ref map) = *guard {
            return map.clone();
        }
        let map: HashMap<String, FrecencyRecord> = fs::read_to_string(frecency_cache_path())
            .ok()
            .and_then(|raw| serde_json::from_str(&raw).ok())
            .unwrap_or_default();
        *guard = Some(map.clone());
        return map;
    }
    HashMap::new()
}

pub(crate) fn record_frecency_launch(path: &str) {
    let trimmed = path.trim();
    if trimmed.is_empty() || trimmed.starts_with("copy:") || trimmed.starts_with("window:") {
        return;
    }
    let now = now_unix_secs();
    let cell = FRECENCY_CACHE.get_or_init(|| Mutex::new(None));
    let snapshot = if let Ok(mut guard) = cell.lock() {
        let map = guard.get_or_insert_with(|| {
            fs::read_to_string(frecency_cache_path())
                .ok()
                .and_then(|raw| serde_json::from_str(&raw).ok())
                .unwrap_or_default()
        });
        let entry = map.entry(trimmed.to_string()).or_default();
        entry.count = entry.count.saturating_add(1);
        entry.last_used = now;

        if map.len() > 500 {
            let mut pairs: Vec<(String, u64)> =
                map.iter().map(|(k, v)| (k.clone(), v.last_used)).collect();
            pairs.sort_by_key(|(_, ts)| *ts);
            let remove_count = map.len() - 450;
            for (k, _) in pairs.into_iter().take(remove_count) {
                map.remove(&k);
            }
        }
        Some(map.clone())
    } else {
        None
    };

    if let Some(map) = snapshot {
        if let Ok(json) = serde_json::to_string(&map) {
            let _ = crate::core::fs_utils::atomic_write(frecency_cache_path(), json);
        }
    }
}

pub(crate) fn frecency_boost_for_paths() -> HashMap<String, (i32, u64)> {
    let map = load_frecency_map();
    let now = now_unix_secs();
    map.into_iter()
        .filter_map(|(k, rec)| {
            if rec.count == 0 {
                return None;
            }
            let age = now.saturating_sub(rec.last_used);
            let w = if age < 4 * 3600 {
                1.0
            } else if age < 24 * 3600 {
                0.78
            } else if age < 7 * 24 * 3600 {
                0.52
            } else if age < 30 * 24 * 3600 {
                0.30
            } else {
                0.15
            };
            let s = (((rec.count.min(40) as f64).ln_1p() * 38.0 * w).round() as i32).clamp(1, 145);
            Some((k, (s, rec.last_used)))
        })
        .collect()
}

fn frecency_score_for(path: &str, now_secs: u64, map: &HashMap<String, FrecencyRecord>) -> i32 {
    let Some(rec) = map.get(path) else {
        return 0;
    };
    if rec.count == 0 {
        return 0;
    }
    let age = now_secs.saturating_sub(rec.last_used);
    let recency_weight = if age < 4 * 3600 {
        1.0
    } else if age < 24 * 3600 {
        0.78
    } else if age < 7 * 24 * 3600 {
        0.52
    } else if age < 30 * 24 * 3600 {
        0.30
    } else {
        0.15
    };
    let count_factor = (rec.count.min(40) as f64).ln_1p();
    ((count_factor * 38.0 * recency_weight).round() as i32).clamp(1, 145)
}

fn get_cached_index() -> Result<Arc<Vec<SearchEntry>>, String> {
    let cell = INDEX_CACHE.get_or_init(|| Mutex::new(None));
    let mut guard = cell
        .lock()
        .map_err(|_| "search cache lock poisoned".to_string())?;

    let now = Instant::now();
    if let Some(ref mut state) = *guard {
        if state.last_stat_check.elapsed() < Duration::from_secs(3) {
            return Ok(Arc::clone(&state.entries));
        }
        state.last_stat_check = now;

        let cur_apps_mtime = file_mtime(&apps_cache_path());
        let cur_files_mtime = file_mtime(&files_cache_path());
        let mut dir_invalidated = false;

        if state.last_dir_check.elapsed() >= Duration::from_secs(15) {
            state.last_dir_check = now;
            if let Some(cache_mt) = cur_apps_mtime {
                if get_app_dirs_max_mtime() > cache_mt {
                    dir_invalidated = true;
                }
            } else {
                dir_invalidated = true;
            }
        }

        if !dir_invalidated
            && cur_apps_mtime == state.apps_mtime
            && cur_files_mtime == state.files_mtime
        {
            return Ok(Arc::clone(&state.entries));
        }
    }

    let loaded = Arc::new(load_index()?);
    *guard = Some(CachedIndexState {
        entries: Arc::clone(&loaded),
        apps_mtime: file_mtime(&apps_cache_path()),
        files_mtime: file_mtime(&files_cache_path()),
        last_stat_check: now,
        last_dir_check: now,
    });
    Ok(loaded)
}

fn update_cached_index(entries: Vec<SearchEntry>) {
    let cell = INDEX_CACHE.get_or_init(|| Mutex::new(None));
    if let Ok(mut guard) = cell.lock() {
        let now = Instant::now();
        *guard = Some(CachedIndexState {
            entries: Arc::new(entries),
            apps_mtime: file_mtime(&apps_cache_path()),
            files_mtime: file_mtime(&files_cache_path()),
            last_stat_check: now,
            last_dir_check: now,
        });
    }
}

// ============================================================
// OMNIBAR EVALUATORS (MATH / UNITS / HEX COLORS / OPEN WINDOWS)
// ============================================================

fn format_number(val: f64) -> String {
    if !val.is_finite() {
        return String::new();
    }
    let rounded = val.round();
    if (val - rounded).abs() < 1e-9 && rounded.abs() < 1e15 {
        return format!("{}", rounded as i64);
    }
    let s = format!("{val:.8}");
    let trimmed = s.trim_end_matches('0').trim_end_matches('.');
    if trimmed == "-0" {
        "0".to_string()
    } else {
        trimmed.to_string()
    }
}

struct MathParser<'a> {
    bytes: &'a [u8],
    pos: usize,
    saw_op_or_fn: bool,
    term_standalone_pct: bool,
}

impl<'a> MathParser<'a> {
    fn new(input: &'a str) -> Self {
        Self {
            bytes: input.as_bytes(),
            pos: 0,
            saw_op_or_fn: false,
            term_standalone_pct: false,
        }
    }

    fn skip_ws(&mut self) {
        while self.pos < self.bytes.len() && self.bytes[self.pos].is_ascii_whitespace() {
            self.pos += 1;
        }
    }

    fn peek(&mut self) -> Option<u8> {
        self.skip_ws();
        self.bytes.get(self.pos).copied()
    }

    fn parse_expr(&mut self) -> Option<f64> {
        let mut lhs = self.parse_term()?;
        while let Some(b) = self.peek() {
            if b == b'+' || b == b'-' {
                self.pos += 1;
                self.saw_op_or_fn = true;
                let rhs = self.parse_term()?;
                if self.term_standalone_pct {
                    // "100 + 18%" -> 118, "100 - 18%" -> 82 (rhs is already divided by 100)
                    lhs = if b == b'+' {
                        lhs * (1.0 + rhs)
                    } else {
                        lhs * (1.0 - rhs)
                    };
                } else {
                    lhs = if b == b'+' { lhs + rhs } else { lhs - rhs };
                }
            } else {
                break;
            }
        }
        Some(lhs)
    }

    fn parse_term(&mut self) -> Option<f64> {
        let mut lhs = self.parse_power()?;
        let mut had_mul_or_div = false;
        let mut trailing_pct = false;
        loop {
            self.skip_ws();
            if self.pos >= self.bytes.len() {
                break;
            }
            // Check UTF-8 '×' (0xC3 0x97) or '÷' (0xC3 0xB7)
            if self.pos + 1 < self.bytes.len() && self.bytes[self.pos] == 0xC3 {
                if self.bytes[self.pos + 1] == 0x97 {
                    self.pos += 2;
                    self.saw_op_or_fn = true;
                    had_mul_or_div = true;
                    trailing_pct = false;
                    let rhs = self.parse_power()?;
                    lhs *= rhs;
                    continue;
                } else if self.bytes[self.pos + 1] == 0xB7 {
                    self.pos += 2;
                    self.saw_op_or_fn = true;
                    had_mul_or_div = true;
                    trailing_pct = false;
                    let rhs = self.parse_power()?;
                    if rhs == 0.0 {
                        return None;
                    }
                    lhs /= rhs;
                    continue;
                }
            }

            let b = self.bytes[self.pos];
            if b == b'*' && self.bytes.get(self.pos + 1) != Some(&b'*') {
                self.pos += 1;
                self.saw_op_or_fn = true;
                had_mul_or_div = true;
                trailing_pct = false;
                let rhs = self.parse_power()?;
                lhs *= rhs;
                // Support "150 * 18%" where % trails the multiplied factor
                self.skip_ws();
                if self.pos < self.bytes.len() && self.bytes[self.pos] == b'%' {
                    let after = self.pos + 1;
                    let mut look = after;
                    while look < self.bytes.len() && self.bytes[look].is_ascii_whitespace() {
                        look += 1;
                    }
                    let has_rhs = look < self.bytes.len()
                        && (self.bytes[look].is_ascii_digit()
                            || self.bytes[look] == b'('
                            || self.bytes[look] == b'.'
                            || self.bytes[look].is_ascii_alphabetic());
                    if !has_rhs {
                        self.pos += 1;
                        lhs /= 100.0;
                    }
                }
            } else if b == b'/' {
                self.pos += 1;
                self.saw_op_or_fn = true;
                had_mul_or_div = true;
                trailing_pct = false;
                let rhs = self.parse_power()?;
                if rhs == 0.0 {
                    return None;
                }
                lhs /= rhs;
            } else if b == b'%' {
                // If followed by another factor, treat as modulo or "% of"; otherwise trailing percent (/ 100)
                let after = self.pos + 1;
                let mut look = after;
                while look < self.bytes.len() && self.bytes[look].is_ascii_whitespace() {
                    look += 1;
                }
                let has_rhs = look < self.bytes.len()
                    && (self.bytes[look].is_ascii_digit()
                        || self.bytes[look] == b'('
                        || self.bytes[look] == b'.'
                        || self.bytes[look].is_ascii_alphabetic());
                self.pos += 1;
                self.saw_op_or_fn = true;
                if has_rhs {
                    had_mul_or_div = true;
                    trailing_pct = false;
                    // Check for "% of <expr>"
                    if self.bytes[look..].len() >= 3
                        && self.bytes[look..look + 2].eq_ignore_ascii_case(b"of")
                        && self.bytes[look + 2].is_ascii_whitespace()
                    {
                        self.pos = look + 2;
                        let rhs = self.parse_power()?;
                        lhs = (lhs / 100.0) * rhs;
                    } else {
                        let rhs = self.parse_power()?;
                        if rhs == 0.0 {
                            return None;
                        }
                        lhs %= rhs;
                    }
                } else {
                    lhs /= 100.0;
                    trailing_pct = !had_mul_or_div;
                }
            } else {
                break;
            }
        }
        self.term_standalone_pct = trailing_pct;
        Some(lhs)
    }

    fn parse_power(&mut self) -> Option<f64> {
        let base = self.parse_unary()?;
        self.skip_ws();
        if self.pos < self.bytes.len() {
            if self.bytes[self.pos] == b'^' {
                self.pos += 1;
                self.saw_op_or_fn = true;
                let exp = self.parse_power()?;
                return Some(base.powf(exp));
            }
            if self.pos + 1 < self.bytes.len()
                && self.bytes[self.pos] == b'*'
                && self.bytes[self.pos + 1] == b'*'
            {
                self.pos += 2;
                self.saw_op_or_fn = true;
                let exp = self.parse_power()?;
                return Some(base.powf(exp));
            }
        }
        Some(base)
    }

    fn parse_unary(&mut self) -> Option<f64> {
        match self.peek()? {
            b'+' => {
                self.pos += 1;
                self.parse_unary()
            }
            b'-' => {
                self.pos += 1;
                self.saw_op_or_fn = true;
                self.parse_unary().map(|v| -v)
            }
            _ => self.parse_primary(),
        }
    }

    fn parse_primary(&mut self) -> Option<f64> {
        let b = self.peek()?;
        if b == b'(' {
            self.pos += 1;
            let val = self.parse_expr()?;
            if self.peek()? != b')' {
                return None;
            }
            self.pos += 1;
            return Some(val);
        }

        // Hex or Binary literal: 0xff, 0b1010
        if b == b'0' && self.pos + 2 <= self.bytes.len() {
            if let Some(&prefix) = self.bytes.get(self.pos + 1) {
                if prefix == b'x' || prefix == b'X' {
                    self.pos += 2;
                    let start = self.pos;
                    while self.pos < self.bytes.len()
                        && (self.bytes[self.pos].is_ascii_hexdigit()
                            || self.bytes[self.pos] == b'_')
                    {
                        self.pos += 1;
                    }
                    if self.pos == start {
                        return None;
                    }
                    let clean: String = std::str::from_utf8(&self.bytes[start..self.pos])
                        .ok()?
                        .chars()
                        .filter(|c| *c != '_')
                        .collect();
                    let v = u64::from_str_radix(&clean, 16).ok()?;
                    return Some(v as f64);
                } else if prefix == b'b' || prefix == b'B' {
                    self.pos += 2;
                    let start = self.pos;
                    while self.pos < self.bytes.len()
                        && (matches!(self.bytes[self.pos], b'0' | b'1' | b'_'))
                    {
                        self.pos += 1;
                    }
                    if self.pos == start {
                        return None;
                    }
                    let clean: String = std::str::from_utf8(&self.bytes[start..self.pos])
                        .ok()?
                        .chars()
                        .filter(|c| *c != '_')
                        .collect();
                    let v = u64::from_str_radix(&clean, 2).ok()?;
                    return Some(v as f64);
                }
            }
        }

        // Decimal number
        if b.is_ascii_digit() || b == b'.' {
            let start = self.pos;
            while self.pos < self.bytes.len()
                && (self.bytes[self.pos].is_ascii_digit()
                    || matches!(self.bytes[self.pos], b'.' | b'_'))
            {
                self.pos += 1;
            }
            // Scientific notation e.g. 1.5e4
            if self.pos < self.bytes.len() && matches!(self.bytes[self.pos], b'e' | b'E') {
                let mut look = self.pos + 1;
                if look < self.bytes.len() && matches!(self.bytes[look], b'+' | b'-') {
                    look += 1;
                }
                if look < self.bytes.len() && self.bytes[look].is_ascii_digit() {
                    self.pos = look;
                    while self.pos < self.bytes.len() && self.bytes[self.pos].is_ascii_digit() {
                        self.pos += 1;
                    }
                }
            }
            let raw = std::str::from_utf8(&self.bytes[start..self.pos]).ok()?;
            let clean: String = raw.chars().filter(|c| *c != '_').collect();
            return clean.parse::<f64>().ok();
        }

        // Identifier (constant or function)
        if b.is_ascii_alphabetic() {
            let start = self.pos;
            while self.pos < self.bytes.len() && self.bytes[self.pos].is_ascii_alphanumeric() {
                self.pos += 1;
            }
            let ident = std::str::from_utf8(&self.bytes[start..self.pos])
                .ok()?
                .to_lowercase();
            if self.peek() == Some(b'(') {
                self.pos += 1;
                self.saw_op_or_fn = true;
                let arg = self.parse_expr()?;
                if self.peek()? != b')' {
                    return None;
                }
                self.pos += 1;
                let res = match ident.as_str() {
                    "sqrt" => arg.sqrt(),
                    "abs" => arg.abs(),
                    "round" => arg.round(),
                    "floor" => arg.floor(),
                    "ceil" => arg.ceil(),
                    "sin" => arg.sin(),
                    "cos" => arg.cos(),
                    "tan" => arg.tan(),
                    "ln" => arg.ln(),
                    "log" | "log10" => arg.log10(),
                    "log2" => arg.log2(),
                    _ => return None,
                };
                return if res.is_finite() { Some(res) } else { None };
            }

            return match ident.as_str() {
                "pi" => Some(std::f64::consts::PI),
                "tau" => Some(std::f64::consts::TAU),
                "e" => Some(std::f64::consts::E),
                _ => None,
            };
        }

        None
    }
}

fn eval_unit_conversion(query: &str) -> Option<(String, String)> {
    let trimmed = query.trim().trim_start_matches('=').trim();
    let lower = trimmed.to_lowercase();

    // Match "<value><optional space><from_unit> (to|in|->) <to_unit>"
    let sep_candidates = [" to ", " in ", " -> "];
    let mut split_pair: Option<(&str, &str)> = None;
    for sep in &sep_candidates {
        if let Some(idx) = lower.rfind(sep) {
            split_pair = Some((&trimmed[..idx], &lower[idx + sep.len()..]));
            break;
        }
    }
    let (lhs_raw, to_unit) = split_pair?;
    let lhs_raw = lhs_raw.trim();
    let to_unit = to_unit.trim();
    if lhs_raw.is_empty() || to_unit.is_empty() {
        return None;
    }

    // Programmer base conversions: "255 to hex", "0xff to dec", "42 to bin"
    if matches!(to_unit, "hex" | "bin" | "binary" | "dec" | "decimal" | "oct") {
        let int_val: i64 = if let Some(h) = lhs_raw.strip_prefix("0x").or_else(|| lhs_raw.strip_prefix("0X")) {
            i64::from_str_radix(&h.replace('_', ""), 16).ok()?
        } else if let Some(b) = lhs_raw.strip_prefix("0b").or_else(|| lhs_raw.strip_prefix("0B")) {
            i64::from_str_radix(&b.replace('_', ""), 2).ok()?
        } else {
            lhs_raw.replace('_', "").parse::<i64>().ok()?
        };
        let out = match to_unit {
            "hex" => format!("0x{int_val:X}"),
            "bin" | "binary" => format!("0b{int_val:b}"),
            "oct" => format!("0o{int_val:o}"),
            _ => format!("{int_val}"),
        };
        return Some((out.clone(), out));
    }

    // Split numeric part and from_unit from lhs_raw
    let mut split_idx = 0;
    for (i, ch) in lhs_raw.char_indices() {
        if ch.is_ascii_digit() || matches!(ch, '.' | '-' | '+' | '_') {
            split_idx = i + ch.len_utf8();
        } else {
            break;
        }
    }
    if split_idx == 0 {
        return None;
    }
    let num_str = lhs_raw[..split_idx].replace('_', "");
    let val: f64 = num_str.parse().ok()?;
    let from_unit = lhs_raw[split_idx..].trim().to_lowercase();
    if from_unit.is_empty() {
        return None;
    }

    // Temperature
    let norm_temp = |u: &str| match u {
        "c" | "°c" | "celsius" => Some('c'),
        "f" | "°f" | "fahrenheit" => Some('f'),
        "k" | "kelvin" => Some('k'),
        _ => None,
    };
    if let (Some(f_t), Some(t_t)) = (norm_temp(&from_unit), norm_temp(to_unit)) {
        let celsius = match f_t {
            'c' => val,
            'f' => (val - 32.0) * 5.0 / 9.0,
            'k' => val - 273.15,
            _ => return None,
        };
        let (res, suffix) = match t_t {
            'c' => (celsius, "°C"),
            'f' => (celsius * 9.0 / 5.0 + 32.0, "°F"),
            'k' => (celsius + 273.15, "K"),
            _ => return None,
        };
        let num = format_number(res);
        let disp = format!("{num} {suffix}");
        return Some((disp.clone(), num));
    }

    // Linear unit families: (family_id, factor_to_base, canonical_label)
    let unit_meta = |u: &str| -> Option<(&'static str, f64, &'static str)> {
        match u {
            // CSS (base: px, 1rem = 16px)
            "px" | "pixel" | "pixels" => Some(("css", 1.0, "px")),
            "rem" => Some(("css", 16.0, "rem")),
            "em" => Some(("css", 16.0, "em")),
            "pt" => Some(("css", 16.0 / 12.0, "pt")),
            // Length (base: m)
            "mm" => Some(("len", 0.001, "mm")),
            "cm" => Some(("len", 0.01, "cm")),
            "m" | "meter" | "meters" => Some(("len", 1.0, "m")),
            "km" | "kilometer" | "kilometers" => Some(("len", 1000.0, "km")),
            "in" | "inch" | "inches" => Some(("len", 0.0254, "in")),
            "ft" | "foot" | "feet" => Some(("len", 0.3048, "ft")),
            "yd" | "yard" | "yards" => Some(("len", 0.9144, "yd")),
            "mi" | "mile" | "miles" => Some(("len", 1609.344, "mi")),
            // Data (base: bytes, 1024-based)
            "b" | "byte" | "bytes" => Some(("data", 1.0, "B")),
            "kb" | "kib" => Some(("data", 1024.0, "KB")),
            "mb" | "mib" => Some(("data", 1024.0 * 1024.0, "MB")),
            "gb" | "gib" => Some(("data", 1024.0 * 1024.0 * 1024.0, "GB")),
            "tb" | "tib" => Some(("data", 1024.0 * 1024.0 * 1024.0 * 1024.0, "TB")),
            // Time (base: seconds)
            "ms" | "msec" => Some(("time", 0.001, "ms")),
            "s" | "sec" | "secs" | "second" | "seconds" => Some(("time", 1.0, "s")),
            "min" | "mins" | "minute" | "minutes" => Some(("time", 60.0, "min")),
            "h" | "hr" | "hrs" | "hour" | "hours" => Some(("time", 3600.0, "hr")),
            "d" | "day" | "days" => Some(("time", 86400.0, "days")),
            // Mass (base: grams)
            "mg" => Some(("mass", 0.001, "mg")),
            "g" | "gram" | "grams" => Some(("mass", 1.0, "g")),
            "kg" | "kilogram" | "kilograms" => Some(("mass", 1000.0, "kg")),
            "oz" | "ounce" | "ounces" => Some(("mass", 28.349523125, "oz")),
            "lb" | "lbs" | "pound" | "pounds" => Some(("mass", 453.59237, "lb")),
            _ => None,
        }
    };

    let (fam_a, fac_a, _) = unit_meta(&from_unit)?;
    let (fam_b, fac_b, label_b) = unit_meta(to_unit)?;
    if fam_a != fam_b {
        return None;
    }
    let converted = (val * fac_a) / fac_b;
    let num = format_number(converted);
    if num.is_empty() {
        return None;
    }
    let display = if fam_b == "css" {
        format!("{num}{label_b}")
    } else {
        format!("{num} {label_b}")
    };
    Some((display.clone(), display))
}

fn eval_omnibar_calc(query: &str) -> Option<SearchResult> {
    let trimmed = query.trim();
    if trimmed.is_empty()
        || trimmed.starts_with('/')
        || trimmed.starts_with('~')
        || trimmed.starts_with('#')
    {
        return None;
    }

    if let Some((display, copy_val)) = eval_unit_conversion(trimmed) {
        return Some(SearchResult {
            id: 990_001,
            kind: "calc".to_string(),
            name: format!("= {display}"),
            path: format!("copy:{copy_val}"),
            location: "Unit Conversion".to_string(),
            exec: copy_val,
            icon: String::new(),
            score: 6500,
            terminal: false,
            description: format!("{trimmed}  •  Press Enter to copy"),
        });
    }

    let explicit_eq = trimmed.starts_with('=');
    let expr = trimmed.trim_start_matches('=').trim();
    if expr.is_empty() {
        return None;
    }

    let mut parser = MathParser::new(expr);
    let val = parser.parse_expr()?;
    parser.skip_ws();
    if parser.pos != parser.bytes.len() || !val.is_finite() {
        return None;
    }
    if !explicit_eq && !parser.saw_op_or_fn {
        return None;
    }

    let formatted = format_number(val);
    if formatted.is_empty() {
        return None;
    }

    Some(SearchResult {
        id: 990_000,
        kind: "calc".to_string(),
        name: format!("= {formatted}"),
        path: format!("copy:{formatted}"),
        location: "Calculator".to_string(),
        exec: formatted,
        icon: String::new(),
        score: 6500,
        terminal: false,
        description: format!("{expr}  •  Press Enter to copy"),
    })
}

fn rgb_to_hsl(r: u8, g: u8, b: u8) -> (u16, u8, u8) {
    let rf = r as f64 / 255.0;
    let gf = g as f64 / 255.0;
    let bf = b as f64 / 255.0;
    let max = rf.max(gf).max(bf);
    let min = rf.min(gf).min(bf);
    let l = (max + min) / 2.0;
    if (max - min).abs() < 1e-9 {
        return (0, 0, (l * 100.0).round() as u8);
    }
    let d = max - min;
    let s = if l > 0.5 {
        d / (2.0 - max - min)
    } else {
        d / (max + min)
    };
    let mut h = if (max - rf).abs() < 1e-9 {
        (gf - bf) / d + if gf < bf { 6.0 } else { 0.0 }
    } else if (max - gf).abs() < 1e-9 {
        (bf - rf) / d + 2.0
    } else {
        (rf - gf) / d + 4.0
    };
    h /= 6.0;
    (
        (h * 360.0).round() as u16 % 360,
        (s * 100.0).round() as u8,
        (l * 100.0).round() as u8,
    )
}

fn eval_omnibar_color(query: &str) -> Option<SearchResult> {
    let trimmed = query.trim();
    let (r, g, b, copy_target) = if let Some(hex) = trimmed.strip_prefix('#') {
        if !hex.chars().all(|c| c.is_ascii_hexdigit()) {
            return None;
        }
        match hex.len() {
            3 => {
                let r = u8::from_str_radix(&hex[0..1].repeat(2), 16).ok()?;
                let g = u8::from_str_radix(&hex[1..2].repeat(2), 16).ok()?;
                let b = u8::from_str_radix(&hex[2..3].repeat(2), 16).ok()?;
                (r, g, b, format!("rgb({r}, {g}, {b})"))
            }
            6 | 8 => {
                let r = u8::from_str_radix(&hex[0..2], 16).ok()?;
                let g = u8::from_str_radix(&hex[2..4], 16).ok()?;
                let b = u8::from_str_radix(&hex[4..6], 16).ok()?;
                (r, g, b, format!("rgb({r}, {g}, {b})"))
            }
            _ => return None,
        }
    } else {
        let lower = trimmed.to_lowercase();
        let inner = lower
            .strip_prefix("rgb(")
            .or_else(|| lower.strip_prefix("rgba("))
            .and_then(|s| s.strip_suffix(')'))?;
        let nums: Vec<&str> = inner.split(',').map(|s| s.trim()).collect();
        if nums.len() < 3 || nums.len() > 4 {
            return None;
        }
        let r: u8 = nums[0].parse().ok()?;
        let g: u8 = nums[1].parse().ok()?;
        let b: u8 = nums[2].parse().ok()?;
        (r, g, b, format!("#{r:02X}{g:02X}{b:02X}"))
    };

    let hex_upper = format!("#{r:02X}{g:02X}{b:02X}");
    let (h, s, l) = rgb_to_hsl(r, g, b);

    Some(SearchResult {
        id: 990_002,
        kind: "color".to_string(),
        name: format!("{hex_upper}  •  rgb({r}, {g}, {b})"),
        path: format!("copy:{copy_target}"),
        location: "Color Swatch".to_string(),
        exec: copy_target.clone(),
        icon: hex_upper,
        score: 6400,
        terminal: false,
        description: format!("hsl({h}°, {s}%, {l}%)  •  Press Enter to copy {copy_target}"),
    })
}

fn resolve_window_icon(class: &str, entries: &[SearchEntry]) -> String {
    let low = class.trim().to_lowercase();
    if low.is_empty() {
        return "application-x-executable".to_string();
    }
    for e in entries {
        if e.kind != "app" && e.kind != "appimage" {
            continue;
        }
        let stem = Path::new(&e.path)
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("")
            .to_lowercase();
        let name_low = e.name.to_lowercase();
        if stem == low || name_low == low || stem.ends_with(&format!(".{low}")) {
            if !e.icon.is_empty() {
                return e.icon.clone();
            }
        }
    }
    class.to_string()
}

fn eval_omnibar_windows(query: &str, entries: &[SearchEntry]) -> Vec<SearchResult> {
    let trimmed = query.trim();
    let lower = trimmed.to_lowercase();
    let explicit_filter: Option<&str> = if lower == "w" || lower == "win" || lower == "win:" {
        Some("")
    } else if let Some(rest) = trimmed
        .strip_prefix("w ")
        .or_else(|| trimmed.strip_prefix("W "))
    {
        Some(rest.trim())
    } else if let Some(rest) = trimmed
        .strip_prefix("win:")
        .or_else(|| trimmed.strip_prefix("WIN:"))
    {
        Some(rest.trim())
    } else if let Some(rest) = trimmed
        .strip_prefix("win ")
        .or_else(|| trimmed.strip_prefix("WIN "))
    {
        Some(rest.trim())
    } else {
        None
    };

    if explicit_filter.is_none() && trimmed.chars().count() < 2 {
        return Vec::new();
    }

    let Ok(windows) = crate::desktop::workspace::list_open_windows() else {
        return Vec::new();
    };

    let mut out = Vec::new();
    for (idx, w) in windows.into_iter().enumerate() {
        let base_score = if let Some(filter) = explicit_filter {
            if filter.is_empty() {
                Some(5200 - (idx as i32))
            } else {
                let s_title = score_text(&w.title, filter);
                let s_class = score_text(&w.class, filter);
                let s_ws = score_text(&w.workspace_label, filter);
                s_title
                    .into_iter()
                    .chain(s_class)
                    .chain(s_ws)
                    .max()
                    .map(|s| s + 4000)
            }
        } else {
            let s_title = score_text(&w.title, trimmed);
            let s_class = score_text(&w.class, trimmed);
            let best = s_title.into_iter().chain(s_class).max();
            best.filter(|&s| s >= 840).map(|s| s + 240)
        };

        if let Some(score) = base_score {
            let icon = resolve_window_icon(&w.class, entries);
            let display_name = if w.title.len() > 68 {
                let mut cut = 68;
                while !w.title.is_char_boundary(cut) && cut > 0 {
                    cut -= 1;
                }
                format!("{}…", &w.title[..cut])
            } else {
                w.title.clone()
            };
            out.push(SearchResult {
                id: 950_000 + idx,
                kind: "window".to_string(),
                name: display_name,
                path: format!("window:{}", w.address),
                location: w.workspace_label.clone(),
                exec: w.address,
                icon,
                score,
                terminal: false,
                description: format!("{}  •  {}  •  Switch to window", w.class, w.workspace_label),
            });
        }
    }

    out.sort_by(|a, b| b.score.cmp(&a.score));
    if explicit_filter.is_none() {
        out.truncate(4);
    } else {
        out.truncate(20);
    }
    out
}

fn copy_text_to_wayland_clipboard(text: &str) -> Result<(), String> {
    let mut child = Command::new("wl-copy")
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("failed to spawn wl-copy: {e}"))?;
    if let Some(mut stdin) = child.stdin.take() {
        stdin
            .write_all(text.as_bytes())
            .map_err(|e| format!("failed writing to wl-copy: {e}"))?;
    }
    let status = child
        .wait()
        .map_err(|e| format!("failed waiting on wl-copy: {e}"))?;
    if status.success() {
        Ok(())
    } else {
        Err("wl-copy exited with non-zero status".to_string())
    }
}

pub fn format_location(path: &Path) -> String {
    let home = home_dir();
    let parent = if path.is_dir() {
        path.parent().unwrap_or(path)
    } else {
        path.parent().unwrap_or(path)
    };
    let s = parent.to_string_lossy();
    let home_s = home.to_string_lossy();
    if s == home_s.as_ref() {
        "~".to_string()
    } else if s.starts_with(home_s.as_ref()) {
        format!("~{}", &s[home_s.len()..])
    } else {
        s.to_string()
    }
}

/// Discovers all Freedesktop application directories including
/// standard XDG paths, Flatpak (system + user), and Snap.
fn application_dirs() -> Vec<PathBuf> {
    let mut dirs = Vec::new();
    let mut seen = HashSet::new();

    let mut add_dir = |p: PathBuf| {
        if p.is_dir() {
            if let Ok(canonical) = p.canonicalize() {
                if seen.insert(canonical.clone()) {
                    dirs.push(canonical);
                }
            } else if seen.insert(p.clone()) {
                dirs.push(p);
            }
        }
    };

    let home = home_dir();

    // 1. User local applications
    add_dir(home.join(".local/share/applications"));

    // 2. User Flatpak exports
    add_dir(home.join(".local/share/flatpak/exports/share/applications"));

    // 3. System Flatpak exports
    add_dir(PathBuf::from("/var/lib/flatpak/exports/share/applications"));

    // 4. XDG_DATA_HOME
    if let Ok(xdg_home) = env::var("XDG_DATA_HOME") {
        add_dir(PathBuf::from(xdg_home).join("applications"));
    }

    // 5. XDG_DATA_DIRS
    if let Ok(xdg_dirs) = env::var("XDG_DATA_DIRS") {
        for d in xdg_dirs.split(':').filter(|s| !s.is_empty()) {
            add_dir(PathBuf::from(d).join("applications"));
        }
    } else {
        add_dir(PathBuf::from("/usr/local/share/applications"));
        add_dir(PathBuf::from("/usr/share/applications"));
    }

    // 6. Snap applications
    add_dir(PathBuf::from("/var/lib/snapd/desktop/applications"));

    dirs
}

/// Discovers directories where portable or folder-based applications (macOS-style app bundles) are placed.
fn folder_app_dirs() -> Vec<PathBuf> {
    let home = home_dir();
    let candidates = [
        home.join("Applications"),
        home.join("Application"),
        home.join("Apps"),
        home.join(".local/share/applications"),
        PathBuf::from("/Applications"),
        PathBuf::from("/opt"),
    ];

    let mut dirs = Vec::new();
    let mut seen = HashSet::new();

    for p in candidates {
        if p.is_dir() {
            if let Ok(can) = p.canonicalize() {
                if seen.insert(can.clone()) {
                    dirs.push(can);
                }
            } else if seen.insert(p.clone()) {
                dirs.push(p);
            }
        }
    }

    dirs
}

/// Discovers directories where AppImages are typically placed.
fn appimage_dirs() -> Vec<PathBuf> {
    let home = home_dir();
    let candidates = [
        home.join("Applications"),
        home.join("Apps"),
        home.join("Apps_img"),
        home.join("Downloads"),
        home.join(".local/bin"),
        home.join("Desktop"),
    ];

    candidates.into_iter().filter(|p| p.is_dir()).collect()
}

/// Discovers user document and media directories.
fn file_dirs() -> Vec<PathBuf> {
    let home = home_dir();
    let mut dirs = Vec::new();

    if let Ok(entries) = fs::read_dir(&home) {
        for entry in entries.flatten() {
            let path = entry.path();
            if path.is_dir() {
                let name = entry.file_name().to_string_lossy().to_string();
                if !name.starts_with('.')
                    && name != "Applications"
                    && name != "Apps"
                    && name != "Apps_img"
                    && name != "target"
                    && name != "node_modules"
                    && name != "venv"
                    && name != "dist"
                    && name != "build"
                {
                    dirs.push(path);
                }
            }
        }
    }

    // Ensure common XDG user directories are covered
    for fallback in &[
        home.join("Desktop"),
        home.join("Documents"),
        home.join("Downloads"),
        home.join("Music"),
        home.join("Pictures"),
        home.join("Videos"),
        home.join("Projects"),
    ] {
        if fallback.is_dir() && !dirs.contains(fallback) {
            dirs.push(fallback.clone());
        }
    }

    dirs
}

// ============================================================
// STRICT DOTFILE & NOISE SHIELD
// ============================================================

/// Strictly filters out any path that contains hidden folders (starting with '.')
/// or development cache/build noise directories.
fn should_skip_entry(entry: &DirEntry) -> bool {
    let file_name = entry.file_name().to_string_lossy();

    if file_name.starts_with('.') {
        return true;
    }

    if entry.file_type().is_dir() {
        matches!(
            file_name.as_ref(),
            "node_modules"
                | "target"
                | "dist"
                | "build"
                | "venv"
                | ".venv"
                | "__pycache__"
                | "Trash"
                | ".Trash"
                | ".git"
                | ".config"
                | ".cache"
                | ".local"
        )
    } else {
        false
    }
}

/// Validates whether a file path is clean of any hidden ancestor directory.
fn is_clean_user_path(path: &Path) -> bool {
    for comp in path.components() {
        let s = comp.as_os_str().to_string_lossy();
        if s.starts_with('.') {
            return false;
        }
        if matches!(
            s.as_ref(),
            "node_modules" | "target" | "dist" | "build" | "venv" | "__pycache__" | "Trash"
        ) {
            return false;
        }
    }
    true
}

// ============================================================
// DESKTOP FILE PARSING
// ============================================================

fn resolve_desktop_icon(raw_icon: &str) -> String {
    let trimmed = raw_icon.trim();
    if trimmed.is_empty() {
        return "application-x-executable".to_string();
    }

    if trimmed.starts_with('/') {
        return trimmed.to_string();
    }

    // Check /usr/share/pixmaps/ for direct image matches
    for ext in &["", ".png", ".svg", ".xpm"] {
        let candidate = PathBuf::from(format!("/usr/share/pixmaps/{trimmed}{ext}"));
        if candidate.is_file() {
            return candidate.to_string_lossy().to_string();
        }
        let lower = trimmed.to_lowercase();
        let candidate_lower = PathBuf::from(format!("/usr/share/pixmaps/{lower}{ext}"));
        if candidate_lower.is_file() {
            return candidate_lower.to_string_lossy().to_string();
        }
    }

    // Return the icon name for Quickshell's icon theme engine
    trimmed.to_string()
}

fn parse_desktop_file(path: &Path) -> Option<SearchEntry> {
    let content = fs::read_to_string(path).ok()?;

    let mut name = String::new();
    let mut generic_name = String::new();
    let mut keywords = String::new();
    let mut exec = String::new();
    let mut icon = String::new();
    let mut terminal = false;
    let mut hidden = false;
    let mut no_display = false;
    let mut in_desktop_entry = false;

    for raw_line in content.lines() {
        let line = raw_line.trim();

        if line.starts_with('[') {
            in_desktop_entry = line == "[Desktop Entry]";
            continue;
        }

        if !in_desktop_entry {
            continue;
        }

        if let Some(val) = line.strip_prefix("Name=") {
            if name.is_empty() {
                name = val.trim().to_string();
            }
            continue;
        }

        if let Some(val) = line.strip_prefix("GenericName=") {
            if generic_name.is_empty() {
                generic_name = val.trim().to_string();
            }
            continue;
        }

        if let Some(val) = line.strip_prefix("Keywords=") {
            if keywords.is_empty() {
                keywords = val.trim().to_string();
            }
            continue;
        }

        if let Some(val) = line.strip_prefix("TryExec=") {
            let try_bin = val.trim();
            if !try_bin.is_empty() {
                if try_bin.starts_with('/') {
                    if !Path::new(try_bin).exists() {
                        return None;
                    }
                } else if !command_exists(try_bin) {
                    return None;
                }
            }
            continue;
        }

        if let Some(val) = line.strip_prefix("Exec=") {
            if exec.is_empty() {
                exec = val.trim().to_string();
            }
            continue;
        }

        if let Some(val) = line.strip_prefix("Terminal=") {
            terminal = val.trim().eq_ignore_ascii_case("true");
            continue;
        }

        if let Some(val) = line.strip_prefix("Icon=") {
            if icon.is_empty() {
                icon = resolve_desktop_icon(val);
            }
            continue;
        }

        if let Some(val) = line.strip_prefix("Hidden=") {
            hidden = val.trim().eq_ignore_ascii_case("true");
            continue;
        }

        if let Some(val) = line.strip_prefix("NoDisplay=") {
            no_display = val.trim().eq_ignore_ascii_case("true");
            continue;
        }
    }

    if hidden || no_display || name.is_empty() {
        return None;
    }

    if let Some(first_word) = exec.split_whitespace().next() {
        let bin_clean = first_word.trim_matches('"').trim_matches('\'');
        if bin_clean.starts_with('/') {
            if !Path::new(bin_clean).exists() {
                return None;
            }
        } else if !command_exists(bin_clean) {
            return None;
        }
    }

    let description = if !generic_name.is_empty() {
        generic_name.clone()
    } else {
        "Application".to_string()
    };

    let location = format_location(path);

    Some(SearchEntry {
        id: 0,
        kind: "app".to_string(),
        name,
        path: path.to_string_lossy().to_string(),
        location,
        exec,
        icon,
        terminal,
        generic_name,
        keywords,
        description,
    })
}

fn is_executable_file(path: &Path) -> bool {
    if !path.is_file() {
        return false;
    }
    if let Ok(metadata) = fs::metadata(path) {
        if metadata.permissions().mode() & 0o111 != 0 {
            return true;
        }
    }
    if let Ok(mut f) = fs::File::open(path) {
        use std::io::Read;
        let mut magic = [0u8; 4];
        if f.read_exact(&mut magic).is_ok() {
            if magic == [0x7f, b'E', b'L', b'F'] {
                return true;
            }
            if &magic[0..2] == b"#!" {
                return true;
            }
        }
    }
    false
}

fn is_helper_binary(name: &str) -> bool {
    let lower = name.to_lowercase();
    lower.contains("sandbox")
        || lower.contains("crashpad")
        || lower.contains("reporter")
        || lower.contains("updater")
        || lower.ends_with(".so")
        || lower.contains(".so.")
        || lower.ends_with(".dll")
        || lower.ends_with(".dylib")
        || lower.starts_with("lib")
        || lower == "ld-linux"
        || lower.starts_with("ld-linux")
}

fn clean_folder_app_name(raw_name: &str) -> String {
    let mut name = raw_name.trim();
    if let Some(stripped) = name.strip_suffix(".app") {
        name = stripped;
    }
    if let Some(stripped) = name.strip_suffix(".App") {
        name = stripped;
    }
    name.replace(['-', '_'], " ").trim().to_string()
}

fn find_folder_app_executable(app_dir: &Path) -> Option<(PathBuf, PathBuf)> {
    let dir_name = app_dir.file_name()?.to_str()?;
    let raw_name = dir_name.strip_suffix(".app").unwrap_or(dir_name);
    let name_lower = raw_name.to_lowercase();

    let subdirs = [
        app_dir.to_path_buf(),
        app_dir.join("app"),
        app_dir.join("bin"),
        app_dir.join("Contents").join("MacOS"),
    ];

    // Priority 1: Exact directory name match
    for sdir in &subdirs {
        if !sdir.is_dir() {
            continue;
        }
        for candidate_name in &[raw_name, &name_lower] {
            let cand_path = sdir.join(candidate_name);
            if cand_path.exists() && is_executable_file(&cand_path) {
                return Some((cand_path, app_dir.to_path_buf()));
            }
        }
        for ext in &[".sh", ".bin"] {
            let cand_path = sdir.join(format!("{raw_name}{ext}"));
            if cand_path.exists() && is_executable_file(&cand_path) {
                return Some((cand_path, app_dir.to_path_buf()));
            }
        }
    }

    // Priority 2: Standard launcher scripts
    for sdir in &subdirs {
        if !sdir.is_dir() {
            continue;
        }
        for script in &[
            "run.sh",
            "start.sh",
            "launch.sh",
            "main.sh",
            "app.sh",
            "main",
        ] {
            let cand_path = sdir.join(script);
            if cand_path.exists() && is_executable_file(&cand_path) {
                return Some((cand_path, app_dir.to_path_buf()));
            }
        }
    }

    // Priority 3: First valid executable in directory or bin
    for sdir in &subdirs {
        if let Ok(entries) = fs::read_dir(sdir) {
            for entry in entries.flatten() {
                let p = entry.path();
                if let Some(fname) = p.file_name().and_then(|f| f.to_str()) {
                    if !is_helper_binary(fname) && is_executable_file(&p) {
                        return Some((p, app_dir.to_path_buf()));
                    }
                }
            }
        }
    }

    None
}

fn find_folder_app_icon(app_dir: &Path) -> String {
    let dir_name = app_dir.file_name().and_then(|f| f.to_str()).unwrap_or("");
    let raw_name = dir_name.strip_suffix(".app").unwrap_or(dir_name);
    let name_lower = raw_name.to_lowercase();

    // 1. Direct files in app_dir
    for base in &[raw_name, &name_lower, "icon", "logo", "app"] {
        for ext in &[".png", ".svg", ".xpm"] {
            let cand = app_dir.join(format!("{base}{ext}"));
            if cand.is_file() {
                return cand.to_string_lossy().to_string();
            }
        }
    }

    // 2. Common Electron / standard asset paths
    let asset_subpaths = [
        "app/resources/app/assets/icon.png",
        "app/resources/app/assets/icon.svg",
        "resources/app/assets/icon.png",
        "resources/app/assets/icon.svg",
        "app/resources/app/icon.png",
        "resources/app/icon.png",
        "assets/icon.png",
        "assets/icon.svg",
        "assets/logo.png",
        "assets/logo.svg",
        "resources/icon.png",
        "resources/icon.svg",
        "res/icon.png",
    ];

    for rel in &asset_subpaths {
        let cand = app_dir.join(rel);
        if cand.is_file() {
            return cand.to_string_lossy().to_string();
        }
    }

    // 3. Deep search for icon/logo up to depth 4
    let walker = WalkDir::new(app_dir)
        .max_depth(4)
        .follow_links(true)
        .into_iter()
        .filter_entry(|e| {
            let n = e.file_name().to_string_lossy();
            !n.starts_with('.') && n != "node_modules" && n != ".git"
        });

    for item in walker.flatten() {
        let p = item.path();
        if !p.is_file() {
            continue;
        }
        let ext = p
            .extension()
            .and_then(|e| e.to_str())
            .unwrap_or("")
            .to_lowercase();
        if ext == "png" || ext == "svg" {
            let fname = p
                .file_stem()
                .and_then(|f| f.to_str())
                .unwrap_or("")
                .to_lowercase();
            if fname.contains("icon") || fname.contains("logo") || fname == name_lower {
                return p.to_string_lossy().to_string();
            }
        }
    }

    // 4. Try system pixmaps
    for ext in &[".png", ".svg"] {
        let cand = PathBuf::from(format!("/usr/share/pixmaps/{name_lower}{ext}"));
        if cand.is_file() {
            return cand.to_string_lossy().to_string();
        }
    }

    "application-x-executable".to_string()
}

fn index_folder_apps(
    entries: &mut Vec<SearchEntry>,
    seen_paths: &mut HashSet<String>,
    seen_desktop_ids: &mut HashSet<String>,
    seen_app_names: &mut HashSet<String>,
) {
    for directory in folder_app_dirs() {
        let read_entries = match fs::read_dir(&directory) {
            Ok(iter) => iter,
            Err(_) => continue,
        };

        for item in read_entries.flatten() {
            let path = item.path();

            let Some(file_name) = path.file_name().and_then(|f| f.to_str()) else {
                continue;
            };

            if file_name.starts_with('.') {
                continue;
            }

            // A. Directory: e.g. ~/Applications/Postman or ~/Applications/Postman.app
            if path.is_dir() {
                // Check if there is an embedded .desktop file
                let mut found_desktop = false;
                let desktop_walker = WalkDir::new(&path)
                    .max_depth(3)
                    .follow_links(true)
                    .into_iter()
                    .filter_entry(|e| !should_skip_entry(e));

                for d_item in desktop_walker.flatten() {
                    let d_path = d_item.path();
                    if d_path.extension().and_then(|ext| ext.to_str()) == Some("desktop") {
                        if let Some(mut d_entry) = parse_desktop_file(d_path) {
                            let p_str = d_path.to_string_lossy().to_string();
                            let d_id = d_path
                                .file_name()
                                .and_then(|f| f.to_str())
                                .unwrap_or("")
                                .to_lowercase();
                            let name_key = d_entry.name.trim().to_lowercase();

                            if seen_desktop_ids.contains(&d_id)
                                || seen_app_names.contains(&name_key)
                                || !seen_paths.insert(p_str)
                            {
                                found_desktop = true;
                                break;
                            }

                            seen_desktop_ids.insert(d_id);
                            seen_app_names.insert(name_key);

                            if !d_entry.exec.starts_with('/') {
                                if let Some((bin_path, _)) = find_folder_app_executable(&path) {
                                    d_entry.exec = bin_path.to_string_lossy().to_string();
                                }
                            }
                            entries.push(d_entry);
                            found_desktop = true;
                            break;
                        }
                    }
                }

                if found_desktop {
                    continue;
                }

                // If no desktop file found, treat as folder application bundle
                if let Some((exec_path, _workdir)) = find_folder_app_executable(&path) {
                    let app_name = clean_folder_app_name(file_name);
                    let name_key = app_name.to_lowercase();

                    if seen_app_names.contains(&name_key) {
                        continue;
                    }
                    seen_app_names.insert(name_key.clone());

                    let path_str = path.to_string_lossy().to_string();
                    seen_paths.insert(path_str.clone());

                    let icon = find_folder_app_icon(&path);
                    let exec_str = exec_path.to_string_lossy().to_string();
                    let location = format_location(&path);

                    entries.push(SearchEntry {
                        id: 0,
                        kind: "app".to_string(),
                        name: app_name,
                        path: path_str,
                        location,
                        exec: exec_str,
                        icon,
                        terminal: false,
                        generic_name: "Application".to_string(),
                        keywords: format!("application;portable;folder;{name_key};"),
                        description: "Application".to_string(),
                    });
                }
            } else if path.is_file() || path.is_symlink() {
                // B. Standalone binary or link directly in Applications
                let lower = file_name.to_lowercase();
                if lower.ends_with(".appimage") || lower.ends_with(".desktop") {
                    continue;
                }

                if is_helper_binary(file_name) || !is_executable_file(&path) {
                    continue;
                }

                let app_name = clean_folder_app_name(file_name);
                let name_key = app_name.to_lowercase();

                if seen_app_names.contains(&name_key) {
                    continue;
                }
                seen_app_names.insert(name_key.clone());

                let path_str = path.to_string_lossy().to_string();
                if !seen_paths.insert(path_str.clone()) {
                    continue;
                }

                let icon = find_folder_app_icon(path.parent().unwrap_or(&path));
                let location = format_location(&path);

                entries.push(SearchEntry {
                    id: 0,
                    kind: "app".to_string(),
                    name: app_name,
                    path: path_str.clone(),
                    location,
                    exec: path_str,
                    icon,
                    terminal: false,
                    generic_name: "Application".to_string(),
                    keywords: format!("application;portable;{name_key};"),
                    description: "Application".to_string(),
                });
            }
        }
    }
}

// ============================================================
// APPIMAGE DISCOVERY
// ============================================================

fn clean_appimage_name(file_name: &str) -> String {
    let mut base = file_name;
    for ext in &[".AppImage", ".appimage"] {
        if let Some(s) = base.strip_suffix(ext) {
            base = s;
            break;
        }
    }

    let cleaned = base.replace(['-', '_'], " ");
    cleaned.trim().to_string()
}

fn index_appimages(
    entries: &mut Vec<SearchEntry>,
    seen_paths: &mut HashSet<String>,
    seen_app_names: &mut HashSet<String>,
) {
    for directory in appimage_dirs() {
        let walker = WalkDir::new(&directory)
            .max_depth(3)
            .follow_links(true)
            .into_iter()
            .filter_entry(|e| !should_skip_entry(e));

        for item in walker.flatten() {
            let path = item.path();
            if !path.is_file() {
                continue;
            }

            let Some(file_name) = path.file_name().and_then(|f| f.to_str()) else {
                continue;
            };

            let lower = file_name.to_lowercase();
            if !lower.ends_with(".appimage") {
                continue;
            }

            // Ensure executable permissions
            if let Ok(metadata) = fs::metadata(path) {
                let mut perms = metadata.permissions();
                let mode = perms.mode();
                if mode & 0o111 == 0 {
                    perms.set_mode(mode | 0o755);
                    let _ = fs::set_permissions(path, perms);
                }
            }

            let path_string = path.to_string_lossy().to_string();
            if !seen_paths.insert(path_string.clone()) {
                continue;
            }

            let name = clean_appimage_name(file_name);
            let name_key = name.trim().to_lowercase();
            if seen_app_names.contains(&name_key) {
                continue;
            }
            seen_app_names.insert(name_key);

            // Look for adjacent icon if present
            let parent = path.parent();
            let mut icon = "application-x-executable".to_string();
            if let Some(p) = parent {
                let stem = path.file_stem().and_then(|s| s.to_str()).unwrap_or("");
                for ext in &[".png", ".svg"] {
                    let img_cand = p.join(format!("{stem}{ext}"));
                    if img_cand.is_file() {
                        icon = img_cand.to_string_lossy().to_string();
                        break;
                    }
                }
            }

            let location = format_location(path);

            entries.push(SearchEntry {
                id: 0,
                kind: "appimage".to_string(),
                name,
                path: path_string,
                location,
                exec: path.to_string_lossy().to_string(),
                icon,
                terminal: false,
                generic_name: "AppImage Executable".to_string(),
                keywords: "appimage;portable;application;".to_string(),
                description: "AppImage".to_string(),
            });
        }
    }
}

// ============================================================
// APPLICATION INDEXING
// ============================================================

fn index_applications(
    entries: &mut Vec<SearchEntry>,
    seen_paths: &mut HashSet<String>,
    seen_desktop_ids: &mut HashSet<String>,
    seen_app_names: &mut HashSet<String>,
) {
    for directory in application_dirs() {
        let walker = WalkDir::new(&directory)
            .max_depth(4)
            .follow_links(true)
            .into_iter()
            .filter_entry(|e| !should_skip_entry(e));

        for item in walker.flatten() {
            let path = item.path();
            if !path.is_file() {
                continue;
            }

            if path.extension().and_then(|ext| ext.to_str()) != Some("desktop") {
                continue;
            }

            let Some(entry) = parse_desktop_file(path) else {
                continue;
            };

            let d_id = path
                .file_name()
                .and_then(|v| v.to_str())
                .unwrap_or("")
                .to_lowercase();

            let name_key = entry.name.trim().to_lowercase();

            if d_id.is_empty()
                || seen_desktop_ids.contains(&d_id)
                || seen_app_names.contains(&name_key)
            {
                continue;
            }

            seen_desktop_ids.insert(d_id);
            seen_app_names.insert(name_key);

            let path_str = path.to_string_lossy().to_string();
            seen_paths.insert(path_str);
            entries.push(entry);
        }
    }
}

// ============================================================
// FILE INDEXING
// ============================================================

fn index_files(entries: &mut Vec<SearchEntry>, seen_paths: &mut HashSet<String>) {
    let home = home_dir();

    // Index non-hidden files directly in user home directory
    if let Ok(read_home) = fs::read_dir(&home) {
        for entry in read_home.flatten() {
            let path = entry.path();
            if path.is_file() {
                let name = entry.file_name().to_string_lossy().to_string();
                if !name.starts_with('.') {
                    let path_string = path.to_string_lossy().to_string();
                    if seen_paths.insert(path_string.clone()) {
                        let ext = path
                            .extension()
                            .and_then(|e| e.to_str())
                            .unwrap_or("")
                            .to_uppercase();
                        let description = if !ext.is_empty() {
                            format!("{ext} Document")
                        } else {
                            "File".to_string()
                        };
                        let location = format_location(&path);
                        entries.push(SearchEntry {
                            id: 0,
                            kind: "file".to_string(),
                            name,
                            path: path_string,
                            location,
                            exec: String::new(),
                            icon: String::new(),
                            terminal: false,
                            generic_name: String::new(),
                            keywords: String::new(),
                            description,
                        });
                    }
                }
            }
        }
    }

    for directory in file_dirs() {
        let walker = WalkDir::new(&directory)
            .follow_links(false)
            .max_depth(5)
            .into_iter()
            .filter_entry(|e| !should_skip_entry(e));

        for item in walker.flatten() {
            let path = item.path();
            if path == directory {
                continue;
            }

            if !path.is_file() && !path.is_dir() {
                continue;
            }

            let Some(name) = path.file_name().and_then(|v| v.to_str()) else {
                continue;
            };

            if name.starts_with('.') {
                continue;
            }

            // Verify the path has no hidden components
            if !is_clean_user_path(path) {
                continue;
            }

            let path_string = path.to_string_lossy().to_string();
            if !seen_paths.insert(path_string.clone()) {
                continue;
            }

            let ext = path
                .extension()
                .and_then(|e| e.to_str())
                .unwrap_or("")
                .to_uppercase();

            let is_dir = path.is_dir();
            let description = if is_dir {
                "Folder".to_string()
            } else if !ext.is_empty() {
                format!("{ext} Document")
            } else {
                "File".to_string()
            };

            let location = format_location(path);
            let kind = if is_dir {
                "folder".to_string()
            } else {
                "file".to_string()
            };

            entries.push(SearchEntry {
                id: 0,
                kind,
                name: name.to_string(),
                path: path_string,
                location,
                exec: String::new(),
                icon: String::new(),
                terminal: false,
                generic_name: String::new(),
                keywords: String::new(),
                description,
            });
        }
    }
}

// ============================================================
// BUILD & CACHE ENGINE (Dual Tier: Microsecond Mtime Invalidation)
// ============================================================

fn get_app_dirs_max_mtime() -> std::time::SystemTime {
    let mut max_time = std::time::SystemTime::UNIX_EPOCH;
    for dir in application_dirs() {
        if let Ok(meta) = fs::metadata(&dir) {
            if let Ok(m) = meta.modified() {
                if m > max_time {
                    max_time = m;
                }
            }
        }
    }
    for dir in folder_app_dirs() {
        if let Ok(meta) = fs::metadata(&dir) {
            if let Ok(m) = meta.modified() {
                if m > max_time {
                    max_time = m;
                }
            }
        }
    }
    for dir in appimage_dirs() {
        if let Ok(meta) = fs::metadata(&dir) {
            if let Ok(m) = meta.modified() {
                if m > max_time {
                    max_time = m;
                }
            }
        }
    }
    max_time
}

fn build_app_index() -> Vec<SearchEntry> {
    let mut entries = Vec::new();
    let mut seen_paths = HashSet::new();
    let mut seen_desktop_ids = HashSet::new();
    let mut seen_app_names = HashSet::new();

    index_applications(
        &mut entries,
        &mut seen_paths,
        &mut seen_desktop_ids,
        &mut seen_app_names,
    );
    index_folder_apps(
        &mut entries,
        &mut seen_paths,
        &mut seen_desktop_ids,
        &mut seen_app_names,
    );
    index_appimages(&mut entries, &mut seen_paths, &mut seen_app_names);

    // Final safety deduplication pass
    let mut deduped = Vec::with_capacity(entries.len());
    let mut final_seen = HashSet::new();
    for entry in entries {
        let key = entry.name.trim().to_lowercase();
        if final_seen.insert(key) {
            deduped.push(entry);
        }
    }

    deduped.sort_by(|a, b| {
        let rank_a = match a.kind.as_str() {
            "app" => 0,
            "appimage" => 1,
            _ => 2,
        };
        let rank_b = match b.kind.as_str() {
            "app" => 0,
            "appimage" => 1,
            _ => 2,
        };

        rank_a
            .cmp(&rank_b)
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });

    deduped
}

fn load_app_index() -> Vec<SearchEntry> {
    let path = apps_cache_path();
    let max_mtime = get_app_dirs_max_mtime();

    if path.is_file() {
        if let Ok(meta) = fs::metadata(&path) {
            if let Ok(cache_mtime) = meta.modified() {
                // If cache is at least as new as all app directories, it's valid
                if cache_mtime >= max_mtime {
                    if let Ok(content) = fs::read_to_string(&path) {
                        if let Ok(entries) = serde_json::from_str::<Vec<SearchEntry>>(&content) {
                            if !entries.is_empty() {
                                return entries;
                            }
                        }
                    }
                }
            }
        }
    }

    // Cache missing or an app directory was modified (new app installed / removed)
    let entries = build_app_index();
    let _ = fs::create_dir_all(cache_dir());
    if let Ok(json) = serde_json::to_string(&entries) {
        let _ = fs::write(&path, json);
    }
    entries
}

fn build_file_index() -> Vec<SearchEntry> {
    let mut entries = Vec::new();
    let mut seen_paths = HashSet::new();
    index_files(&mut entries, &mut seen_paths);
    entries.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
    entries
}

fn load_file_index() -> Vec<SearchEntry> {
    let path = files_cache_path();
    if path.is_file() {
        if let Ok(content) = fs::read_to_string(&path) {
            if let Ok(entries) = serde_json::from_str::<Vec<SearchEntry>>(&content) {
                if !entries.is_empty() {
                    return entries;
                }
            }
        }
    }

    let entries = build_file_index();
    let _ = fs::create_dir_all(cache_dir());
    if let Ok(json) = serde_json::to_string(&entries) {
        let _ = fs::write(&path, json);
    }
    entries
}

fn save_index(entries: &[SearchEntry]) -> Result<(), String> {
    fs::create_dir_all(cache_dir()).map_err(|e| format!("failed to create cache dir: {e}"))?;

    let json = serde_json::to_string(entries)
        .map_err(|e| format!("failed to serialize search index: {e}"))?;

    fs::write(cache_path(), json).map_err(|e| format!("failed to write search index: {e}"))?;

    Ok(())
}

fn load_index() -> Result<Vec<SearchEntry>, String> {
    let mut apps = load_app_index();
    let mut files = load_file_index();
    let mut all = Vec::with_capacity(apps.len() + files.len());
    all.append(&mut apps);
    all.append(&mut files);

    for (idx, entry) in all.iter_mut().enumerate() {
        entry.id = idx;
    }

    Ok(all)
}

/// On-demand deep search for exact files and folders using ultra-fast fd
/// Strictly ignores hidden files and dot-folders by default
fn find_exact_files_fd(query: &str) -> Vec<SearchEntry> {
    let clean_query = query.trim();
    if clean_query.len() < 3 || clean_query.starts_with('/') {
        return Vec::new();
    }

    let home = home_dir();
    let output = Command::new("fd")
        .arg("-i")
        .arg("--exclude")
        .arg("node_modules")
        .arg("--exclude")
        .arg("target")
        .arg("--exclude")
        .arg(".git")
        .arg("--exclude")
        .arg(".cache")
        .arg("--max-results")
        .arg("15")
        .arg("-g")
        .arg(format!("*{clean_query}*"))
        .arg(&home)
        .output();

    let mut entries = Vec::new();
    if let Ok(out) = output {
        if out.status.success() {
            let stdout = String::from_utf8_lossy(&out.stdout);
            for line in stdout.lines() {
                let path_str = line.trim();
                if path_str.is_empty() {
                    continue;
                }
                let path = PathBuf::from(path_str);
                if !is_clean_user_path(&path) {
                    continue;
                }
                let is_dir = path.is_dir();
                let name = path
                    .file_name()
                    .and_then(|f| f.to_str())
                    .unwrap_or(path_str)
                    .to_string();

                let location = format_location(&path);
                let ext = path
                    .extension()
                    .and_then(|e| e.to_str())
                    .unwrap_or("")
                    .to_uppercase();

                let description = if is_dir {
                    "Folder".to_string()
                } else if !ext.is_empty() {
                    format!("{ext} Document")
                } else {
                    "File".to_string()
                };

                let kind = if is_dir {
                    "folder".to_string()
                } else {
                    "file".to_string()
                };

                entries.push(SearchEntry {
                    id: 0,
                    kind,
                    name,
                    path: path_str.to_string(),
                    location,
                    exec: String::new(),
                    icon: String::new(),
                    terminal: false,
                    generic_name: String::new(),
                    keywords: String::new(),
                    description,
                });
            }
        }
    }

    entries
}

// ============================================================
// FUZZY SCORING ENGINE
// ============================================================

fn extract_words(text: &str) -> Vec<String> {
    let mut words = Vec::new();
    let mut current = String::new();
    let mut prev_char: Option<char> = None;

    for ch in text.chars() {
        if ch.is_alphanumeric() {
            if let Some(prev) = prev_char {
                if prev.is_lowercase() && ch.is_uppercase() && !current.is_empty() {
                    words.push(current.to_lowercase());
                    current = String::new();
                }
            }
            current.push(ch);
            prev_char = Some(ch);
        } else {
            if !current.is_empty() {
                words.push(current.to_lowercase());
                current = String::new();
            }
            prev_char = None;
        }
    }

    if !current.is_empty() {
        words.push(current.to_lowercase());
    }

    words
}

fn compute_acronym(words: &[String]) -> String {
    words.iter().filter_map(|w| w.chars().next()).collect()
}

fn score_text(target: &str, query: &str) -> Option<i32> {
    let norm_target = target.trim().to_lowercase();
    let norm_query = query.trim().to_lowercase();

    if norm_query.is_empty() || norm_target.is_empty() {
        return None;
    }

    // 1. Exact match
    if norm_target == norm_query {
        return Some(1200);
    }

    let target_words = extract_words(target);
    let query_words = extract_words(query);
    let acronym = compute_acronym(&target_words);

    // 2. Acronym match (e.g. "vsc" or "vs" -> "Visual Studio Code")
    if !acronym.is_empty() {
        if acronym == norm_query {
            return Some(1100);
        }
        if acronym.starts_with(&norm_query) && norm_query.len() >= 2 {
            return Some(1050);
        }
    }

    // Direct alias mappings (e.g. "vs" -> Visual Studio Code)
    if norm_query == "vs" && (norm_target.contains("visual studio") || norm_target.contains("vscode")) {
        return Some(1150);
    }

    // 3. Multi-word prefix match (e.g. "vs code" -> "Visual Studio Code")
    if query_words.len() > 1 && !target_words.is_empty() {
        let mut t_idx = 0;
        let mut all_matched = true;

        for qw in &query_words {
            let mut matched_word = false;
            while t_idx < target_words.len() {
                let tw = &target_words[t_idx];
                t_idx += 1;
                if tw.starts_with(qw) {
                    matched_word = true;
                    break;
                }
            }
            if !matched_word {
                all_matched = false;
                break;
            }
        }

        if all_matched {
            return Some(950);
        }
    }

    // 4. String prefix match (e.g. "fire" -> "Firefox")
    if norm_target.starts_with(&norm_query) {
        let penalty = (norm_target.len().saturating_sub(norm_query.len()) as i32).min(50);
        return Some(900 - penalty);
    }

    // 5. Word-boundary prefix match (e.g. "calc" -> "LibreOffice Calc")
    for tw in &target_words {
        if tw.starts_with(&norm_query) {
            let penalty = (tw.len().saturating_sub(norm_query.len()) as i32).min(40);
            return Some(850 - penalty);
        }
    }

    // 6. Substring match
    if norm_target.contains(&norm_query) {
        let penalty = (norm_target.len().saturating_sub(norm_query.len()) as i32).min(80);
        return Some(650 - penalty);
    }

    // 7. Compact Fuzzy Subsequence
    let target_chars: Vec<char> = norm_target.chars().collect();
    let query_chars: Vec<char> = norm_query.chars().collect();

    if query_chars.len() < 3 {
        return None;
    }

    let length_gap = target_chars.len().saturating_sub(query_chars.len());
    if length_gap > 12 {
        return None;
    }

    let mut q_idx = 0usize;
    let mut first_match = None;
    let mut last_match = None;
    let mut consecutive = 0i32;
    let mut best_consecutive = 0i32;

    for (idx, ch) in target_chars.iter().enumerate() {
        if q_idx >= query_chars.len() {
            break;
        }

        if *ch == query_chars[q_idx] {
            if first_match.is_none() {
                first_match = Some(idx);
            }
            if let Some(prev) = last_match {
                if idx == prev + 1 {
                    consecutive += 1;
                } else {
                    consecutive = 1;
                }
            } else {
                consecutive = 1;
            }
            best_consecutive = best_consecutive.max(consecutive);
            last_match = Some(idx);
            q_idx += 1;
        }
    }

    if q_idx != query_chars.len() {
        return None;
    }

    let first = first_match?;
    let last = last_match?;
    let span = last.saturating_sub(first) + 1;
    let max_span = query_chars.len() + 6;

    if span > max_span || best_consecutive < 2 {
        return None;
    }

    let mut score = 350;
    score += (max_span.saturating_sub(span) as i32) * 12;
    score += best_consecutive * 18;
    score -= (first as i32) * 5;
    score -= (length_gap as i32) * 3;

    if score < 300 {
        return None;
    }

    Some(score)
}

fn score_entry(entry: &SearchEntry, query: &str) -> Option<i32> {
    let mut best_score: Option<i32> = None;

    let mut update_best = |new_score: Option<i32>| {
        if let Some(ns) = new_score {
            best_score = Some(best_score.map_or(ns, |c| c.max(ns)));
        }
    };

    update_best(score_text(&entry.name, query));

    if entry.kind == "app" || entry.kind == "appimage" {
        if !entry.generic_name.is_empty() {
            update_best(score_text(&entry.generic_name, query).map(|s| s - 30));
        }
        if !entry.keywords.is_empty() {
            update_best(score_text(&entry.keywords, query).map(|s| s - 50));
        }

        let exec_bin = entry
            .exec
            .split_whitespace()
            .next()
            .and_then(|s| Path::new(s).file_name())
            .and_then(|s| s.to_str())
            .unwrap_or("");

        if !exec_bin.is_empty() {
            update_best(score_text(exec_bin, query).map(|s| s - 20));
        }

        let path_stem = Path::new(&entry.path)
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("");

        if !path_stem.is_empty() {
            update_best(score_text(path_stem, query).map(|s| s - 20));
        }
    } else if entry.kind == "file" || entry.kind == "folder" {
        let p = Path::new(&entry.path);
        let q_trimmed = query.trim();
        let fname = p.file_name().and_then(|s| s.to_str()).unwrap_or("");

        // 1. Exact full filename or folder name match
        if fname.eq_ignore_ascii_case(q_trimmed) {
            update_best(Some(2200));
        }

        if let Some(stem) = p.file_stem().and_then(|s| s.to_str()) {
            if stem.eq_ignore_ascii_case(q_trimmed) {
                update_best(Some(1800));
            } else if stem.to_lowercase().starts_with(&q_trimmed.to_lowercase()) {
                update_best(Some(980));
            }
        }

        if let Some(ext) = p.extension().and_then(|e| e.to_str()) {
            let clean_q = q_trimmed.trim_start_matches('.');
            if ext.eq_ignore_ascii_case(clean_q) {
                update_best(Some(850));
            }
        }
    }

    let score = best_score?;
    let bonus = match entry.kind.as_str() {
        "app" => 250,
        "appimage" => 220,
        _ => 0,
    };

    Some(score + bonus)
}

// ============================================================
// COMMAND / PATH BINARY RUNNER (Unified Command Mode)
// ============================================================



pub fn run_detached(command: &str) -> Result<(), String> {
    let home = home_dir();
    let shell = env::var("SHELL").unwrap_or_else(|_| "/bin/sh".to_string());

    Command::new(&shell)
        .arg("-c")
        .arg(command)
        .current_dir(&home)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .process_group(0)
        .spawn()
        .map(|_| ())
        .map_err(|e| format!("Failed to execute command '{command}': {e}"))
}

pub fn run(command: &str) {
    let home = home_dir();
    let shell = env::var("SHELL").unwrap_or_else(|_| "/bin/sh".to_string());

    let status = Command::new(&shell)
        .arg("-c")
        .arg(command)
        .current_dir(&home)
        .process_group(0)
        .status();

    match status {
        Ok(s) => {
            let code = s.code().unwrap_or(0);
            println!("{{\"exit_code\": {code}}}");
        }
        Err(err) => {
            eprintln!("Failed to execute command '{command}': {err}");
            std::process::exit(2);
        }
    }
}

// ============================================================
// PUBLIC COMMANDS: REFRESH, INITIAL & QUERY
// ============================================================

pub fn refresh_result() -> serde_json::Value {
    let apps = build_app_index();
    let files = build_file_index();
    let _ = fs::create_dir_all(cache_dir());

    if let Ok(json) = serde_json::to_string(&apps) {
        let _ = crate::core::fs_utils::atomic_write(apps_cache_path(), json);
    }
    if let Ok(json) = serde_json::to_string(&files) {
        let _ = crate::core::fs_utils::atomic_write(files_cache_path(), json);
    }

    let mut all = apps;
    all.extend(files);
    for (idx, entry) in all.iter_mut().enumerate() {
        entry.id = idx;
    }
    let count = all.len();
    let _ = save_index(&all);
    update_cached_index(all);

    serde_json::json!({
        "indexed": count,
        "cache": cache_path().to_string_lossy().to_string()
    })
}

pub fn refresh() {
    let output = refresh_result();
    println!("{output}");
}

pub fn initial_results(limit: usize) -> Result<Vec<SearchResult>, String> {
    let entries = get_cached_index()?;
    let frecency = load_frecency_map();
    let now = now_unix_secs();

    let mut results: Vec<(u64, SearchResult)> = entries
        .iter()
        .filter(|e| e.kind == "app" || e.kind == "appimage")
        .map(|entry| {
            let boost = frecency_score_for(&entry.path, now, &frecency);
            let last_used = frecency.get(&entry.path).map(|r| r.last_used).unwrap_or(0);
            (
                last_used,
                SearchResult {
                    id: entry.id,
                    kind: entry.kind.clone(),
                    name: entry.name.clone(),
                    path: entry.path.clone(),
                    location: entry.location.clone(),
                    exec: entry.exec.clone(),
                    icon: entry.icon.clone(),
                    score: boost,
                    terminal: entry.terminal,
                    description: entry.description.clone(),
                },
            )
        })
        .collect();

    results.sort_by(|(lu_a, a), (lu_b, b)| {
        b.score
            .cmp(&a.score)
            .then_with(|| lu_b.cmp(lu_a))
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });

    let cap = if limit == 0 { 30 } else { limit };
    Ok(results.into_iter().take(cap).map(|(_, r)| r).collect())
}

pub fn initial() {
    match initial_results(30) {
        Ok(results) => {
            if let Ok(json) = serde_json::to_string(&results) {
                println!("{json}");
            } else {
                println!("[]");
            }
        }
        Err(error) => {
            eprintln!("NEXA search initial error: {error}");
            println!("[]");
        }
    }
}

pub fn query_results(query_str: &str) -> Result<Vec<SearchResult>, String> {
    let query_str = query_str.trim();
    if query_str.is_empty() {
        return Ok(Vec::new());
    }

    let mut results: Vec<SearchResult> = Vec::new();
    let mut seen_paths: HashSet<String> = HashSet::new();

    // 1. Omnibar instant evaluators: Math / Unit conversion & Hex/RGB Color inspection
    if let Some(calc_item) = eval_omnibar_calc(query_str) {
        results.push(calc_item);
    }
    if let Some(color_item) = eval_omnibar_color(query_str) {
        results.push(color_item);
    }

    // 2. Direct path detection: typing /... or ~/... directly resolves existing files/folders
    if query_str.starts_with('/') || query_str.starts_with('~') || query_str.starts_with("./") {
        let expanded = if let Some(stripped) = query_str.strip_prefix('~') {
            home_dir().join(stripped.trim_start_matches('/'))
        } else {
            PathBuf::from(query_str)
        };

        if expanded.exists() {
            let name = expanded
                .file_name()
                .and_then(|f| f.to_str())
                .unwrap_or(query_str)
                .to_string();
            let is_dir = expanded.is_dir();
            let location = format_location(&expanded);
            let description = if is_dir {
                "Folder".to_string()
            } else {
                let ext = expanded
                    .extension()
                    .and_then(|e| e.to_str())
                    .unwrap_or("")
                    .to_uppercase();
                if !ext.is_empty() {
                    format!("{ext} Document")
                } else {
                    "File".to_string()
                }
            };
            let kind = if is_dir {
                "folder".to_string()
            } else {
                "file".to_string()
            };
            let path_str = expanded.to_string_lossy().to_string();
            seen_paths.insert(path_str.clone());

            results.push(SearchResult {
                id: 0,
                kind,
                name,
                path: path_str,
                location,
                exec: String::new(),
                icon: String::new(),
                score: 5000,
                terminal: false,
                description,
            });
        }
    }

    let entries = get_cached_index()?;

    // 3. Live open Hyprland window switcher ("w ...", "win:...", or high-confidence title/class match)
    let window_items = eval_omnibar_windows(query_str, &entries);
    let explicit_window_only = {
        let l = query_str.to_lowercase();
        l == "w"
            || l == "win"
            || l == "win:"
            || l.starts_with("w ")
            || l.starts_with("win:")
            || l.starts_with("win ")
    };
    results.extend(window_items);

    if !explicit_window_only {
        let frecency = load_frecency_map();
        let now = now_unix_secs();

        for entry in entries.iter() {
            if let Some(base_score) = score_entry(entry, query_str) {
                let boost = frecency_score_for(&entry.path, now, &frecency);
                let effective_boost = if base_score >= 600 { boost } else { boost / 2 };
                seen_paths.insert(entry.path.clone());
                results.push(SearchResult {
                    id: entry.id,
                    kind: entry.kind.clone(),
                    name: entry.name.clone(),
                    path: entry.path.clone(),
                    location: entry.location.clone(),
                    exec: entry.exec.clone(),
                    icon: entry.icon.clone(),
                    score: base_score + effective_boost,
                    terminal: entry.terminal,
                    description: entry.description.clone(),
                });
            }
        }

        // Deep on-demand exact file search via fd only when indexed matches are sparse
        let file_or_app_hits = results
            .iter()
            .filter(|r| matches!(r.kind.as_str(), "app" | "appimage" | "file" | "folder"))
            .count();
        if query_str.len() >= 3 && file_or_app_hits < 8 {
            let fd_entries = find_exact_files_fd(query_str);
            for entry in fd_entries {
                if seen_paths.insert(entry.path.clone()) {
                    if let Some(score) = score_entry(&entry, query_str) {
                        results.push(SearchResult {
                            id: 800000 + results.len(),
                            kind: entry.kind,
                            name: entry.name,
                            path: entry.path,
                            location: entry.location,
                            exec: entry.exec,
                            icon: entry.icon,
                            score,
                            terminal: entry.terminal,
                            description: entry.description,
                        });
                    }
                }
            }
        }
    }

    results.sort_by(|a, b| {
        b.score
            .cmp(&a.score)
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });

    results.truncate(30);
    Ok(results)
}

pub fn query(query_str: &str) {
    match query_results(query_str) {
        Ok(results) => match serde_json::to_string(&results) {
            Ok(json) => println!("{json}"),
            Err(error) => {
                eprintln!("NEXA search serialization error: {error}");
                std::process::exit(2);
            }
        },
        Err(error) => {
            eprintln!("NEXA search query error: {error}");
            std::process::exit(2);
        }
    }
}

// ============================================================
// RELIABLE LAUNCH ENGINE
// ============================================================

fn clean_desktop_exec(exec: &str) -> String {
    let mut cleaned = exec.to_string();
    for code in [
        "%f", "%F", "%u", "%U", "%i", "%c", "%k", "%d", "%D", "%n", "%N", "%v", "%m",
    ] {
        cleaned = cleaned.replace(code, "");
    }
    cleaned = cleaned.replace("%%", "%");
    cleaned.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn command_exists(name: &str) -> bool {
    if let Ok(path_var) = env::var("PATH") {
        for p in path_var.split(':') {
            if Path::new(p).join(name).is_file() {
                return true;
            }
        }
    }
    false
}

fn launch_desktop_file(path_str: &str) -> Result<(), String> {
    let desktop_path = Path::new(path_str);
    if !desktop_path.is_file() {
        return Err(format!("desktop file not found: {path_str}"));
    }

    let content =
        fs::read_to_string(desktop_path).map_err(|e| format!("cannot read desktop file: {e}"))?;

    let mut exec = String::new();
    let mut terminal = false;
    let mut workdir = home_dir();

    for line in content.lines() {
        let l = line.trim();
        if let Some(v) = l.strip_prefix("Exec=") {
            if exec.is_empty() {
                exec = v.trim().to_string();
            }
        } else if let Some(v) = l.strip_prefix("Terminal=") {
            terminal = v.trim().eq_ignore_ascii_case("true");
        } else if let Some(v) = l.strip_prefix("Path=") {
            let wd = PathBuf::from(v.trim());
            if wd.is_dir() {
                workdir = wd;
            }
        }
    }

    // 1. Primary launcher: gio launch (Only for GUI apps; gio launch cannot spawn terminal apps on Wayland)
    if !terminal && command_exists("gio") {
        let status = Command::new("gio")
            .arg("launch")
            .arg(desktop_path)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .process_group(0)
            .status();

        if let Ok(st) = status {
            if st.success() {
                return Ok(());
            }
        }
    }

    // 2. Direct execution (or Terminal execution)
    let cleaned_exec = clean_desktop_exec(&exec);
    let mut tokens: Vec<String> = cleaned_exec
        .split_whitespace()
        .map(|s| s.to_string())
        .collect();
    if tokens.is_empty() {
        return Err(format!("no Exec line found in {path_str}"));
    }

    // Special handling for btop: needs --force-utf so it renders properly in terminal
    if tokens[0].ends_with("btop") && !tokens.iter().any(|arg| arg == "--force-utf") {
        tokens.push("--force-utf".to_string());
    }

    let lang = env::var("LANG").unwrap_or_else(|_| "en_US.UTF-8".to_string());
    let lc_all = env::var("LC_ALL").unwrap_or_else(|_| "en_US.UTF-8".to_string());

    let mut cmd = if terminal {
        let term = env::var("TERMINAL").unwrap_or_else(|_| "kitty".to_string());
        let app_name = if desktop_path
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("")
            .to_lowercase()
            .starts_with("btop")
            || tokens[0].ends_with("btop")
        {
            "btop".to_string()
        } else if tokens[0].ends_with("yazi") {
            "yazi".to_string()
        } else {
            desktop_path
                .file_stem()
                .and_then(|s| s.to_str())
                .unwrap_or("app")
                .to_lowercase()
        };

        let mut c = Command::new(&term);
        let term_name = Path::new(&term)
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or(&term);

        match term_name {
            "kitty" | "alacritty" | "wezterm" => {
                c.arg("--class").arg(&app_name);
            }
            "foot" => {
                c.arg("-a").arg(&app_name);
            }
            "xterm" => {
                c.arg("-class").arg(&app_name);
            }
            _ => {}
        }

        // Terminal execute flag (-e for kitty, foot, alacritty, wezterm, xterm)
        c.arg("-e");
        c.args(&tokens);
        c
    } else {
        let mut c = Command::new(&tokens[0]);
        if tokens.len() > 1 {
            c.args(&tokens[1..]);
        }
        c
    };

    cmd.current_dir(workdir)
        .env("LANG", lang)
        .env("LC_ALL", lc_all)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .process_group(0)
        .spawn()
        .map(|_| ())
        .map_err(|e| format!("failed to spawn exec command: {e}"))
}

fn launch_folder_app(exec_path: &Path, workdir: &Path) -> Result<(), String> {
    if !exec_path.exists() {
        return Err(format!("executable not found: {}", exec_path.display()));
    }

    if let Ok(metadata) = fs::metadata(exec_path) {
        let mut perms = metadata.permissions();
        let mode = perms.mode();
        if mode & 0o111 == 0 {
            perms.set_mode(mode | 0o755);
            let _ = fs::set_permissions(exec_path, perms);
        }
    }

    let workdir = if workdir.is_dir() {
        workdir
    } else {
        exec_path.parent().unwrap_or_else(|| Path::new("/"))
    };

    Command::new(exec_path)
        .current_dir(workdir)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .process_group(0)
        .spawn()
        .map(|_| ())
        .map_err(|e| {
            format!(
                "failed to launch application '{}': {e}",
                exec_path.display()
            )
        })
}

fn launch_appimage(path_str: &str) -> Result<(), String> {
    let path = Path::new(path_str);
    if !path.is_file() {
        return Err(format!("AppImage not found: {path_str}"));
    }

    // Ensure executable permissions (chmod +x)
    if let Ok(metadata) = fs::metadata(path) {
        let mut perms = metadata.permissions();
        let mode = perms.mode();
        if mode & 0o111 == 0 {
            perms.set_mode(mode | 0o755);
            let _ = fs::set_permissions(path, perms);
        }
    }

    let parent_dir = path.parent().unwrap_or(&home_dir()).to_path_buf();

    Command::new(path)
        .current_dir(parent_dir)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .process_group(0)
        .spawn()
        .map(|_| ())
        .map_err(|e| format!("failed to launch AppImage: {e}"))
}

fn launch_file(path_str: &str) -> Result<(), String> {
    let path = Path::new(path_str);
    if !path.exists() {
        return Err(format!("file not found: {path_str}"));
    }

    Command::new("xdg-open")
        .arg(path)
        .current_dir(home_dir())
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .process_group(0)
        .spawn()
        .map(|_| ())
        .map_err(|e| format!("failed to open file via xdg-open: {e}"))
}

pub fn open_result(target: &str) -> Result<serde_json::Value, String> {
    let target = target.trim();
    if target.is_empty() {
        return Err("empty target".to_string());
    }

    // 1. Omnibar clipboard copy action (calculator / unit / color swatch)
    if let Some(val) = target.strip_prefix("copy:") {
        copy_text_to_wayland_clipboard(val)?;
        return Ok(serde_json::json!({ "ok": true, "action": "copied", "value": val }));
    }

    // 2. Omnibar live Hyprland window focus action
    if let Some(address) = target.strip_prefix("window:") {
        crate::desktop::workspace::focus_window(address)?;
        return Ok(serde_json::json!({ "ok": true, "action": "focused", "address": address }));
    }

    // 3. If target is directly an existing path (with optional ~ expansion)
    let target_path = if let Some(stripped) = target.strip_prefix('~') {
        home_dir().join(stripped.trim_start_matches('/'))
    } else {
        PathBuf::from(target)
    };

    if target_path.exists() {
        let path_str = target_path.to_string_lossy().to_string();
        let result = if path_str.ends_with(".desktop") {
            launch_desktop_file(&path_str)
        } else if path_str.to_lowercase().ends_with(".appimage") {
            launch_appimage(&path_str)
        } else if target_path.is_dir() {
            if let Some((exec, workdir)) = find_folder_app_executable(&target_path) {
                launch_folder_app(&exec, &workdir)
            } else {
                launch_file(&path_str)
            }
        } else if is_executable_file(&target_path) {
            let workdir = target_path.parent().unwrap_or_else(|| Path::new("/"));
            launch_folder_app(&target_path, workdir)
        } else {
            launch_file(&path_str)
        };

        result?;
        record_frecency_launch(&path_str);
        return Ok(serde_json::json!({ "ok": true, "action": "launched", "path": path_str }));
    }

    // 4. Fallback: target is a numeric ID
    if let Ok(id) = target.parse::<usize>() {
        let entries = get_cached_index()?;
        let Some(entry) = entries.iter().find(|e| e.id == id) else {
            return Err(format!("result id {id} not found"));
        };

        let result = match entry.kind.as_str() {
            "app" => {
                if entry.path.ends_with(".desktop") {
                    launch_desktop_file(&entry.path)
                } else {
                    let exec_path = PathBuf::from(&entry.exec);
                    let entry_path = PathBuf::from(&entry.path);
                    let workdir = if entry_path.is_dir() {
                        entry_path
                    } else {
                        exec_path
                            .parent()
                            .unwrap_or_else(|| Path::new("/"))
                            .to_path_buf()
                    };
                    launch_folder_app(&exec_path, &workdir)
                }
            }
            "appimage" => launch_appimage(&entry.path),
            "file" | "folder" => launch_file(&entry.path),
            other => Err(format!("unsupported search result type: {other}")),
        };

        result?;
        record_frecency_launch(&entry.path);
        return Ok(serde_json::json!({ "ok": true, "action": "launched", "path": entry.path }));
    }

    // 5. Fallback: command execution for standalone binary names
    if command_exists(target) {
        let home = home_dir();
        let shell = env::var("SHELL").unwrap_or_else(|_| "/bin/sh".to_string());
        Command::new(&shell)
            .arg("-c")
            .arg(target)
            .current_dir(&home)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .process_group(0)
            .spawn()
            .map_err(|e| format!("failed to spawn command '{target}': {e}"))?;
        return Ok(serde_json::json!({ "ok": true, "action": "command", "target": target }));
    }

    // 6. Fallback: match by desktop app ID, desktop file name, or app name
    if let Ok(entries) = get_cached_index() {
        let clean_target = target.trim_end_matches(".desktop");
        let matched = entries.iter().find(|e| {
            if e.kind != "app" {
                return false;
            }
            let file_stem = Path::new(&e.path)
                .file_stem()
                .and_then(|s| s.to_str())
                .unwrap_or("");
            file_stem == clean_target
                || file_stem == target
                || e.name.eq_ignore_ascii_case(clean_target)
                || e.exec
                    .split_whitespace()
                    .next()
                    .map(|b| b.trim_matches('"').trim_matches('\'').ends_with(clean_target))
                    .unwrap_or(false)
        });

        if let Some(entry) = matched {
            let result = if entry.path.ends_with(".desktop") {
                launch_desktop_file(&entry.path)
            } else {
                let exec_path = PathBuf::from(&entry.exec);
                let entry_path = PathBuf::from(&entry.path);
                let workdir = if entry_path.is_dir() {
                    entry_path
                } else {
                    exec_path
                        .parent()
                        .unwrap_or_else(|| Path::new("/"))
                        .to_path_buf()
                };
                launch_folder_app(&exec_path, &workdir)
            };

            result?;
            record_frecency_launch(&entry.path);
            return Ok(serde_json::json!({ "ok": true, "action": "launched", "path": entry.path }));
        }
    }

    Err(format!("invalid path or ID '{target}'"))
}

pub fn open(target: &str) {
    if let Err(error) = open_result(target) {
        eprintln!("NEXA search open error: {error}");
        std::process::exit(2);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn omnibar_math_and_units() {
        let r1 = eval_omnibar_calc("128 * 1.18").expect("calc multiply");
        assert_eq!(r1.name, "= 151.04");
        assert_eq!(r1.path, "copy:151.04");

        let r2 = eval_omnibar_calc("20% of 450").expect("percent of");
        assert_eq!(r2.name, "= 90");

        let r3 = eval_omnibar_calc("100 + 18%").expect("plus percent");
        assert_eq!(r3.name, "= 118");

        let r4 = eval_omnibar_calc("48px to rem").expect("px to rem");
        assert_eq!(r4.name, "= 3rem");

        let r5 = eval_omnibar_calc("255 to hex").expect("dec to hex");
        assert_eq!(r5.name, "= 0xFF");

        let r6 = eval_omnibar_calc("sqrt(144) + 2^3").expect("fn and pow");
        assert_eq!(r6.name, "= 20");

        // Plain numbers and app names must NOT trigger calculator spam
        assert!(eval_omnibar_calc("2026").is_none());
        assert!(eval_omnibar_calc("firefox").is_none());
        assert!(eval_omnibar_calc("pi").is_none());
        assert_eq!(eval_omnibar_calc("= pi").unwrap().name, "= 3.14159265");
    }

    #[test]
    fn omnibar_colors() {
        let c1 = eval_omnibar_color("#7aa2f7").expect("hex color");
        assert_eq!(c1.icon, "#7AA2F7");
        assert!(c1.name.contains("rgb(122, 162, 247)"));
        assert_eq!(c1.path, "copy:rgb(122, 162, 247)");

        let c2 = eval_omnibar_color("rgb(255, 128, 0)").expect("rgb color");
        assert_eq!(c2.icon, "#FF8000");
        assert_eq!(c2.path, "copy:#FF8000");
    }
}
