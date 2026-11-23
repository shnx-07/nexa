use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::env;
use std::fs;
use std::io::{BufRead, BufReader};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::thread;
use std::time::Duration;

// ============================================================
// BLUETOOTH AUDIO CODEC PERSISTENCE ENGINE
// ============================================================
//
// Monitors PipeWire/WirePlumber to remember per-device A2DP
// high-res audio codecs (LDAC, aptX HD, aptX, SBC-XQ, AAC)
// and automatically re-assert them upon reconnection.
// ============================================================

const CODEC_PRIORITY: &[&str] = &["ldac", "aptx_hd", "aptx", "sbc_xq", "aac", "sbc"];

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

/// Retrieves the active A2DP codec for a given card name (reads api.bluez5.codec)
pub fn get_active_codec(card: &str) -> Option<String> {
    let output = match Command::new("pactl")
        .args(["list", "cards"])
        .output()
    {
        Ok(out) => String::from_utf8_lossy(&out.stdout).to_string(),
        Err(_) => return None,
    };

    let mut in_target_card = false;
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
                        return Some(trimmed[start + 1..start + 1 + end].to_string());
                    }
                }
            }
        }
    }
    None
}

/// Queries codecs offered by the Bluetooth card via pactl bluez message
pub fn get_offered_codecs(card: &str) -> Vec<String> {
    let message_path = format!("/card/{card}/bluez");
    let output = match Command::new("pactl")
        .args(["send-message", &message_path, "list-codecs"])
        .output()
    {
        Ok(out) => String::from_utf8_lossy(&out.stdout).to_string(),
        Err(_) => return Vec::new(),
    };

    let trimmed = output.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }

    // Attempt JSON parsing (array of strings or array of objects with "name")
    if let Ok(val) = serde_json::from_str::<serde_json::Value>(trimmed) {
        if let Some(arr) = val.as_array() {
            let mut list = Vec::new();
            for item in arr {
                if let Some(s) = item.as_str() {
                    list.push(s.to_string());
                } else if let Some(obj) = item.as_object() {
                    if let Some(name) = obj.get("name").and_then(|n| n.as_str()) {
                        list.push(name.to_string());
                    }
                }
            }
            if !list.is_empty() {
                return list;
            }
        }
    }

    // Fallback parsing for bare tokens
    let clean = trimmed.replace(['[', ']', '"'], "");
    clean
        .split(',')
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .collect()
}

/// Switches the card's active codec via PipeWire message
pub fn switch_codec(card: &str, codec: &str) -> Result<(), String> {
    // If the device is already using this codec, avoid renegotiating the link
    if let Some(ref current) = get_active_codec(card) {
        if current.eq_ignore_ascii_case(codec) {
            return Ok(());
        }
    }

    let message_path = format!("/card/{card}/bluez");
    let codec_arg = format!("\"{codec}\"");
    let status = Command::new("pactl")
        .args(["send-message", &message_path, "switch-codec", &codec_arg])
        .status()
        .map_err(|e| format!("Failed to run pactl switch-codec: {e}"))?;

    if status.success() {
        Ok(())
    } else {
        Err(format!("pactl switch-codec exited with status {status}"))
    }
}

// ------------------------------------------------------------
// HIGH-RES RECONNECT RECONCILIATION
// ------------------------------------------------------------

/// Applies remembered or optimal high-res codec for a single device address
pub fn apply_device_codec(address: &str) -> Result<String, String> {
    let card = card_name_for(address);
    let store = load_store();
    let norm = normalize_address(address);

    let offered = get_offered_codecs(&card);
    if offered.is_empty() {
        return Err(format!("Device {address} ({card}) offers no A2DP codecs"));
    }

    // 1. Check if user hand-picked a codec for this device
    let target_codec = if let Some(pref) = store.get(&norm) {
        if offered.iter().any(|c| c.eq_ignore_ascii_case(&pref.codec)) {
            pref.codec.clone()
        } else {
            // Pick highest available fallback
            select_best_codec(&offered)
        }
    } else {
        // Pick best available high-res codec automatically
        select_best_codec(&offered)
    };

    // 2. Switch codec if needed
    switch_codec(&card, &target_codec)?;
    println!("[NEXA BT-Audio] Device {address} synced to high-res codec: {target_codec}");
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
            let codec = &args[2];
            let card = card_name_for(addr);

            let offered = get_offered_codecs(&card);
            if !offered.is_empty() && !offered.iter().any(|c| c.eq_ignore_ascii_case(codec)) {
                return Err(format!("Codec '{codec}' is not offered by device {addr}"));
            }

            switch_codec(&card, codec)?;

            // Store preference
            let mut store = load_store();
            let norm = normalize_address(addr);
            store.insert(
                norm,
                BtDevicePref {
                    codec: codec.to_string(),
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
