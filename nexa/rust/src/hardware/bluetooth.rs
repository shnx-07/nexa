use serde::Serialize;
use std::{
    collections::HashMap,
    ffi::OsStr,
    process::Command,
    thread,
    time::{Duration, Instant},
};
use zbus::{
    blocking::Connection,
    zvariant::{OwnedObjectPath, OwnedValue},
};

#[derive(Debug, Clone, Serialize)]
pub struct BluetoothInfo {
    pub enabled: bool,
    pub devices: Vec<BluetoothDevice>,
}

#[derive(Debug, Clone, Serialize)]
pub struct BluetoothDevice {
    pub address: String,
    pub name: String,
    pub device_type: String,

    pub paired: bool,
    pub connected: bool,
    pub trusted: bool,
    pub battery_percentage: Option<u8>,
}

pub struct BluetoothAudioSink {
    pub id: String,
    pub name: String,
}

pub fn info() -> Result<BluetoothInfo, String> {
    if let Ok(info) = get_bluetooth_info_dbus() {
        return Ok(info);
    }

    info_legacy()
}

fn info_legacy() -> Result<BluetoothInfo, String> {
    let show = run("bluetoothctl", ["show"])?;

    let enabled = show
        .lines()
        .any(|line| line.trim().eq_ignore_ascii_case("Powered: yes"));

    let output = run("bluetoothctl", ["devices"]).unwrap_or_default();

    let mut devices = Vec::new();

    for line in output.lines() {
        let trimmed = line.trim();

        let Some(rest) = trimmed.strip_prefix("Device ") else {
            continue;
        };

        let mut parts = rest.splitn(2, ' ');

        let Some(address) = parts.next() else {
            continue;
        };

        let fallback_name = parts.next().unwrap_or(address).trim();

        let info = run("bluetoothctl", ["info", address]).unwrap_or_default();

        let name = info
            .lines()
            .find_map(|l| l.trim().strip_prefix("Name:"))
            .map(|n| n.trim().to_string())
            .filter(|n| !n.is_empty())
            .unwrap_or_else(|| fallback_name.to_string());

        let device_type = info
            .lines()
            .find_map(|l| l.trim().strip_prefix("Icon:"))
            .map(|i| i.trim().to_string())
            .filter(|i| !i.is_empty())
            .unwrap_or_else(|| "device".to_string());

        let paired = info.lines().any(|l| l.trim() == "Paired: yes");
        let connected = info.lines().any(|l| l.trim() == "Connected: yes");
        let trusted = info.lines().any(|l| l.trim() == "Trusted: yes");

        let battery_percentage = info
            .lines()
            .find_map(|l| l.trim().strip_prefix("Battery Percentage:"))
            .and_then(|rest| {
                if let Some(start) = rest.find('(') {
                    if let Some(end) = rest[start + 1..].find(')') {
                        return rest[start + 1..start + 1 + end].trim().parse::<u8>().ok();
                    }
                }
                rest.trim().parse::<u8>().ok()
            });

        devices.push(BluetoothDevice {
            address: address.to_string(),
            name,
            device_type,
            paired,
            connected,
            trusted,
            battery_percentage,
        });
    }

    devices.sort_by(|a, b| {
        let rank_a = device_rank(a);
        let rank_b = device_rank(b);
        rank_a
            .cmp(&rank_b)
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });

    Ok(BluetoothInfo { enabled, devices })
}

pub fn set_enabled(enabled: bool) -> Result<(), String> {
    if enabled {
        let _ = run("rfkill", ["unblock", "bluetooth"]);
        let _ = run("bluetoothctl", ["power", "on"]);
    } else {
        let _ = run("rfkill", ["block", "bluetooth"]);
        let _ = run("bluetoothctl", ["power", "off"]);
    }

    let _ = crate::core::state::update_state(|s| {
        s.bluetooth_enabled = enabled;
    });

    Ok(())
}

pub fn scan(enabled: bool) -> Result<(), String> {
    if enabled {
        run("bluetoothctl", ["--timeout", "12", "scan", "on"])?;
    } else {
        let _ = std::process::Command::new("pkill")
            .args(["-TERM", "-f", "bluetoothctl --timeout 12 scan on"])
            .status();
        let _ = run("bluetoothctl", ["scan", "off"]);
    }
    Ok(())
}

fn is_nonfatal_bt_connect_error(error: &str) -> bool {
    let lower = error.to_lowercase();
    lower.contains("already")
        || lower.contains("in progress")
        || lower.contains("inprogress")
        || lower.contains("in use")
}

pub fn device_supports_a2dp_sink(address: &str) -> bool {
    run("bluetoothctl", ["info", address])
        .map(|info| info.to_lowercase().contains("0000110b-"))
        .unwrap_or(false)
}

/// Checks via unprivileged `HCIGETCONNLIST` ioctl whether `address` currently has
/// an active BR/EDR ACL connection where the local adapter (`hci0`) is in SLAVE
/// (Peripheral) role (`(link_mode & HCI_LM_MASTER) == 0`).
/// Realtek USB controllers (e.g. RTL8822CU `0bda:c123`) drop A2DP TX packet
/// completion reports (`Missing completion reports for packet`) when acting as Slave.
pub fn is_acl_slave(address: &str) -> bool {
    const AF_BLUETOOTH: libc::c_int = 31;
    const BTPROTO_HCI: libc::c_int = 1;
    const HCIGETCONNLIST: libc::c_ulong = 0x8004_48d4;
    const ACL_LINK: u8 = 1;
    const HCI_LM_MASTER: u32 = 0x0001;

    let mut target_rev = [0u8; 6];
    let parts: Vec<&str> = address.trim().split(':').collect();
    if parts.len() != 6 {
        return false;
    }
    for (i, part) in parts.iter().enumerate() {
        match u8::from_str_radix(part, 16) {
            Ok(b) => target_rev[5 - i] = b,
            Err(_) => return false,
        }
    }

    #[repr(C)]
    #[derive(Copy, Clone, Default)]
    struct HciConnInfo {
        handle: u16,
        bdaddr: [u8; 6],
        link_type: u8,
        out: u8,
        state: u16,
        link_mode: u32,
    }

    #[repr(C)]
    struct HciConnListReq {
        dev_id: u16,
        conn_num: u16,
        conn_info: [HciConnInfo; 16],
    }

    unsafe {
        let fd = libc::socket(AF_BLUETOOTH, libc::SOCK_RAW | libc::SOCK_CLOEXEC, BTPROTO_HCI);
        if fd < 0 {
            return false;
        }
        let mut req = HciConnListReq {
            dev_id: 0,
            conn_num: 16,
            conn_info: [HciConnInfo::default(); 16],
        };
        let rc = libc::ioctl(fd, HCIGETCONNLIST, &mut req as *mut HciConnListReq);
        libc::close(fd);
        if rc < 0 {
            return false;
        }
        let count = (req.conn_num as usize).min(16);
        for info in &req.conn_info[..count] {
            if info.link_type == ACL_LINK && info.bdaddr == target_rev {
                return (info.link_mode & HCI_LM_MASTER) == 0;
            }
        }
    }
    false
}

pub fn pair(address: &str) -> Result<(), String> {
    run("bluetoothctl", ["pair", address])?;
    let _ = run("bluetoothctl", ["trust", address]);
    connect(address)
}

fn wait_for_disconnected(address: &str, timeout: Duration) {
    let deadline = Instant::now() + timeout;
    while Instant::now() < deadline {
        let connected = run("bluetoothctl", ["info", address])
            .map(|info| info.lines().any(|l| l.trim() == "Connected: yes"))
            .unwrap_or(false);
        if !connected {
            return;
        }
        thread::sleep(Duration::from_millis(200));
    }
}

pub fn connect(address: &str) -> Result<(), String> {
    let _ = run("bluetoothctl", ["trust", address]);

    // If the speaker initiated an incoming connection and forced our adapter into
    // SLAVE role, disconnect cleanly and wait for its AVDTP SEP to release before
    // reconnecting outgoing from the host so `hci0` becomes MASTER.
    let mut bounced_from_slave = false;
    if is_acl_slave(address) {
        bounced_from_slave = true;
        let _ = run("bluetoothctl", ["disconnect", address]);
        wait_for_disconnected(address, Duration::from_secs(4));
        thread::sleep(Duration::from_millis(1200));
    }

    match run("bluetoothctl", ["connect", address]) {
        Ok(_) => {}
        Err(error) if is_nonfatal_bt_connect_error(&error) => {}
        Err(error) => {
            if bounced_from_slave {
                thread::sleep(Duration::from_millis(1500));
                match run("bluetoothctl", ["connect", address]) {
                    Ok(_) => {}
                    Err(err2) if is_nonfatal_bt_connect_error(&err2) => {}
                    Err(err2) => return Err(err2),
                }
            } else {
                return Err(error);
            }
        }
    }

    if !device_supports_a2dp_sink(address) {
        return Ok(());
    }

    let mut sink = wait_for_sink(address, Duration::from_secs(5));

    // Only poke the A2DP Sink UUID / profile recovery if PipeWire did not create a sink on its own.
    if sink.is_none() {
        let _ = run(
            "bluetoothctl",
            ["connect", address, "0000110b-0000-1000-8000-00805f9b34fb"],
        );
        sink = wait_for_sink(address, Duration::from_secs(3));
    }

    // Always renegotiate AVDTP once after A2DP card creation so devices that race
    // AVDTP on connect (leaving `sep1` in Bad State 49) get a clean transport immediately.
    thread::sleep(Duration::from_millis(500));
    if crate::hardware::bt_audio::recover_a2dp_profile(address).is_ok() {
        thread::sleep(Duration::from_millis(450));
        sink = wait_for_sink(address, Duration::from_secs(4));
    }

    let sink = sink.ok_or_else(|| {
        format!("Bluetooth connected but no PipeWire A2DP sink appeared for {address}")
    })?;

    if let Err(error) = run("pactl", ["set-default-sink", &sink.name]) {
        run("wpctl", ["set-default", &sink.id]).map_err(|_| {
            format!("Bluetooth audio connected, but failed to set default sink: {error}")
        })?;
    }

    move_existing_audio_streams(&sink.name);

    let _ = crate::hardware::bt_audio::apply_device_codec(address);

    Ok(())
}

pub fn disconnect(address: &str) -> Result<(), String> {
    run("bluetoothctl", ["disconnect", address])?;
    Ok(())
}

pub fn forget(address: &str) -> Result<(), String> {
    run("bluetoothctl", ["remove", address])?;
    Ok(())
}

pub fn get_bluetooth_info_dbus() -> Result<BluetoothInfo, String> {
    let connection = Connection::system()
        .map_err(|e| format!("Failed to connect to system bus: {e}"))?;

    let reply = connection
        .call_method(
            Some("org.bluez"),
            "/",
            Some("org.freedesktop.DBus.ObjectManager"),
            "GetManagedObjects",
            &(),
        )
        .map_err(|e| format!("GetManagedObjects failed: {e}"))?;

    type ManagedObjects = HashMap<OwnedObjectPath, HashMap<String, HashMap<String, OwnedValue>>>;
    let managed: ManagedObjects = reply
        .body()
        .deserialize()
        .map_err(|e| format!("Failed to parse BlueZ objects: {e}"))?;

    let mut enabled = false;
    let mut devices = Vec::new();

    for (_path, interfaces) in managed {
        if let Some(adapter) = interfaces.get("org.bluez.Adapter1") {
            if let Some(powered_val) = adapter.get("Powered") {
                if let Ok(powered) = <bool>::try_from(powered_val) {
                    if powered {
                        enabled = true;
                    }
                }
            }
        }

        if let Some(device) = interfaces.get("org.bluez.Device1") {
            let address = device
                .get("Address")
                .and_then(|v| <&str>::try_from(v).ok())
                .unwrap_or_default()
                .to_string();

            if address.is_empty() {
                continue;
            }

            let name = device
                .get("Name")
                .or_else(|| device.get("Alias"))
                .and_then(|v| <&str>::try_from(v).ok())
                .unwrap_or("Unknown")
                .to_string();

            let device_type = device
                .get("Icon")
                .and_then(|v| <&str>::try_from(v).ok())
                .unwrap_or("device")
                .to_string();

            let paired = device
                .get("Paired")
                .and_then(|v| <bool>::try_from(v).ok())
                .unwrap_or(false);

            let connected = device
                .get("Connected")
                .and_then(|v| <bool>::try_from(v).ok())
                .unwrap_or(false);

            let trusted = device
                .get("Trusted")
                .and_then(|v| <bool>::try_from(v).ok())
                .unwrap_or(false);

            let battery_percentage = interfaces
                .get("org.bluez.Battery1")
                .and_then(|b| b.get("Percentage"))
                .and_then(|v| <u8>::try_from(v).ok());

            devices.push(BluetoothDevice {
                address,
                name,
                device_type,
                paired,
                connected,
                trusted,
                battery_percentage,
            });
        }
    }

    devices.sort_by(|a, b| {
        let rank_a = device_rank(a);
        let rank_b = device_rank(b);
        rank_a
            .cmp(&rank_b)
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });

    Ok(BluetoothInfo { enabled, devices })
}

fn device_rank(device: &BluetoothDevice) -> u8 {
    if device.connected {
        return 0;
    }

    if device.paired {
        return 1;
    }

    2
}

pub fn wait_for_sink(address: &str, timeout: Duration) -> Option<BluetoothAudioSink> {
    let started = Instant::now();

    while started.elapsed() < timeout {
        if let Some(sink) = find_sink(address) {
            return Some(sink);
        }

        thread::sleep(Duration::from_millis(250));
    }

    None
}

pub fn find_sink(address: &str) -> Option<BluetoothAudioSink> {
    let mac = address.replace(':', "_").to_uppercase();
    let needle = format!("BLUEZ_OUTPUT.{mac}");

    if let Ok(output) = run("pactl", ["list", "short", "sinks"]) {
        for line in output.lines() {
            let mut parts = line.split_whitespace();
            let Some(id) = parts.next() else { continue };
            let Some(name) = parts.next() else { continue };
            if name.to_uppercase().contains(&needle) {
                return Some(BluetoothAudioSink {
                    id: id.to_string(),
                    name: name.to_string(),
                });
            }
        }
    }

    None
}

pub fn move_existing_audio_streams(sink_name: &str) {
    let output = match run("pactl", ["list", "short", "sink-inputs"]) {
        Ok(output) => output,
        Err(_) => return,
    };

    for line in output.lines() {
        let Some(id) = line.split_whitespace().next() else {
            continue;
        };

        let _ = run("pactl", ["move-sink-input", id, sink_name]);
    }
}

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
