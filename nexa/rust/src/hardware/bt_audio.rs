use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::env;
use std::fs;
use std::io::{BufRead, BufReader};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::{Mutex, OnceLock};
use std::thread;
use std::time::{Duration, Instant};

// ============================================================
// BLUETOOTH AUDIO CODEC PERSISTENCE ENGINE
// ============================================================
//
// Monitors PipeWire/WirePlumber to remember per-device A2DP
// high-res audio codecs (LDAC, aptX HD, aptX, SBC-XQ, AAC)
// and automatically re-assert them upon reconnection.
// ============================================================

const CODEC_PRIORITY: &[&str] = &["ldac", "aptx_hd", "aptx", "aac", "sbc", "sbc_xq"];

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BtCodecInfo {
    pub address: String,
    pub card: String,
    pub active_codec: Option<String>,
    pub offered_codecs: Vec<String>,
    pub preferred_codec: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct BtDevicePref {
    pub codec: String,
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default)]
    pub updated_at: u64,
}

pub type BtCodecStore = HashMap<String, BtDevicePref>;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BtAudioStatus {
    pub cards: Vec<BtCodecInfo>,
    pub mic_autoswitch: bool,
}

// ------------------------------------------------------------
// UTILITY FUNCTIONS
// ------------------------------------------------------------

pub fn normalize_address(addr: &str) -> String {
    addr.replace(':', "_").to_uppercase()
}

pub fn card_name_for(addr: &str) -> String {
    format!("bluez_card.{}", normalize_address(addr))
}

pub fn address_from_card(card: &str) -> String {
    let clean = card.trim_start_matches("bluez_card.");
    clean.replace('_', ":").to_uppercase()
}

fn config_path() -> PathBuf {
    let home = env::var("HOME").unwrap_or_else(|_| ".".to_string());
    PathBuf::from(home)
        .join(".config")
        .join("nexa")
        .join("config")
        .join("bluetooth-codecs.json")
}

fn current_timestamp() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

// ------------------------------------------------------------
// PERSISTENT STORAGE
// ------------------------------------------------------------

pub fn load_store() -> BtCodecStore {
    let path = config_path();
    if let Ok(content) = fs::read_to_string(&path) {
        if let Ok(store) = serde_json::from_str::<BtCodecStore>(&content) {
            return store;
        }
    }
    HashMap::new()
}

pub fn save_store(store: &BtCodecStore) -> Result<(), String> {
    let path = config_path();
    let json = serde_json::to_string_pretty(store)
        .map_err(|e| format!("Failed to serialize bluetooth codec config: {e}"))?;
    crate::core::fs_utils::atomic_write(&path, json)
}

// ------------------------------------------------------------
// PIPEWIRE / PULSE COMMUNICATION
// ------------------------------------------------------------

/// Lists all connected BlueZ cards from pactl: Vec<(address, card_name)>
pub fn list_connected_cards() -> Vec<(String, String)> {
    let output = match Command::new("pactl")
        .args(["list", "cards", "short"])
        .output()
    {
        Ok(out) => String::from_utf8_lossy(&out.stdout).to_string(),
        Err(_) => return Vec::new(),
    };

    let mut cards = Vec::new();
    for line in output.lines() {
        let parts: Vec<&str> = line.split_whitespace().collect();
        for part in parts {
            if part.starts_with("bluez_card.") {
                let card_name = part.to_string();
                let addr = address_from_card(&card_name);
                cards.push((addr, card_name));
                break;
            }
        }
    }
    cards
}

pub fn canonicalize_codec(raw: &str) -> Option<String> {
    let s = raw
        .trim()
        .trim_matches('"')
        .to_lowercase()
        .replace(['-', ' '], "_");
    if s.is_empty() || s.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    let mapped = match s.as_str() {
        "ldac" => "ldac",
        "aptx_hd" | "aptxhd" => "aptx_hd",
        "aptx_ll" | "aptxll" => "aptx_ll",
        "aptx" => "aptx",
        "aac" => "aac",
        "sbc_xq" | "sbcxq" => "sbc_xq",
        "sbc" => "sbc",
        "lc3plus_hr" => "lc3plus_hr",
        "lc3" => "lc3",
        "faststream" => "faststream",
        other if other.starts_with("opus") => other,
        _ => return None,
    };
    Some(mapped.to_string())
}

/// Retrieves the active A2DP codec for a given card name (reads sink `api.bluez5.codec` or card `Active Profile`)
pub fn get_active_codec(card: &str) -> Option<String> {
    // 1. In PipeWire 1.6+, `api.bluez5.codec` lives on the active bluez_output sink
    if let Ok(out) = Command::new("pactl").args(["list", "sinks"]).output() {
        let text = String::from_utf8_lossy(&out.stdout);
        let mut current_codec: Option<String> = None;
        let mut matches_card = false;
        for line in text.lines() {
            let trimmed = line.trim();
            if trimmed.starts_with("Sink #") {
                if matches_card && current_codec.is_some() {
                    return current_codec;
                }
                current_codec = None;
                matches_card = false;
            } else if trimmed == format!("device.name = \"{card}\"") {
                matches_card = true;
            } else if trimmed.starts_with("api.bluez5.codec") {
                if let Some(start) = trimmed.find('"') {
                    if let Some(end) = trimmed[start + 1..].find('"') {
                        let raw = &trimmed[start + 1..start + 1 + end];
                        current_codec = canonicalize_codec(raw).or_else(|| Some(raw.to_lowercase()));
                    }
                }
            }
        }
        if matches_card && current_codec.is_some() {
            return current_codec;
        }
    }

    // 2. Fallback: inspect `pactl list cards` Active Profile and profile description
    let output = match Command::new("pactl").args(["list", "cards"]).output() {
        Ok(out) => String::from_utf8_lossy(&out.stdout).to_string(),
        Err(_) => return None,
    };

    let mut in_target_card = false;
    let mut profile_codecs: HashMap<String, String> = HashMap::new();
    let mut active_profile: Option<String> = None;

    for line in output.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with("Name: ") {
            let name = trimmed.trim_start_matches("Name: ").trim();
            in_target_card = name == card;
        } else if in_target_card {
            if trimmed.starts_with("Card #") {
                break;
            }
            if trimmed.contains("api.bluez5.codec") {
                if let Some(start) = trimmed.find('"') {
                    if let Some(end) = trimmed[start + 1..].find('"') {
                        let raw = &trimmed[start + 1..start + 1 + end];
                        return canonicalize_codec(raw).or_else(|| Some(raw.to_lowercase()));
                    }
                }
            }
            if let Some((prof, rest)) = trimmed.split_once(':') {
                let p = prof.trim();
                if p.starts_with("a2dp-sink") {
                    let slug = if let Some(suffix) = p.strip_prefix("a2dp-sink-") {
                        canonicalize_codec(suffix)
                    } else if let Some(idx) = rest.find("codec ") {
                        let after = &rest[idx + 6..];
                        let end = after.find(')').unwrap_or(after.len());
                        canonicalize_codec(&after[..end])
                    } else {
                        None
                    };
                    if let Some(s) = slug {
                        profile_codecs.insert(p.to_string(), s);
                    }
                }
            }
            if let Some(act) = trimmed.strip_prefix("Active Profile:") {
                active_profile = Some(act.trim().to_string());
            }
        }
    }

    active_profile.and_then(|ap| profile_codecs.remove(&ap))
}

/// Returns `(codec_slug, optional_pipewire_message_id)` pairs offered by the card.
fn list_codec_entries(card: &str) -> Vec<(String, Option<String>)> {
    let mut entries: Vec<(String, Option<String>)> = Vec::new();
    let message_path = format!("/card/{card}/bluez");

    if let Ok(out) = Command::new("pactl")
        .args(["send-message", &message_path, "list-codecs"])
        .output()
    {
        let trimmed = String::from_utf8_lossy(&out.stdout).trim().to_string();
        if let Ok(val) = serde_json::from_str::<serde_json::Value>(&trimmed) {
            if let Some(arr) = val.as_array() {
                for item in arr {
                    if let Some(s) = item.as_str() {
                        if let Some(slug) = canonicalize_codec(s) {
                            if !entries.iter().any(|(c, _)| c == &slug) {
                                entries.push((slug, Some(s.to_string())));
                            }
                        }
                    } else if let Some(obj) = item.as_object() {
                        let raw_name = obj.get("name").and_then(|n| n.as_str());
                        let raw_desc = obj.get("description").and_then(|d| d.as_str());
                        let slug = raw_name
                            .and_then(canonicalize_codec)
                            .or_else(|| raw_desc.and_then(canonicalize_codec));
                        if let Some(slug) = slug {
                            if !entries.iter().any(|(c, _)| c == &slug) {
                                entries.push((slug, raw_name.map(|s| s.to_string())));
                            }
                        }
                    }
                }
            }
        }
    }

    // Fallback / supplement from `pactl list cards` A2DP sink profiles
    if let Ok(out) = Command::new("pactl").args(["list", "cards"]).output() {
        let text = String::from_utf8_lossy(&out.stdout);
        let mut in_target = false;
        let mut in_profiles = false;
        for line in text.lines() {
            let trimmed = line.trim();
            if trimmed.starts_with("Name: ") {
                in_target = trimmed.trim_start_matches("Name: ").trim() == card;
                in_profiles = false;
            } else if in_target {
                if trimmed.starts_with("Card #") {
                    break;
                }
                if trimmed == "Profiles:" {
                    in_profiles = true;
                    continue;
                }
                if in_profiles {
                    if trimmed.starts_with("Active Profile:") || trimmed.starts_with("Ports:") {
                        in_profiles = false;
                        continue;
                    }
                    if let Some((prof, rest)) = trimmed.split_once(':') {
                        let p = prof.trim();
                        if p.starts_with("a2dp-sink") && rest.contains("available: yes") {
                            let slug = if let Some(suffix) = p.strip_prefix("a2dp-sink-") {
                                canonicalize_codec(suffix)
                            } else if let Some(idx) = rest.find("codec ") {
                                let after = &rest[idx + 6..];
                                let end = after.find(')').unwrap_or(after.len());
                                canonicalize_codec(&after[..end])
                            } else {
                                None
                            };
                            if let Some(slug) = slug {
                                if !entries.iter().any(|(c, _)| c == &slug) {
                                    entries.push((slug, None));
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    if entries.is_empty() {
        if let Some(active) = get_active_codec(card) {
            entries.push((active, None));
        }
    }

    entries
}

/// Queries human-readable codec slugs offered by the Bluetooth card
pub fn get_offered_codecs(card: &str) -> Vec<String> {
    list_codec_entries(card)
        .into_iter()
        .map(|(slug, _)| slug)
        .collect()
}

/// Switches the card's active codec via PipeWire message or card profile
pub fn switch_codec(card: &str, codec: &str) -> Result<(), String> {
    let target = canonicalize_codec(codec)
        .ok_or_else(|| format!("Invalid Bluetooth codec '{codec}'"))?;

    // If the device is already using this codec, avoid renegotiating the link
    if let Some(ref current) = get_active_codec(card) {
        if current.eq_ignore_ascii_case(&target) {
            return Ok(());
        }
    }

    // 1. Prefer exact PipeWire bluez message ID from list-codecs
    let entries = list_codec_entries(card);
    if let Some((_, Some(msg_id))) = entries.iter().find(|(slug, _)| slug == &target) {
        let message_path = format!("/card/{card}/bluez");
        let codec_arg = format!("\"{msg_id}\"");
        if let Ok(status) = Command::new("pactl")
            .args(["send-message", &message_path, "switch-codec", &codec_arg])
            .status()
        {
            if status.success() {
                return Ok(());
            }
        }
    }

    // 2. Fallback to `pactl set-card-profile`
    if let Some(profile) = best_a2dp_profile(card, Some(&target)) {
        let status = Command::new("pactl")
            .args(["set-card-profile", card, &profile])
            .status()
            .map_err(|e| format!("Failed to run pactl set-card-profile: {e}"))?;
        if status.success() {
            return Ok(());
        }
        return Err(format!("pactl set-card-profile exited with status {status}"));
    }

    Err(format!("No matching PipeWire codec/profile '{target}' on {card}"))
}

// ------------------------------------------------------------
// HIGH-RES RECONNECT RECONCILIATION
// ------------------------------------------------------------

/// Checks whether a connected BlueZ card has a stuck A2DP transport
/// (e.g. `bluez5.profile = "off"` or `Active Profile: off` despite offered A2DP profiles).
pub fn is_a2dp_transport_stuck(address: &str) -> bool {
    let card = card_name_for(address);
    let output = match Command::new("pactl").args(["list", "cards"]).output() {
        Ok(out) => String::from_utf8_lossy(&out.stdout).to_string(),
        Err(_) => return false,
    };

    let mut in_target = false;
    let mut card_found = false;
    let mut has_a2dp_profile = false;
    let mut active_profile_off = false;

    for line in output.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with("Name: ") {
            in_target = trimmed.trim_start_matches("Name: ").trim() == card;
            if in_target {
                card_found = true;
            }
        } else if in_target {
            if trimmed.starts_with("Card #") {
                break;
            }
            if trimmed.starts_with("a2dp-sink") && trimmed.contains("available: yes") {
                has_a2dp_profile = true;
            }
            if trimmed == "Active Profile: off" {
                active_profile_off = true;
            }
        }
    }

    card_found && has_a2dp_profile && active_profile_off
}

fn best_a2dp_profile(card: &str, preferred_codec: Option<&str>) -> Option<String> {
    let output = Command::new("pactl").args(["list", "cards"]).output().ok()?;
    let text = String::from_utf8_lossy(&output.stdout);

    let mut in_target = false;
    let mut in_profiles = false;
    let mut profiles: Vec<String> = Vec::new();

    for line in text.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with("Name: ") {
            in_target = trimmed.trim_start_matches("Name: ").trim() == card;
            in_profiles = false;
        } else if in_target {
            if trimmed.starts_with("Card #") {
                break;
            }
            if trimmed == "Profiles:" {
                in_profiles = true;
                continue;
            }
            if in_profiles {
                if trimmed.starts_with("Active Profile:") || trimmed.starts_with("Ports:") {
                    in_profiles = false;
                    continue;
                }
                if let Some((name, rest)) = trimmed.split_once(':') {
                    let p = name.trim();
                    if p.starts_with("a2dp-sink") && rest.contains("available: yes") {
                        profiles.push(p.to_string());
                    }
                }
            }
        }
    }

    if profiles.is_empty() {
        return None;
    }

    if let Some(pref) = preferred_codec {
        let exact = format!("a2dp-sink-{pref}");
        if let Some(found) = profiles.iter().find(|p| p.eq_ignore_ascii_case(&exact)) {
            return Some(found.clone());
        }
    }

    for candidate in ["a2dp-sink-sbc", "a2dp-sink", "a2dp-sink-sbc_xq"] {
        if let Some(found) = profiles.iter().find(|p| *p == candidate) {
            return Some(found.clone());
        }
    }

    profiles.into_iter().next()
}

/// Forces BlueZ/PipeWire to renegotiate a fresh AVDTP stream (`switch-codec`
/// bounce when multiple codecs exist, falling back to `off` -> `a2dp-sink*`)
/// to clear stale `Stream End Point in Use (19)` / `Bad State (49)` states.
pub fn recover_a2dp_profile(address: &str) -> Result<(), String> {
    static COOLDOWN: OnceLock<Mutex<HashMap<String, Instant>>> = OnceLock::new();
    let norm = normalize_address(address);
    {
        let map = COOLDOWN.get_or_init(|| Mutex::new(HashMap::new()));
        if let Ok(mut guard) = map.lock() {
            if let Some(last) = guard.get(&norm) {
                if last.elapsed() < Duration::from_secs(10) {
                    return Ok(());
                }
            }
            guard.insert(norm.clone(), Instant::now());
        }
    }

    let card = card_name_for(address);
    let store = load_store();
    let pref = store.get(&norm).and_then(|p| canonicalize_codec(&p.codec));

    // 1. Preferred: bounce via PipeWire `switch-codec` message to trigger a fresh AVDTP SET_CONFIGURATION
    let entries = list_codec_entries(&card);
    let msg_entries: Vec<(&str, &str)> = entries
        .iter()
        .filter_map(|(slug, id)| id.as_deref().map(|m| (slug.as_str(), m)))
        .collect();
    if msg_entries.len() >= 2 {
        let offered: Vec<String> = msg_entries.iter().map(|(s, _)| s.to_string()).collect();
        let target_slug = pref
            .as_ref()
            .filter(|p| offered.iter().any(|o| o.eq_ignore_ascii_case(p)))
            .cloned()
            .unwrap_or_else(|| select_best_codec(&offered));
        if let (Some((_, target_id)), Some((_, other_id))) = (
            msg_entries.iter().find(|(s, _)| s.eq_ignore_ascii_case(&target_slug)),
            msg_entries.iter().find(|(s, _)| !s.eq_ignore_ascii_case(&target_slug)),
        ) {
            let message_path = format!("/card/{card}/bluez");
            let other_arg = format!("\"{other_id}\"");
            let target_arg = format!("\"{target_id}\"");
            let first = Command::new("pactl")
                .args(["send-message", &message_path, "switch-codec", &other_arg])
                .status();
            if first.map(|s| s.success()).unwrap_or(false) {
                thread::sleep(Duration::from_millis(250));
                let second = Command::new("pactl")
                    .args(["send-message", &message_path, "switch-codec", &target_arg])
                    .status();
                if second.map(|s| s.success()).unwrap_or(false) {
                    println!("[NEXA BT-Audio] Renegotiated AVDTP codec '{target_slug}' for {address}");
                    return Ok(());
                }
            }
        }
    }

    // 2. Fallback: bounce card profile (`off` -> `a2dp-sink*`)
    let target = best_a2dp_profile(&card, pref.as_deref())
        .ok_or_else(|| format!("No available A2DP sink profile on {card}"))?;

    let off_status = Command::new("pactl")
        .args(["set-card-profile", &card, "off"])
        .status()
        .map_err(|e| format!("Failed to reset card profile: {e}"))?;
    if !off_status.success() {
        return Err(format!("pactl set-card-profile off failed for {card}"));
    }

    thread::sleep(Duration::from_millis(450));

    let on_status = Command::new("pactl")
        .args(["set-card-profile", &card, &target])
        .status()
        .map_err(|e| format!("Failed to restore card profile {target}: {e}"))?;
    if !on_status.success() {
        return Err(format!("pactl set-card-profile {target} failed for {card}"));
    }

    println!("[NEXA BT-Audio] Recovered A2DP profile '{target}' for {address}");
    Ok(())
}

/// Applies remembered or optimal high-res codec for a single device address
pub fn apply_device_codec(address: &str) -> Result<String, String> {
    static APPLY_DEBOUNCE: OnceLock<Mutex<HashMap<String, Instant>>> = OnceLock::new();
    let norm = normalize_address(address);
    {
        let map = APPLY_DEBOUNCE.get_or_init(|| Mutex::new(HashMap::new()));
        if let Ok(mut guard) = map.lock() {
            if let Some(last) = guard.get(&norm) {
                if last.elapsed() < Duration::from_secs(3) {
                    let card = card_name_for(address);
                    return Ok(get_active_codec(&card).unwrap_or_else(|| "sbc".to_string()));
                }
            }
            guard.insert(norm.clone(), Instant::now());
        }
    }

    let card = card_name_for(address);
    let store = load_store();

    let offered = get_offered_codecs(&card);
    if offered.is_empty() {
        return Err(format!("Device {address} ({card}) offers no A2DP codecs"));
    }

    // 1. Check if user hand-picked a valid codec for this device
    let target_codec = if let Some(pref) = store.get(&norm) {
        if let Some(valid_pref) = canonicalize_codec(&pref.codec) {
            if offered.iter().any(|c| c.eq_ignore_ascii_case(&valid_pref)) {
                valid_pref
            } else {
                select_best_codec(&offered)
            }
        } else {
            select_best_codec(&offered)
        }
    } else {
        // Pick best available hardware codec automatically (keeps SBC ahead of synthetic SBC-XQ)
        select_best_codec(&offered)
    };

    // 2. Switch codec if needed (no-op when already active)
    switch_codec(&card, &target_codec)?;
    println!("[NEXA BT-Audio] Device {address} synced to codec: {target_codec}");
    Ok(target_codec)
}

/// Chooses the highest fidelity codec offered based on the priority matrix
fn select_best_codec(offered: &[String]) -> String {
    for &candidate in CODEC_PRIORITY {
        if let Some(found) = offered.iter().find(|o| o.eq_ignore_ascii_case(candidate)) {
            return found.clone();
        }
    }
    offered.first().cloned().unwrap_or_else(|| "sbc".to_string())
}

/// Scans all connected Bluetooth cards and enforces remembered high-res codecs
pub fn apply_all() -> usize {
    let cards = list_connected_cards();
    let mut applied_count = 0;

    for (addr, _card) in cards {
        if apply_device_codec(&addr).is_ok() {
            applied_count += 1;
        }
    }
    applied_count
}

// ------------------------------------------------------------
// SETTINGS & MIC PROFILE CONTROL
// ------------------------------------------------------------

pub fn get_mic_autoswitch() -> bool {
    let output = match Command::new("wpctl")
        .args(["settings", "bluetooth.autoswitch-to-headset-profile"])
        .output()
    {
        Ok(out) => String::from_utf8_lossy(&out.stdout).to_string(),
        Err(_) => return true,
    };
    output.contains("Value: true")
}

pub fn set_mic_autoswitch(enable: bool) -> Result<(), String> {
    let val_str = if enable { "true" } else { "false" };
    let status = Command::new("wpctl")
        .args(["settings", "--save", "bluetooth.autoswitch-to-headset-profile", val_str])
        .status()
        .map_err(|e| format!("Failed to set wireplumber autoswitch: {e}"))?;

    if status.success() {
        Ok(())
    } else {
        Err(format!("wpctl settings failed with status {status}"))
    }
}

// ------------------------------------------------------------
// FULL STATUS QUERY
// ------------------------------------------------------------

pub fn get_status() -> BtAudioStatus {
    let cards = list_connected_cards();
    let store = load_store();
    let mut info_list = Vec::new();

    for (addr, card) in cards {
        let active = get_active_codec(&card);
        let offered = get_offered_codecs(&card);
        let norm = normalize_address(&addr);
        let preferred = store.get(&norm).map(|p| p.codec.clone());

        info_list.push(BtCodecInfo {
            address: addr,
            card,
            active_codec: active,
            offered_codecs: offered,
            preferred_codec: preferred,
        });
    }

    BtAudioStatus {
        cards: info_list,
        mic_autoswitch: get_mic_autoswitch(),
    }
}

// ------------------------------------------------------------
// DAEMON & RECONNECT EVENT WATCHER
// ------------------------------------------------------------

/// Subscribes to PipeWire card events and reconciles Bluetooth codecs immediately
pub fn run_watch() -> Result<(), String> {
    println!("[NEXA BT-Audio] Starting PipeWire/WirePlumber Bluetooth codec monitor...");

    // Initial reconciliation
    apply_all();

    let mut child = Command::new("pactl")
        .arg("subscribe")
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("Failed to start pactl subscribe: {e}"))?;

    let stdout = child.stdout.take().ok_or("Failed to open pactl stdout")?;
    let reader = BufReader::new(stdout);

    for line in reader.lines() {
        if let Ok(l) = line {
            if l.contains("on card") {
                // Short settling delay for WirePlumber to finish A2DP discovery
                thread::sleep(Duration::from_millis(800));
                apply_all();
            }
        }
    }

    let _ = child.wait();
    Ok(())
}

// ------------------------------------------------------------
// CLI DISPATCHER
// ------------------------------------------------------------

pub fn handle(args: &[String]) -> Result<(), String> {
    if args.is_empty() {
        let status = get_status();
        println!("{}", serde_json::to_string_pretty(&status).map_err(|e| e.to_string())?);
        return Ok(());
    }

    match args[0].as_str() {
        "status" | "info" | "get" => {
            let status = get_status();
            println!("{}", serde_json::to_string_pretty(&status).map_err(|e| e.to_string())?);
            Ok(())
        }

        "cards" => {
            let cards = list_connected_cards();
            for (addr, card) in cards {
                println!("{addr}\t{card}");
            }
            Ok(())
        }

        "list" => {
            if args.len() >= 2 {
                let addr = &args[1];
                let card = card_name_for(addr);
                let active = get_active_codec(&card).unwrap_or_else(|| "none".to_string());
                let offered = get_offered_codecs(&card);
                println!("Device: {addr} ({card})");
                for c in offered {
                    if c == active {
                        println!("  {c}\tactive");
                    } else {
                        println!("  {c}\tavailable");
                    }
                }
            } else {
                let status = get_status();
                for dev in status.cards {
                    println!("Device: {} ({})", dev.address, dev.card);
                    let active = dev.active_codec.unwrap_or_else(|| "none".to_string());
                    for c in dev.offered_codecs {
                        if c == active {
                            println!("  {c}\tactive");
                        } else {
                            println!("  {c}\tavailable");
                        }
                    }
                }
            }
            Ok(())
        }

        "set" => {
            if args.len() < 3 {
                return Err("Usage: nexad bt-audio set <address> <codec>".to_string());
            }
            let addr = &args[1];
            let codec = canonicalize_codec(&args[2])
                .ok_or_else(|| format!("Invalid Bluetooth codec '{}'", args[2]))?;
            let card = card_name_for(addr);

            let offered = get_offered_codecs(&card);
            if !offered.is_empty() && !offered.iter().any(|c| c.eq_ignore_ascii_case(&codec)) {
                return Err(format!("Codec '{codec}' is not offered by device {addr}"));
            }

            switch_codec(&card, &codec)?;

            // Store preference
            let mut store = load_store();
            let norm = normalize_address(addr);
            store.insert(
                norm,
                BtDevicePref {
                    codec: codec.clone(),
                    name: None,
                    updated_at: current_timestamp(),
                },
            );
            save_store(&store)?;

            println!("[NEXA BT-Audio] Set and remembered codec '{codec}' for device {addr}");
            Ok(())
        }

        "forget" => {
            if args.len() < 2 {
                return Err("Usage: nexad bt-audio forget <address>".to_string());
            }
            let addr = &args[1];
            let norm = normalize_address(addr);
            let mut store = load_store();
            store.remove(&norm);
            save_store(&store)?;
            println!("[NEXA BT-Audio] Forgot saved codec preference for {addr}");
            Ok(())
        }

        "apply" => {
            if args.len() >= 2 {
                let addr = &args[1];
                let applied = apply_device_codec(addr)?;
                println!("[NEXA BT-Audio] Applied codec '{applied}' to {addr}");
            } else {
                let count = apply_all();
                println!("[NEXA BT-Audio] Reconciled codecs across {count} connected device(s)");
            }
            Ok(())
        }

        "mic" => {
            if args.len() < 2 || args[1] == "status" {
                let enabled = get_mic_autoswitch();
                println!("{}", if enabled { "on" } else { "off" });
                return Ok(());
            }
            match args[1].to_lowercase().as_str() {
                "on" | "true" | "1" | "enable" => {
                    set_mic_autoswitch(true)?;
                    println!("[NEXA BT-Audio] Headset mic auto-switch: ON");
                }
                "off" | "false" | "0" | "disable" => {
                    set_mic_autoswitch(false)?;
                    println!("[NEXA BT-Audio] Headset mic auto-switch: OFF (stay in stereo playback)");
                }
                "toggle" => {
                    let cur = get_mic_autoswitch();
                    set_mic_autoswitch(!cur)?;
                    println!("[NEXA BT-Audio] Headset mic auto-switch: {}", if !cur { "ON" } else { "OFF" });
                }
                other => return Err(format!("Unknown mic option: {other}. Use on|off|status|toggle")),
            }
            Ok(())
        }

        "watch" | "daemon" => run_watch(),

        action => Err(format!(
            "Unknown bt-audio action: {action}. Available: status, cards, list, set, forget, apply, mic, watch"
        )),
    }
}
