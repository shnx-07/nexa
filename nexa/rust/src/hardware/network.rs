use serde::Serialize;
use std::{
    collections::{HashMap, HashSet},
    ffi::OsStr,
    fs,
    process::Command,
    sync::Mutex,
    thread,
    time::{Duration, Instant},
};
use zbus::blocking::Connection;
use zbus::zvariant::{OwnedObjectPath, OwnedValue, Value};

type ManagedObjects = HashMap<OwnedObjectPath, HashMap<String, HashMap<String, OwnedValue>>>;

fn val_to_str<'a>(val: &'a OwnedValue) -> Option<&'a str> {
    match &**val {
        Value::Str(s) => Some(s.as_str()),
        _ => None,
    }
}

fn val_to_string(val: &OwnedValue) -> Option<String> {
    val_to_str(val).map(|s| s.to_string())
}

fn val_to_path(val: &OwnedValue) -> Option<OwnedObjectPath> {
    match &**val {
        Value::ObjectPath(p) => OwnedObjectPath::try_from(p.as_str()).ok(),
        Value::Str(s) => OwnedObjectPath::try_from(s.as_str()).ok(),
        _ => None,
    }
}

fn val_to_bool(val: &OwnedValue) -> Option<bool> {
    match &**val {
        Value::Bool(b) => Some(*b),
        _ => None,
    }
}

fn val_to_u32(val: &OwnedValue) -> Option<u32> {
    match &**val {
        Value::U32(v) => Some(*v),
        Value::U16(v) => Some(*v as u32),
        Value::U8(v) => Some(*v as u32),
        Value::I32(v) => Some(*v as u32),
        _ => None,
    }
}

fn val_to_u8(val: &OwnedValue) -> Option<u8> {
    match &**val {
        Value::U8(v) => Some(*v),
        Value::U32(v) => Some(*v as u8),
        _ => None,
    }
}

fn val_to_ssid(val: &OwnedValue) -> Option<String> {
    match &**val {
        Value::Array(arr) => {
            let bytes: Vec<u8> = arr
                .iter()
                .filter_map(|v| match v {
                    Value::U8(b) => Some(*b),
                    _ => None,
                })
                .collect();
            if bytes.is_empty() {
                None
            } else {
                Some(String::from_utf8_lossy(&bytes).trim().to_string())
            }
        }
        Value::Str(s) => {
            let trimmed = s.as_str().trim();
            if trimmed.is_empty() {
                None
            } else {
                Some(trimmed.to_string())
            }
        }
        _ => None,
    }
}

fn val_to_ipv4(val: &OwnedValue) -> Option<String> {
    match &**val {
        Value::Array(arr) => {
            for item in arr.iter() {
                if let Value::Dict(dict) = item {
                    for (k, v) in dict.iter() {
                        if let Value::Str(key) = k {
                            if key.as_str() == "address" {
                                let unwrapped = match v {
                                    Value::Value(inner) => inner.as_ref(),
                                    other => other,
                                };
                                if let Value::Str(addr) = unwrapped {
                                    return Some(addr.as_str().to_string());
                                }
                            }
                        }
                    }
                }
            }
            None
        }
        _ => None,
    }
}

// ============================================================
// PUBLIC DATA
// ============================================================

#[derive(Debug, Clone, Serialize)]
pub struct WifiInfo {
    pub enabled: bool,
    pub connected: bool,
    pub has_internet: bool,

    pub interface: String,
    pub ssid: String,
    pub signal: u8,
    pub security: String,

    pub frequency_mhz: u32,
    pub band: String,

    pub ipv4: String,

    pub download_bps: u64,
    pub upload_bps: u64,
}

#[derive(Debug, Clone, Serialize)]
pub struct WifiNetwork {
    pub ssid: String,
    pub signal: u8,
    pub security: String,

    pub frequency_mhz: u32,
    pub band: String,

    pub known: bool,
    pub connected: bool,
}

pub use super::bluetooth::{BluetoothDevice, BluetoothInfo};

// ============================================================
// INTERNAL TRAFFIC STATE
// ============================================================

struct TrafficSample {
    interface: String,
    rx: u64,
    tx: u64,
    at: Instant,
}

pub struct NetworkService {
    traffic: Mutex<Option<TrafficSample>>,
}

impl NetworkService {
    pub fn new() -> Self {
        Self {
            traffic: Mutex::new(None),
        }
    }

    // ========================================================
    // WIFI STATUS
    // ========================================================

    pub fn wifi_info(&self) -> Result<WifiInfo, String> {
        if let Ok(info) = self.wifi_info_dbus() {
            return Ok(info);
        }
        self.wifi_info_legacy()
    }

    fn wifi_info_dbus(&self) -> Result<WifiInfo, String> {
        let conn = Connection::system()
            .map_err(|e| format!("Failed to connect to system bus: {e}"))?;

        let managed = get_nm_managed_objects(&conn)?;

        let mut enabled = true;
        let mut has_internet = false;
        let root_path = OwnedObjectPath::try_from("/org/freedesktop/NetworkManager").unwrap();
        if let Some(nm_root) = managed.get(&root_path) {
            if let Some(nm_iface) = nm_root.get("org.freedesktop.NetworkManager") {
                if let Some(val) = nm_iface.get("WirelessEnabled") {
                    if let Some(b) = val_to_bool(val) {
                        enabled = b;
                    }
                }
                if let Some(val) = nm_iface.get("Connectivity") {
                    if let Some(c) = val_to_u32(val) {
                        has_internet = c == 4; // NM_CONNECTIVITY_FULL
                    }
                }
            }
        }

        // Find wireless device (DeviceType == 2)
        let mut interface = String::new();
        let mut active_ap_path: Option<OwnedObjectPath> = None;
        let mut ip4_config_path: Option<OwnedObjectPath> = None;

        for (_path, ifaces) in &managed {
            if let Some(dev) = ifaces.get("org.freedesktop.NetworkManager.Device") {
                let dev_type = dev.get("DeviceType").and_then(val_to_u32).unwrap_or(0);
                if dev_type == 2 {
                    if let Some(iface_val) = dev.get("Interface") {
                        if let Some(s) = val_to_string(iface_val) {
                            interface = s;
                        }
                    }
                    if let Some(ip4_val) = dev.get("Ip4Config") {
                        if let Some(p) = val_to_path(ip4_val) {
                            if p.as_str() != "/" {
                                ip4_config_path = Some(p);
                            }
                        }
                    }
                    if let Some(wireless) = ifaces.get("org.freedesktop.NetworkManager.Device.Wireless") {
                        if let Some(ap_val) = wireless.get("ActiveAccessPoint") {
                            if let Some(p) = val_to_path(ap_val) {
                                if p.as_str() != "/" {
                                    active_ap_path = Some(p);
                                }
                            }
                        }
                    }
                    break;
                }
            }
        }

        let mut connected = false;
        let mut ssid = String::new();
        let mut signal = 0u8;
        let mut security = String::new();
        let mut frequency_mhz = 0u32;
        let mut band = String::new();

        if let Some(ap_p) = active_ap_path {
            if let Some(ap_ifaces) = managed.get(&ap_p) {
                if let Some(ap) = ap_ifaces.get("org.freedesktop.NetworkManager.AccessPoint") {
                    connected = true;
                    ssid = ap.get("Ssid").and_then(val_to_ssid).unwrap_or_default();
                    signal = ap.get("Strength").and_then(val_to_u8).unwrap_or(0);
                    if let Some(f) = ap.get("Frequency").and_then(val_to_u32) {
                        frequency_mhz = f;
                        band = band_from_frequency(f);
                    }
                    let rsn = ap.get("RsnFlags").and_then(val_to_u32).unwrap_or(0);
                    let wpa = ap.get("WpaFlags").and_then(val_to_u32).unwrap_or(0);
                    let flags = ap.get("Flags").and_then(val_to_u32).unwrap_or(0);
                    security = security_from_flags(rsn, wpa, flags);
                }
            }
        }

        // IPv4 from IP4Config
        let mut ipv4 = String::new();
        if let Some(ip_p) = ip4_config_path {
            if let Some(ip_ifaces) = managed.get(&ip_p) {
                if let Some(ip4) = ip_ifaces.get("org.freedesktop.NetworkManager.IP4Config") {
                    if let Some(addr_data_val) = ip4.get("AddressData") {
                        if let Some(addr) = val_to_ipv4(addr_data_val) {
                            ipv4 = addr;
                        }
                    }
                }
            }
        }

        let (download_bps, upload_bps) = if interface.is_empty() {
            (0, 0)
        } else {
            self.traffic_rate(&interface)
        };

        Ok(WifiInfo {
            enabled,
            connected,
            has_internet: connected && has_internet,
            interface,
            ssid,
            signal,
            security,
            frequency_mhz,
            band,
            ipv4,
            download_bps,
            upload_bps,
        })
    }

    fn wifi_info_legacy(&self) -> Result<WifiInfo, String> {
        let enabled = run("nmcli", ["radio", "wifi"])? == "enabled";

        let interface = wifi_interface().unwrap_or_default();

        let networks = self.wifi_scan(false)?;

        let current = networks.iter().find(|n| n.connected);

        let ipv4 = if interface.is_empty() {
            String::new()
        } else {
            wifi_ipv4(&interface)
        };

        let (download_bps, upload_bps) = if interface.is_empty() {
            (0, 0)
        } else {
            self.traffic_rate(&interface)
        };

        let has_internet = current.is_some()
            && run("nmcli", ["networking", "connectivity"])
                .map(|s| s.trim() == "full")
                .unwrap_or(false);

        Ok(WifiInfo {
            enabled,

            connected: current.is_some(),
            has_internet,

            interface,

            ssid: current.map(|n| n.ssid.clone()).unwrap_or_default(),

            signal: current.map(|n| n.signal).unwrap_or(0),

            security: current.map(|n| n.security.clone()).unwrap_or_default(),

            frequency_mhz: current.map(|n| n.frequency_mhz).unwrap_or(0),

            band: current.map(|n| n.band.clone()).unwrap_or_default(),

            ipv4,

            download_bps,
            upload_bps,
        })
    }

    // ========================================================
    // WIFI SCAN
    // ========================================================

    pub fn wifi_scan(&self, force: bool) -> Result<Vec<WifiNetwork>, String> {
        if let Ok(networks) = self.wifi_scan_dbus(force) {
            return Ok(networks);
        }
        self.wifi_scan_legacy(force)
    }

    fn wifi_scan_dbus(&self, force: bool) -> Result<Vec<WifiNetwork>, String> {
        let conn = Connection::system()
            .map_err(|e| format!("Failed to connect to system bus: {e}"))?;

        let managed = get_nm_managed_objects(&conn)?;

        // Find wireless device path and active AP path
        let mut wifi_dev_path: Option<OwnedObjectPath> = None;
        let mut active_ap_path: Option<OwnedObjectPath> = None;

        for (path, ifaces) in &managed {
            if let Some(dev) = ifaces.get("org.freedesktop.NetworkManager.Device") {
                let dev_type = dev.get("DeviceType").and_then(val_to_u32).unwrap_or(0);
                if dev_type == 2 {
                    wifi_dev_path = Some(path.clone());
                    if let Some(wireless) = ifaces.get("org.freedesktop.NetworkManager.Device.Wireless") {
                        if let Some(ap_val) = wireless.get("ActiveAccessPoint") {
                            if let Some(p) = val_to_path(ap_val) {
                                if p.as_str() != "/" {
                                    active_ap_path = Some(p);
                                }
                            }
                        }
                    }
                    break;
                }
            }
        }

        if force {
            if let Some(ref dev_p) = wifi_dev_path {
                let empty_options: HashMap<&str, OwnedValue> = HashMap::new();
                let _ = conn.call_method(
                    Some("org.freedesktop.NetworkManager"),
                    dev_p,
                    Some("org.freedesktop.NetworkManager.Device.Wireless"),
                    "RequestScan",
                    &(empty_options),
                );
            }
        }

        let saved = saved_wifi_ssids_dbus(&conn, &managed);

        let mut networks = Vec::new();

        for (path, ifaces) in &managed {
            if let Some(ap) = ifaces.get("org.freedesktop.NetworkManager.AccessPoint") {
                let ssid = ap.get("Ssid").and_then(val_to_ssid).unwrap_or_default();

                if ssid.is_empty() {
                    continue;
                }

                let signal = ap.get("Strength").and_then(val_to_u8).unwrap_or(0);
                let frequency = ap.get("Frequency").and_then(val_to_u32).unwrap_or(0);

                let rsn = ap.get("RsnFlags").and_then(val_to_u32).unwrap_or(0);
                let wpa = ap.get("WpaFlags").and_then(val_to_u32).unwrap_or(0);
                let flags = ap.get("Flags").and_then(val_to_u32).unwrap_or(0);

                let security = security_from_flags(rsn, wpa, flags);
                let band = band_from_frequency(frequency);
                let known = saved.contains(&ssid);
                let connected = active_ap_path.as_ref().map(|p| p == path).unwrap_or(false);

                let network = WifiNetwork {
                    ssid: ssid.clone(),
                    signal,
                    security,
                    frequency_mhz: frequency,
                    band,
                    known,
                    connected,
                };

                if let Some(existing) = networks.iter_mut().find(|n: &&mut WifiNetwork| n.ssid == network.ssid) {
                    if network.connected || (!existing.connected && network.signal > existing.signal) {
                        *existing = network;
                    }
                } else {
                    networks.push(network);
                }
            }
        }

        networks.sort_by(|a, b| {
            if a.connected != b.connected {
                return b.connected.cmp(&a.connected);
            }
            b.signal.cmp(&a.signal)
        });

        Ok(networks)
    }

    fn wifi_scan_legacy(&self, force: bool) -> Result<Vec<WifiNetwork>, String> {
        let rescan = if force { "yes" } else { "no" };

        let output = run(
            "nmcli",
            [
                "-t",
                "--escape",
                "no",
                "-f",
                "IN-USE,SSID,SIGNAL,SECURITY,FREQ",
                "device",
                "wifi",
                "list",
                "--rescan",
                rescan,
            ],
        )?;

        let saved = saved_wifi_ssids();

        let mut networks = Vec::new();

        for line in output.lines() {
            let parts: Vec<&str> = line.split(':').collect();

            if parts.len() < 5 {
                continue;
            }

            let ssid = parts[1].trim();

            if ssid.is_empty() {
                continue;
            }

            let signal = parts[2].parse::<u8>().unwrap_or(0);

            let frequency = parts[4].parse::<u32>().unwrap_or(0);

            let network = WifiNetwork {
                ssid: ssid.to_string(),

                signal,

                security: parts[3].trim().to_string(),

                frequency_mhz: frequency,

                band: band_from_frequency(frequency),

                known: saved.contains(ssid),

                connected: parts[0].trim() == "*",
            };

            // Same SSID may appear from multiple APs.
            // Keep only strongest one.
            if let Some(existing) = networks
                .iter_mut()
                .find(|n: &&mut WifiNetwork| n.ssid == network.ssid)
            {
                if network.signal > existing.signal {
                    *existing = network;
                }
            } else {
                networks.push(network);
            }
        }

        networks.sort_by(|a, b| b.signal.cmp(&a.signal));

        Ok(networks)
    }

    // ========================================================
    // WIFI ACTIONS
    // ========================================================

    pub fn wifi_set_enabled(&self, enabled: bool) -> Result<(), String> {
        let set_dbus = || -> Result<(), String> {
            let conn = Connection::system()
                .map_err(|e| format!("Failed to connect to system bus: {e}"))?;
            let prop_val = zbus::zvariant::Value::from(enabled);
            conn.call_method(
                Some("org.freedesktop.NetworkManager"),
                "/org/freedesktop/NetworkManager",
                Some("org.freedesktop.DBus.Properties"),
                "Set",
                &("org.freedesktop.NetworkManager", "WirelessEnabled", prop_val),
            )
            .map_err(|e| format!("Failed to set WirelessEnabled: {e}"))?;
            Ok(())
        };

        if let Err(_) = set_dbus() {
            run(
                "nmcli",
                ["radio", "wifi", if enabled { "on" } else { "off" }],
            )?;
        }

        let _ = crate::state::update_state(|s| {
            s.wifi_enabled = enabled;
            if enabled {
                s.airplane_enabled = false;
            }
        });

        Ok(())
    }

    pub fn wifi_connect(&self, ssid: &str, password: Option<&str>) -> Result<(), String> {
        let pw = password.map(str::trim).filter(|p| !p.is_empty());
        let Some(secret) = pw else {
            // Open network or already-saved connection profile: no secret in argv
            if let Some(uuid) = wifi_profile_uuid(ssid) {
                if run("nmcli", ["connection", "up", "uuid", &uuid]).is_ok() {
                    return Ok(());
                }
            }
            run("nmcli", ["device", "wifi", "connect", ssid])?;
            return Ok(());
        };

        // Primary path: NetworkManager D-Bus AddAndActivateConnection (secret stays in memory/D-Bus socket, never in argv)
        if self.wifi_connect_dbus(ssid, secret).is_ok() {
            return Ok(());
        }

        // Fallback: create/update profile without secret in argv, then activate via 0600 ephemeral passwd-file
        self.wifi_connect_passwd_file(ssid, secret)
    }

    fn wifi_connect_dbus(&self, ssid: &str, password: &str) -> Result<(), String> {
        let conn = Connection::system()
            .map_err(|e| format!("Failed to connect to system bus: {e}"))?;
        let managed = get_nm_managed_objects(&conn)?;

        let mut wifi_dev_path: Option<OwnedObjectPath> = None;
        let mut best_ap: Option<(OwnedObjectPath, u8, u32, u32)> = None;

        for (path, ifaces) in &managed {
            if wifi_dev_path.is_none() {
                if let Some(dev) = ifaces.get("org.freedesktop.NetworkManager.Device") {
                    if dev.get("DeviceType").and_then(val_to_u32) == Some(2) {
                        wifi_dev_path = Some(path.clone());
                    }
                }
            }
            if let Some(ap) = ifaces.get("org.freedesktop.NetworkManager.AccessPoint") {
                let ap_ssid = ap.get("Ssid").and_then(val_to_ssid).unwrap_or_default();
                if ap_ssid == ssid {
                    let strength = ap.get("Strength").and_then(val_to_u8).unwrap_or(0);
                    let rsn = ap.get("RsnFlags").and_then(val_to_u32).unwrap_or(0);
                    let wpa = ap.get("WpaFlags").and_then(val_to_u32).unwrap_or(0);
                    if best_ap.as_ref().map(|b| strength > b.1).unwrap_or(true) {
                        best_ap = Some((path.clone(), strength, rsn, wpa));
                    }
                }
            }
        }

        let dev_path = wifi_dev_path.ok_or_else(|| "No Wi-Fi device found on D-Bus".to_string())?;
        let (ap_path, _sig, rsn, _wpa) = match best_ap {
            Some(ap) => ap,
            None => (OwnedObjectPath::try_from("/").unwrap(), 0, 0, 0),
        };

        // Remove stale saved profile for the same SSID before creating fresh credentials
        if let Some(existing_uuid) = wifi_profile_uuid(ssid) {
            let _ = run("nmcli", ["connection", "delete", "uuid", &existing_uuid]);
        }

        // NM_802_11_AP_SEC_KEY_MGMT_SAE = 0x400, NM_802_11_AP_SEC_KEY_MGMT_PSK = 0x100
        let key_mgmt = if (rsn & 0x400) != 0 && (rsn & 0x100) == 0 {
            "sae"
        } else {
            "wpa-psk"
        };

        let mut s_con: HashMap<&str, Value<'_>> = HashMap::new();
        s_con.insert("id", Value::from(ssid));
        s_con.insert("type", Value::from("802-11-wireless"));

        let mut s_wifi: HashMap<&str, Value<'_>> = HashMap::new();
        s_wifi.insert("ssid", Value::from(ssid.as_bytes().to_vec()));
        s_wifi.insert("mode", Value::from("infrastructure"));
        s_wifi.insert("security", Value::from("802-11-wireless-security"));

        let mut s_sec: HashMap<&str, Value<'_>> = HashMap::new();
        s_sec.insert("key-mgmt", Value::from(key_mgmt));
        s_sec.insert("psk", Value::from(password));

        let mut s_ip4: HashMap<&str, Value<'_>> = HashMap::new();
        s_ip4.insert("method", Value::from("auto"));

        let mut s_ip6: HashMap<&str, Value<'_>> = HashMap::new();
        s_ip6.insert("method", Value::from("auto"));

        let mut settings: HashMap<&str, HashMap<&str, Value<'_>>> = HashMap::new();
        settings.insert("connection", s_con);
        settings.insert("802-11-wireless", s_wifi);
        settings.insert("802-11-wireless-security", s_sec);
        settings.insert("ipv4", s_ip4);
        settings.insert("ipv6", s_ip6);

        conn.call_method(
            Some("org.freedesktop.NetworkManager"),
            "/org/freedesktop/NetworkManager",
            Some("org.freedesktop.NetworkManager"),
            "AddAndActivateConnection",
            &(settings, dev_path.as_ref(), ap_path.as_ref()),
        )
        .map_err(|e| format!("AddAndActivateConnection failed: {e}"))?;

        Ok(())
    }

    fn wifi_connect_passwd_file(&self, ssid: &str, password: &str) -> Result<(), String> {
        let iface = wifi_interface().ok_or_else(|| "No Wi-Fi interface found".to_string())?;
        if let Some(existing_uuid) = wifi_profile_uuid(ssid) {
            let _ = run("nmcli", ["connection", "delete", "uuid", &existing_uuid]);
        }

        run(
            "nmcli",
            [
                "connection",
                "add",
                "type",
                "wifi",
                "ifname",
                &iface,
                "con-name",
                ssid,
                "ssid",
                ssid,
                "wifi-sec.key-mgmt",
                "wpa-psk",
            ],
        )?;

        let rt_dir = crate::desktop::lock::runtime_dir();
        let pw_file = rt_dir.join(format!(".nm-psk-{}", std::process::id()));
        let mut payload = format!("802-11-wireless-security.psk:{password}\n").into_bytes();
        let write_res = crate::core::fs_utils::atomic_write_with_mode(&pw_file, &payload, 0o600);
        for b in payload.iter_mut() {
            unsafe { std::ptr::write_volatile(b, 0) };
        }
        write_res?;

        let up_res = run(
            "nmcli",
            [
                "connection",
                "up",
                "id",
                ssid,
                "passwd-file",
                &pw_file.to_string_lossy(),
            ],
        );

        let _ = crate::core::fs_utils::atomic_write_with_mode(&pw_file, &[0u8; 64], 0o600);
        let _ = fs::remove_file(&pw_file);

        up_res.map(|_| ())
    }

    pub fn hotspot_start(&self, ssid: &str, band: &str, password: &str) -> Result<(), String> {
        let clean_ssid = ssid.trim();
        if clean_ssid.is_empty() || clean_ssid.len() > 32 {
            return Err("Hotspot SSID must be 1..32 bytes".to_string());
        }
        if password.len() < 8 || password.len() > 63 {
            return Err("Hotspot WPA-PSK password must be 8..63 characters".to_string());
        }
        let norm_band = match band.trim() {
            "a" => "a",
            _ => "bg",
        };

        let _ = run("nmcli", ["connection", "delete", "id", "NexaHotspot"]);

        let conn = Connection::system()
            .map_err(|e| format!("Failed to connect to system bus: {e}"))?;
        let managed = get_nm_managed_objects(&conn)?;
        let mut wifi_dev_path: Option<OwnedObjectPath> = None;
        for (path, ifaces) in &managed {
            if let Some(dev) = ifaces.get("org.freedesktop.NetworkManager.Device") {
                if dev.get("DeviceType").and_then(val_to_u32) == Some(2) {
                    wifi_dev_path = Some(path.clone());
                    break;
                }
            }
        }
        let dev_path = wifi_dev_path.ok_or_else(|| "No Wi-Fi device found".to_string())?;
        let root_ap = OwnedObjectPath::try_from("/").unwrap();

        let mut s_con: HashMap<&str, Value<'_>> = HashMap::new();
        s_con.insert("id", Value::from("NexaHotspot"));
        s_con.insert("type", Value::from("802-11-wireless"));
        s_con.insert("autoconnect", Value::from(false));

        let mut s_wifi: HashMap<&str, Value<'_>> = HashMap::new();
        s_wifi.insert("ssid", Value::from(clean_ssid.as_bytes().to_vec()));
        s_wifi.insert("mode", Value::from("ap"));
        s_wifi.insert("band", Value::from(norm_band));
        s_wifi.insert("security", Value::from("802-11-wireless-security"));

        let mut s_sec: HashMap<&str, Value<'_>> = HashMap::new();
        s_sec.insert("key-mgmt", Value::from("wpa-psk"));
        s_sec.insert("proto", Value::from(vec!["rsn"]));
        s_sec.insert("group", Value::from(vec!["ccmp"]));
        s_sec.insert("pairwise", Value::from(vec!["ccmp"]));
        s_sec.insert("psk", Value::from(password));

        let mut s_ip4: HashMap<&str, Value<'_>> = HashMap::new();
        s_ip4.insert("method", Value::from("shared"));

        let mut s_ip6: HashMap<&str, Value<'_>> = HashMap::new();
        s_ip6.insert("method", Value::from("ignore"));

        let mut settings: HashMap<&str, HashMap<&str, Value<'_>>> = HashMap::new();
        settings.insert("connection", s_con);
        settings.insert("802-11-wireless", s_wifi);
        settings.insert("802-11-wireless-security", s_sec);
        settings.insert("ipv4", s_ip4);
        settings.insert("ipv6", s_ip6);

        conn.call_method(
            Some("org.freedesktop.NetworkManager"),
            "/org/freedesktop/NetworkManager",
            Some("org.freedesktop.NetworkManager"),
            "AddAndActivateConnection",
            &(settings, dev_path.as_ref(), root_ap.as_ref()),
        )
        .map_err(|e| format!("Hotspot activation failed: {e}"))?;

        Ok(())
    }

    pub fn hotspot_stop(&self) -> Result<(), String> {
        let _ = run("nmcli", ["connection", "down", "id", "NexaHotspot"]);
        let _ = run("nmcli", ["connection", "delete", "id", "NexaHotspot"]);
        Ok(())
    }

    pub fn wifi_disconnect(&self) -> Result<(), String> {
        let interface = wifi_interface().ok_or("No Wi-Fi interface found")?;

        run("nmcli", ["device", "disconnect", &interface])?;

        Ok(())
    }

    pub fn wifi_forget(&self, ssid: &str) -> Result<(), String> {
        let uuid = wifi_profile_uuid(ssid).ok_or("Saved Wi-Fi profile not found")?;

        run("nmcli", ["connection", "delete", "uuid", &uuid])?;

        Ok(())
    }

    pub fn wifi_refresh(&self) -> Result<Vec<WifiNetwork>, String> {
        self.wifi_scan(true)
    }

    // ========================================================
    // BLUETOOTH (delegates to hardware::bluetooth)
    // ========================================================

    pub fn bluetooth_info(&self) -> Result<BluetoothInfo, String> {
        super::bluetooth::info()
    }

    pub fn bluetooth_set_enabled(&self, enabled: bool) -> Result<(), String> {
        super::bluetooth::set_enabled(enabled)
    }

    pub fn bluetooth_scan(&self, enabled: bool) -> Result<(), String> {
        super::bluetooth::scan(enabled)
    }

    pub fn bluetooth_pair(&self, address: &str) -> Result<(), String> {
        super::bluetooth::pair(address)
    }

    pub fn bluetooth_connect(&self, address: &str) -> Result<(), String> {
        super::bluetooth::connect(address)
    }

    pub fn bluetooth_disconnect(&self, address: &str) -> Result<(), String> {
        super::bluetooth::disconnect(address)
    }

    pub fn bluetooth_forget(&self, address: &str) -> Result<(), String> {
        super::bluetooth::forget(address)
    }

    // ========================================================
    // TRAFFIC RATE
    // ========================================================

    fn traffic_rate(&self, interface: &str) -> (u64, u64) {
        let rx = read_counter(interface, "rx_bytes");

        let tx = read_counter(interface, "tx_bytes");

        let now = Instant::now();

        let mut previous = self.traffic.lock().unwrap();

        let result = if let Some(old) = previous.as_ref() {
            if old.interface == interface {
                let seconds = now.duration_since(old.at).as_secs_f64();

                if seconds > 0.0 {
                    (
                        (rx.saturating_sub(old.rx) as f64 / seconds) as u64,
                        (tx.saturating_sub(old.tx) as f64 / seconds) as u64,
                    )
                } else {
                    (0, 0)
                }
            } else {
                (0, 0)
            }
        } else {
            (0, 0)
        };

        *previous = Some(TrafficSample {
            interface: interface.to_string(),

            rx,
            tx,
            at: now,
        });

        result
    }
}

#[derive(Debug, Serialize)]
pub struct EthernetInfo {
    pub connected: bool,
    pub plugged: bool,
    pub interface: String,
    pub name: String,
    pub ip: String,
    pub speed: String,
}

pub fn ethernet_info() -> Result<EthernetInfo, String> {
    let out = Command::new("nmcli")
        .args(["-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "dev"])
        .output()
        .map_err(|e| format!("failed to run nmcli: {e}"))?;
    if !out.status.success() {
        return Ok(EthernetInfo {
            connected: false,
            plugged: false,
            interface: String::new(),
            name: "Wired".to_string(),
            ip: String::new(),
            speed: String::new(),
        });
    }
    let stdout = String::from_utf8_lossy(&out.stdout);
    let Some(line) = stdout.lines().find(|l| l.contains(":ethernet:")) else {
        return Ok(EthernetInfo {
            connected: false,
            plugged: false,
            interface: String::new(),
            name: "Wired".to_string(),
            ip: String::new(),
            speed: String::new(),
        });
    };
    let mut parts = line.splitn(4, ":");
    let dev = parts.next().unwrap_or("").to_string();
    let _typ = parts.next();
    let st = parts.next().unwrap_or("");
    let conn = parts.next().unwrap_or("").trim();
    let connected = st.starts_with("connected");
    let carrier = std::fs::read_to_string(format!("/sys/class/net/{dev}/carrier"))
        .unwrap_or_default();
    let plugged = connected || carrier.trim() == "1";
    let speed_raw = std::fs::read_to_string(format!("/sys/class/net/{dev}/speed"))
        .unwrap_or_default();
    let speed = match speed_raw.trim().parse::<i64>() {
        Ok(spd) if spd >= 1000 => format!("{} Gbps", spd as f64 / 1000.0),
        Ok(spd) if spd > 0 => format!("{spd} Mbps"),
        _ => "—".to_string(),
    };
    let ip_out = Command::new("ip")
        .args(["-4", "-o", "addr", "show", "dev", &dev])
        .output()
        .ok();
    let ip = ip_out
        .and_then(|o| {
            String::from_utf8_lossy(&o.stdout)
                .lines()
                .next()
                .and_then(|l| l.split_whitespace().nth(3))
                .and_then(|cidr| cidr.split("/").next())
                .map(|s| s.to_string())
        })
        .unwrap_or_else(|| "—".to_string());
    Ok(EthernetInfo {
        connected,
        plugged,
        interface: dev,
        name: if conn.is_empty() { "Wired".to_string() } else { conn.to_string() },
        ip,
        speed,
    })
}

pub fn run_watch() -> Result<(), String> {
    let service = NetworkService::new();
    let mut prev_wifi_enabled = true;
    let mut prev_wifi_connected = false;
    let mut prev_bt_connected_addrs: HashSet<String> = HashSet::new();

    if let Ok(wifi) = service.wifi_info() {
        prev_wifi_enabled = wifi.enabled;
        prev_wifi_connected = wifi.connected;
    }
    if let Ok(bt) = service.bluetooth_info() {
        prev_bt_connected_addrs = bt
            .devices
            .iter()
            .filter(|d| d.connected)
            .map(|d| d.address.clone())
            .collect();
    }

    loop {
        thread::sleep(Duration::from_millis(3500));
        let wifi = service.wifi_info().ok();
        let bt = service.bluetooth_info().ok();

        // 1. Wi-Fi changes
        if let Some(ref w) = wifi {
            if w.enabled != prev_wifi_enabled {
                if !w.enabled {
                    let _ = crate::desktop::island::trigger_wifi_osd("Wi-Fi", 0, false);
                } else if !w.connected {
                    let _ = crate::desktop::island::trigger_wifi_osd("Wi-Fi", 0, true);
                }
                prev_wifi_enabled = w.enabled;
            }

            if w.connected != prev_wifi_connected {
                if w.connected && !w.ssid.is_empty() {
                    let _ = crate::desktop::island::trigger_wifi_osd(
                        &w.ssid,
                        w.signal as u32,
                        w.has_internet,
                    );
                }
                prev_wifi_connected = w.connected;
            }
        }

        // 2. Bluetooth changes
        if let Some(ref b) = bt {
            for dev in &b.devices {
                if dev.connected && !prev_bt_connected_addrs.contains(&dev.address) {
                    let _ = crate::desktop::island::trigger_bluetooth_osd(&dev.name, &dev.device_type);
                    let addr_clone = dev.address.clone();
                    std::thread::spawn(move || {
                        static ROLE_BOUNCE_COOLDOWN: std::sync::OnceLock<
                            std::sync::Mutex<std::collections::HashMap<String, Instant>>,
                        > = std::sync::OnceLock::new();

                        // If an A2DP speaker auto-connected incoming and left `hci0` in SLAVE role,
                        // bounce it once into an outgoing host-initiated MASTER connection.
                        if crate::hardware::bluetooth::is_acl_slave(&addr_clone)
                            && crate::hardware::bluetooth::device_supports_a2dp_sink(&addr_clone)
                        {
                            let allow_bounce = {
                                let map = ROLE_BOUNCE_COOLDOWN
                                    .get_or_init(|| std::sync::Mutex::new(std::collections::HashMap::new()));
                                if let Ok(mut guard) = map.lock() {
                                    let norm = addr_clone.to_uppercase();
                                    let ok = guard
                                        .get(&norm)
                                        .map(|t| t.elapsed() > Duration::from_secs(25))
                                        .unwrap_or(true);
                                    if ok {
                                        guard.insert(norm, Instant::now());
                                    }
                                    ok
                                } else {
                                    false
                                }
                            };
                            if allow_bounce {
                                let _ = crate::hardware::bluetooth::connect(&addr_clone);
                                return;
                            }
                        }

                        // Otherwise wait for WirePlumber to finish opening A2DP before reconciling codec
                        std::thread::sleep(Duration::from_millis(2500));
                        let _ = crate::hardware::bt_audio::apply_device_codec(&addr_clone);
                    });
                }
            }

            let curr_connected: HashSet<String> = b
                .devices
                .iter()
                .filter(|d| d.connected)
                .map(|d| d.address.clone())
                .collect();

            prev_bt_connected_addrs = curr_connected;
        }

        // Update settings-state.json atomically
        let _ = crate::state::update_state(|s| {
            if let Some(ref w) = wifi {
                s.wifi_enabled = w.enabled;
                s.wifi_connected = w.connected;
                s.wifi_ssid = w.ssid.clone();
                s.wifi_signal = w.signal;
                s.wifi_has_internet = w.has_internet;
            }
            if let Some(ref b) = bt {
                s.bluetooth_enabled = b.enabled;
                let connected_dev = b.devices.iter().find(|d| d.connected);
                s.bluetooth_connected = connected_dev.is_some();
                s.bluetooth_device_name = connected_dev
                    .map(|d| d.name.clone())
                    .unwrap_or_default();
                s.bluetooth_device_type = connected_dev
                    .map(|d| d.device_type.clone())
                    .unwrap_or_default();
                s.bluetooth_device_battery = connected_dev
                    .and_then(|d| d.battery_percentage)
                    .map(|b| b as i32)
                    .unwrap_or(-1);
            }
        });
    }
}

// ============================================================
// NETWORKMANAGER HELPERS
// ============================================================

fn wifi_interface() -> Option<String> {
    let output = run(
        "nmcli",
        [
            "-t",
            "--escape",
            "no",
            "-f",
            "DEVICE,TYPE",
            "device",
            "status",
        ],
    )
    .ok()?;

    output.lines().find_map(|line| {
        let mut parts = line.split(':');
        let device = parts.next()?;
        let kind = parts.next()?;

        if kind == "wifi" {
            Some(device.to_string())
        } else {
            None
        }
    })
}

fn wifi_ipv4(interface: &str) -> String {
    let output =
        run("nmcli", ["-g", "IP4.ADDRESS", "device", "show", interface]).unwrap_or_default();

    output
        .lines()
        .next()
        .unwrap_or("")
        .split('/')
        .next()
        .unwrap_or("")
        .to_string()
}

fn saved_wifi_ssids() -> HashSet<String> {
    let output = run(
        "nmcli",
        [
            "-t",
            "--escape",
            "no",
            "-f",
            "UUID,TYPE",
            "connection",
            "show",
        ],
    )
    .unwrap_or_default();

    let mut saved = HashSet::new();

    for line in output.lines() {
        let mut parts = line.split(':');

        let Some(uuid) = parts.next() else {
            continue;
        };

        let Some(kind) = parts.next() else {
            continue;
        };

        if kind != "802-11-wireless" && kind != "wifi" {
            continue;
        }

        let ssid = run(
            "nmcli",
            [
                "-g",
                "802-11-wireless.ssid",
                "connection",
                "show",
                "uuid",
                uuid,
            ],
        )
        .unwrap_or_default();

        if !ssid.is_empty() {
            saved.insert(ssid);
        }
    }

    saved
}

fn wifi_profile_uuid(ssid: &str) -> Option<String> {
    let output = run(
        "nmcli",
        [
            "-t",
            "--escape",
            "no",
            "-f",
            "UUID,TYPE",
            "connection",
            "show",
        ],
    )
    .ok()?;

    for line in output.lines() {
        let mut parts = line.split(':');

        let uuid = parts.next()?;
        let kind = parts.next()?;

        if kind != "802-11-wireless" && kind != "wifi" {
            continue;
        }

        let profile_ssid = run(
            "nmcli",
            [
                "-g",
                "802-11-wireless.ssid",
                "connection",
                "show",
                "uuid",
                uuid,
            ],
        )
        .unwrap_or_default();

        if profile_ssid == ssid {
            return Some(uuid.to_string());
        }
    }

    None
}

fn security_from_flags(rsn_flags: u32, wpa_flags: u32, flags: u32) -> String {
    if rsn_flags != 0 && wpa_flags != 0 {
        "WPA1 WPA2".to_string()
    } else if rsn_flags != 0 {
        "WPA2".to_string()
    } else if wpa_flags != 0 {
        "WPA1".to_string()
    } else if (flags & 0x1) != 0 {
        "WEP".to_string()
    } else {
        "--".to_string()
    }
}

fn get_nm_managed_objects(conn: &Connection) -> Result<ManagedObjects, String> {
    let reply = conn
        .call_method(
            Some("org.freedesktop.NetworkManager"),
            "/org/freedesktop",
            Some("org.freedesktop.DBus.ObjectManager"),
            "GetManagedObjects",
            &(),
        )
        .map_err(|e| format!("NM GetManagedObjects failed: {e}"))?;

    reply
        .body()
        .deserialize()
        .map_err(|e| format!("Failed to parse NM managed objects: {e}"))
}

fn saved_wifi_ssids_dbus(conn: &Connection, managed: &ManagedObjects) -> HashSet<String> {
    let mut saved = HashSet::new();

    for (path, ifaces) in managed {
        if ifaces.contains_key("org.freedesktop.NetworkManager.Settings.Connection") {
            if let Ok(reply) = conn.call_method(
                Some("org.freedesktop.NetworkManager"),
                path,
                Some("org.freedesktop.NetworkManager.Settings.Connection"),
                "GetSettings",
                &(),
            ) {
                type ConnSettings = HashMap<String, HashMap<String, OwnedValue>>;
                if let Ok(settings) = reply.body().deserialize::<ConnSettings>() {
                    if let Some(wireless) = settings.get("802-11-wireless") {
                        if let Some(ssid) = wireless.get("ssid").and_then(val_to_ssid) {
                            if !ssid.is_empty() {
                                saved.insert(ssid);
                            }
                        }
                    }
                }
            }
        }
    }

    if saved.is_empty() {
        return saved_wifi_ssids();
    }

    saved
}

// ============================================================
// BAND
// ============================================================

fn band_from_frequency(frequency: u32) -> String {
    match frequency {
        5925.. => "6 GHz",
        4900..=5924 => "5 GHz",
        2300..=2499 => "2.4 GHz",
        _ => "Unknown",
    }
    .to_string()
}

// ============================================================
// KERNEL TRAFFIC COUNTERS
// ============================================================

fn read_counter(interface: &str, counter: &str) -> u64 {
    fs::read_to_string(format!("/sys/class/net/{interface}/statistics/{counter}"))
        .ok()
        .and_then(|value| value.trim().parse().ok())
        .unwrap_or(0)
}

// ============================================================
// COMMAND
// ============================================================

fn run<I, S>(program: &str, args: I) -> Result<String, String>
where
    I: IntoIterator<Item = S>,
    S: AsRef<OsStr>,
{
    let output = Command::new(program)
        .args(args)
        .output()
        .map_err(|error| format!("{program}: {error}"))?;

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();

        let stdout = String::from_utf8_lossy(&output.stdout).trim().to_string();

        return Err(if !stderr.is_empty() {
            stderr
        } else if !stdout.is_empty() {
            stdout
        } else {
            format!("{program} exited with {}", output.status)
        });
    }

    Ok(String::from_utf8_lossy(&output.stdout).trim().to_string())
}
