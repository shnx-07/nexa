use std::fs::{self, OpenOptions};
use std::io::{BufRead, BufReader, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::io::AsRawFd;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::thread;

use serde_json::{json, Value};

use crate::core::system;
use crate::hardware::{audio, brightness, network, screenTemp};
use crate::media_tools::recorder;
use crate::services::{appLauncher, clipboard, search};

pub fn socket_path() -> PathBuf {
    let dir = std::env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| {
            let uid = unsafe { libc::geteuid() };
            std::env::temp_dir().join(format!("nexa-{uid}"))
        });
    dir.join("nexa").join("nexad.sock")
}

fn acquire_lock(dir: &Path) -> Result<Option<std::fs::File>, String> {
    fs::create_dir_all(dir).map_err(|e| format!("create_dir_all {}: {e}", dir.display()))?;
    let _ = fs::set_permissions(dir, fs::Permissions::from_mode(0o700));

    let lock_path = dir.join("nexad.sock.lock");
    let file = OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .open(&lock_path)
        .map_err(|e| format!("open {}: {e}", lock_path.display()))?;

    let rc = unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) };
    if rc == 0 {
        return Ok(Some(file));
    }
    let err = std::io::Error::last_os_error();
    if err.raw_os_error() == Some(libc::EWOULDBLOCK) {
        return Ok(None);
    }
    Err(format!("flock {}: {err}", lock_path.display()))
}

type Subscribers = Arc<Mutex<Vec<UnixStream>>>;

fn broadcast(subs: &Subscribers, event: &str, data: Value) {
    let line = format!("{}\n", json!({ "event": event, "data": data }));
    let mut guard = match subs.lock() {
        Ok(g) => g,
        Err(_) => return,
    };
    guard.retain_mut(|stream| stream.write_all(line.as_bytes()).is_ok());
}

fn to_json<T: serde::Serialize>(res: Result<T, String>) -> Result<Value, String> {
    res.and_then(|v| serde_json::to_value(v).map_err(|e| e.to_string()))
}

fn param_u32(params: &Value, key: &str, default: u32) -> u32 {
    params.get(key).and_then(|v| v.as_u64()).map(|v| v as u32).unwrap_or(default)
}

fn param_u64(params: &Value, key: &str) -> Result<u64, String> {
    params
        .get(key)
        .and_then(|v| v.as_u64())
        .ok_or_else(|| format!("missing u64 param '{key}'"))
}

fn param_bool(params: &Value, key: &str, default: bool) -> bool {
    params.get(key).and_then(|v| v.as_bool()).unwrap_or(default)
}

fn param_str<'a>(params: &'a Value, key: &str) -> Result<&'a str, String> {
    params
        .get(key)
        .and_then(|v| v.as_str())
        .ok_or_else(|| format!("missing string param '{key}'"))
}

fn dispatch_rpc(
    method: &str,
    params: &Value,
    subs: &Subscribers,
) -> Result<Value, (String, String)> {
    let map_err = |e: String| ("rpc_error".to_string(), e);

    match method {
        "ping" => Ok(json!("pong")),

        // Audio
        "audio.info" => to_json(audio::info()).map_err(map_err),
        "audio.set" => {
            let v = param_u32(params, "volume", 0);
            let res = to_json(audio::set(v)).map_err(map_err)?;
            broadcast(subs, "audio.changed", res.clone());
            Ok(res)
        }
        "audio.up" => {
            let s = param_u32(params, "step", 5);
            let res = to_json(audio::up(s)).map_err(map_err)?;
            broadcast(subs, "audio.changed", res.clone());
            Ok(res)
        }
        "audio.down" => {
            let s = param_u32(params, "step", 5);
            let res = to_json(audio::down(s)).map_err(map_err)?;
            broadcast(subs, "audio.changed", res.clone());
            Ok(res)
        }
        "audio.mute" => to_json(audio::mute()).map_err(map_err),
        "audio.unmute" => to_json(audio::unmute()).map_err(map_err),
        "audio.toggleMute" => to_json(audio::toggle_mute()).map_err(map_err),
        "audio.inputInfo" => to_json(audio::input_info()).map_err(map_err),
        "audio.inputSet" => {
            let v = param_u32(params, "volume", 0);
            to_json(audio::input_set(v)).map_err(map_err)
        }
        "audio.inputToggleMute" => to_json(audio::input_toggle_mute()).map_err(map_err),
        "audio.apps" => to_json(audio::apps()).map_err(map_err),
        "audio.sources" => to_json(audio::sources()).map_err(map_err),
        "audio.appSet" => {
            let id = param_u64(params, "id").map_err(map_err)?;
            let v = param_u32(params, "volume", 100);
            to_json(audio::app_set(id, v)).map_err(map_err)
        }
        "audio.appToggleMute" => {
            let id = param_u64(params, "id").map_err(map_err)?;
            to_json(audio::app_toggle_mute(id)).map_err(map_err)
        }

        // Brightness
        "brightness.info" => to_json(brightness::info()).map_err(map_err),
        "brightness.set" => {
            let v = param_u32(params, "brightness", 50);
            let res = to_json(brightness::set(v)).map_err(map_err)?;
            broadcast(subs, "brightness.changed", res.clone());
            Ok(res)
        }
        "brightness.up" => {
            let a = param_u32(params, "amount", 5);
            let res = to_json(brightness::up(a)).map_err(map_err)?;
            broadcast(subs, "brightness.changed", res.clone());
            Ok(res)
        }
        "brightness.down" => {
            let a = param_u32(params, "amount", 5);
            let res = to_json(brightness::down(a)).map_err(map_err)?;
            broadcast(subs, "brightness.changed", res.clone());
            Ok(res)
        }

        // Recorder
        "recorder.status" => Ok(recorder::status_json()),

        // System
        "power.saver" => {
            let mode = param_str(params, "mode").map_err(map_err)?;
            let normalized = match mode.to_lowercase().as_str() {
                "auto" => "auto".to_string(),
                "on" | "enabled" | "always" | "true" => "enabled".to_string(),
                "off" | "disabled" | "never" | "false" => "disabled".to_string(),
                other => other.to_string(),
            };
            let updated = crate::state::update_state(|st| {
                st.power_saver_mode = normalized;
                crate::core::state::recompute_power_saver(st);
            }).map_err(map_err)?;
            Ok(json!({ "mode": updated.power_saver_mode, "active": updated.power_saver_active }))
        }
        "power.optics" => {
            let enabled = params.get("enabled").and_then(|v| v.as_bool());
            let updated = crate::state::update_state(|st| {
                st.dynamic_optics_reduction = enabled.unwrap_or(!st.dynamic_optics_reduction);
            }).map_err(map_err)?;
            Ok(json!({ "enabled": updated.dynamic_optics_reduction }))
        }
        "hypr.idleGet" => {
            let cfg = crate::hyprland::idle::load_config();
            serde_json::to_value(cfg).map_err(|e| ("rpc_error".to_string(), e.to_string()))
        }
        "hypr.idleSet" => {
            let cfg: crate::hyprland::idle::PowerConfig = serde_json::from_value(params.clone())
                .map_err(|e| ("invalid_params".to_string(), e.to_string()))?;
            crate::hyprland::idle::save_config(&cfg).map_err(map_err)?;
            crate::hyprland::idle::sync_idle().map_err(map_err)?;
            Ok(json!({ "ok": true }))
        }
        "power.setProfile" => {
            let profile = param_str(params, "profile").map_err(map_err)?;
            crate::desktop::power::set_profile(profile)
                .map(|_| json!({ "ok": true, "profile": profile }))
                .map_err(map_err)
        }
        "system.airplaneInfo" => to_json(system::airplane_info()).map_err(map_err),
        "system.airplaneToggle" => to_json(system::airplane_toggle()).map_err(map_err),
        "system.vpnInfo" => to_json(system::vpn_info()).map_err(map_err),
        "system.vpnToggle" => to_json(system::vpn_toggle()).map_err(map_err),
        "system.vpnConnect" => {
            let name = param_str(params, "name").map_err(map_err)?;
            to_json(system::vpn_connect(name)).map_err(map_err)
        }
        "system.vpnDisconnect" => to_json(system::vpn_disconnect()).map_err(map_err),

        // Network
        "network.wifiInfo" => to_json(network::NetworkService::new().wifi_info()).map_err(map_err),
        "network.ethernetInfo" => to_json(network::ethernet_info()).map_err(map_err),
        "network.wifiScan" => {
            let force = param_bool(params, "force", false);
            to_json(network::NetworkService::new().wifi_scan(force)).map_err(map_err)
        }
        "network.wifiSetEnabled" => {
            let enabled = param_bool(params, "enabled", true);
            network::NetworkService::new()
                .wifi_set_enabled(enabled)
                .map(|_| json!({ "ok": true }))
                .map_err(map_err)
        }
        "network.wifiConnect" => {
            let ssid = param_str(params, "ssid").map_err(map_err)?;
            let pw = params.get("password").and_then(|v| v.as_str());
            network::NetworkService::new()
                .wifi_connect(ssid, pw)
                .map(|_| json!({ "ok": true }))
                .map_err(map_err)
        }
        "network.hotspotStart" => {
            let ssid = param_str(params, "ssid").map_err(map_err)?;
            let band = params.get("band").and_then(|v| v.as_str()).unwrap_or("bg");
            let password = param_str(params, "password").map_err(map_err)?;
            network::NetworkService::new()
                .hotspot_start(ssid, band, password)
                .map(|_| json!({ "ok": true }))
                .map_err(map_err)
        }
        "network.hotspotStop" => network::NetworkService::new()
            .hotspot_stop()
            .map(|_| json!({ "ok": true }))
            .map_err(map_err),
        "network.wifiDisconnect" => network::NetworkService::new()
            .wifi_disconnect()
            .map(|_| json!({ "ok": true }))
            .map_err(map_err),
        "network.wifiForget" => {
            let ssid = param_str(params, "ssid").map_err(map_err)?;
            network::NetworkService::new()
                .wifi_forget(ssid)
                .map(|_| json!({ "ok": true }))
                .map_err(map_err)
        }
        "network.btInfo" => to_json(network::NetworkService::new().bluetooth_info()).map_err(map_err),
        "network.btSetEnabled" => {
            let enabled = param_bool(params, "enabled", true);
            network::NetworkService::new()
                .bluetooth_set_enabled(enabled)
                .map(|_| json!({ "ok": true }))
                .map_err(map_err)
        }
        "network.btScan" => {
            let enabled = param_bool(params, "enabled", true);
            network::NetworkService::new()
                .bluetooth_scan(enabled)
                .map(|_| json!({ "ok": true }))
                .map_err(map_err)
        }
        "network.btConnect" => {
            let addr = param_str(params, "address").map_err(map_err)?;
            network::NetworkService::new()
                .bluetooth_connect(addr)
                .map(|_| json!({ "ok": true }))
                .map_err(map_err)
        }
        "network.btDisconnect" => {
            let addr = param_str(params, "address").map_err(map_err)?;
            network::NetworkService::new()
                .bluetooth_disconnect(addr)
                .map(|_| json!({ "ok": true }))
                .map_err(map_err)
        }

        // ScreenTemp
        "screenTemp.evaluateSchedule" => {
            let force = param_bool(params, "force", false);
            let mut st = screenTemp::load_state();
            let changed = screenTemp::evaluate_schedule(&mut st, force).map_err(map_err)?;
            Ok(json!({ "changed": changed }))
        }

        // Search & Omnibar (zero-fork in-memory index)
        "search.initial" => {
            let limit = param_u32(params, "limit", 30) as usize;
            to_json(search::initial_results(limit)).map_err(map_err)
        }
        "search.query" => {
            let q = params.get("query").and_then(|v| v.as_str()).unwrap_or("");
            to_json(search::query_results(q)).map_err(map_err)
        }
        "search.open" => {
            let target = param_str(params, "target").map_err(map_err)?;
            search::open_result(target).map_err(map_err)
        }
        "search.run" => {
            let cmd = param_str(params, "command").map_err(map_err)?;
            search::run_detached(cmd)
                .map(|_| json!({ "ok": true }))
                .map_err(map_err)
        }
        "search.refresh" => Ok(search::refresh_result()),

        // Clipboard (zero-fork RPC)
        "clipboard.list" => to_json(clipboard::list_entries()).map_err(map_err),
        "clipboard.search" => {
            let q = params.get("query").and_then(|v| v.as_str()).unwrap_or("");
            to_json(clipboard::search_entries(q)).map_err(map_err)
        }
        "clipboard.get" => {
            let id = param_str(params, "id").map_err(map_err)?;
            clipboard::get_entry(id).map_err(map_err)
        }
        "clipboard.copy" => {
            let id = param_str(params, "id").map_err(map_err)?;
            clipboard::copy_entry(id).map_err(map_err)
        }
        "clipboard.pin" => {
            let id = param_str(params, "id").map_err(map_err)?;
            clipboard::pin_entry(id).map_err(map_err)
        }
        "clipboard.unpin" => {
            let id = param_str(params, "id").map_err(map_err)?;
            clipboard::unpin_entry(id).map_err(map_err)
        }
        "clipboard.delete" => {
            let id = param_str(params, "id").map_err(map_err)?;
            clipboard::delete_entry(id).map_err(map_err)
        }
        "clipboard.clear" => clipboard::clear_entries().map_err(map_err),

        // AppLauncher (zero-fork in-memory desktop entry cache + frecency)
        "appLauncher.list" => serde_json::to_value(appLauncher::list_payload())
            .map_err(|e| ("rpc_error".to_string(), e.to_string())),
        "appLauncher.search" => {
            let q = params.get("query").and_then(|v| v.as_str()).unwrap_or("");
            serde_json::to_value(appLauncher::search_payload(q))
                .map_err(|e| ("rpc_error".to_string(), e.to_string()))
        }
        "appLauncher.launch" => {
            let id = param_str(params, "id").map_err(map_err)?;
            appLauncher::launch_result(id).map_err(map_err)
        }
        "appLauncher.refresh" => Ok(appLauncher::refresh_payload()),

        // Live Hyprland keybindings parser (~/.config/hypr/config/binds.lua)
        "hypr.keybinds" => to_json(crate::hyprland::load_keybinds()).map_err(map_err),

        _ => Err((
            "unknown_method".to_string(),
            format!("unknown method: {method}"),
        )),
    }
}

fn handle_client(stream: UnixStream, subs: Subscribers) {
    let reader_stream = match stream.try_clone() {
        Ok(s) => s,
        Err(_) => return,
    };
    let mut writer = stream;
    let reader = BufReader::new(reader_stream);

    for line in reader.lines() {
        let line = match line {
            Ok(l) => l,
            Err(_) => break,
        };
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let req: Value = match serde_json::from_str(trimmed) {
            Ok(v) => v,
            Err(e) => {
                let err_line = format!(
                    "{}\n",
                    json!({ "id": null, "error": { "code": "invalid_json", "message": e.to_string() } })
                );
                let _ = writer.write_all(err_line.as_bytes());
                continue;
            }
        };

        let id = req.get("id").cloned().unwrap_or(Value::Null);
        let method = req.get("method").and_then(|v| v.as_str()).unwrap_or("");
        let params = req.get("params").cloned().unwrap_or(Value::Null);

        if method == "subscribe" {
            if let Ok(sub_stream) = writer.try_clone() {
                if let Ok(mut g) = subs.lock() {
                    g.push(sub_stream);
                }
            }
            let ok_line = format!("{}\n", json!({ "id": id, "result": true }));
            if writer.write_all(ok_line.as_bytes()).is_err() {
                break;
            }
            continue;
        }

        let resp = match dispatch_rpc(method, &params, &subs) {
            Ok(result) => json!({ "id": id, "result": result }),
            Err((code, message)) => json!({ "id": id, "error": { "code": code, "message": message } }),
        };
        let out = format!("{resp}\n");
        if writer.write_all(out.as_bytes()).is_err() {
            break;
        }
    }
}

pub fn run_daemon() -> Result<(), String> {
    let sock_path = socket_path();
    let dir = sock_path
        .parent()
        .ok_or_else(|| "socket path missing parent".to_string())?;
    let _lock = match acquire_lock(dir)? {
        Some(f) => f,
        None => {
            // Another nexad daemon is already running and holding the lock.
            return Ok(());
        }
    };

    if sock_path.exists() {
        let _ = fs::remove_file(&sock_path);
    }

    let listener = UnixListener::bind(&sock_path)
        .map_err(|e| format!("bind {}: {e}", sock_path.display()))?;
    let _ = fs::set_permissions(&sock_path, fs::Permissions::from_mode(0o600));

    // Pre-warm the in-memory search, launcher & frecency caches asynchronously on daemon start
    thread::spawn(|| {
        let _ = search::initial_results(1);
        let _ = appLauncher::list_payload();
    });

    let subs: Subscribers = Arc::new(Mutex::new(Vec::new()));

    for conn in listener.incoming() {
        match conn {
            Ok(stream) => {
                let subs_clone = Arc::clone(&subs);
                thread::spawn(move || handle_client(stream, subs_clone));
            }
            Err(e) => {
                eprintln!("[nexad daemon] accept error: {e}");
            }
        }
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ping_and_unknown_method() {
        let subs: Subscribers = Arc::new(Mutex::new(Vec::new()));
        assert_eq!(dispatch_rpc("ping", &Value::Null, &subs).unwrap(), json!("pong"));
        let err = dispatch_rpc("does.not.exist", &Value::Null, &subs).unwrap_err();
        assert_eq!(err.0, "unknown_method");
    }
}
