pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    // Central state properties synced from nexad
    property int volume: 80
    property bool muted: false
    property int inputVolume: 100
    property bool inputMuted: false
    property int brightness: 100
    property bool bluetoothEnabled: false
    property bool wifiEnabled: true
    property bool airplaneEnabled: false
    property bool nightlightEnabled: false
    property string nightlightMode: "manual"
    property int nightlightTemperature: 5000
    property string screenFilter: "off"
    property bool dnd: false
    property int batteryPercentage: 100
    property bool batteryCharging: false
    property bool onBattery: false
    property real batteryWatts: 0.0
    property real batteryHealth: 100
    property int batteryTimeToFull: 0
    property int batteryTimeToEmpty: 0
    property bool wifiConnected: false
    property string wifiSsid: ""
    property int wifiSignal: 0
    property bool wifiHasInternet: true
    property bool bluetoothConnected: false
    property string bluetoothDeviceName: ""
    property string bluetoothDeviceType: ""
    property int bluetoothDeviceBattery: -1
    property string powerSaverMode: "auto"
    property bool powerSaverActive: false
    property string powerProfile: "balanced"
    property bool dynamicOpticsReduction: true
    property real cpuUsage: 0.0
    property real ramUsage: 0.0
    property real timestamp: 0

    readonly property string statePath: Quickshell.env("HOME") + "/.config/nexa/config/settings-state.json"
    readonly property string historyPath: Quickshell.env("HOME") + "/.cache/nexa/system-history.json"
    readonly property string nexadPath: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    FileView {
        id: telemetryFile
        path: root.historyPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (d && d.current) {
                    if (d.current.cpu_pct !== undefined) root.cpuUsage = Number(d.current.cpu_pct) || 0;
                    if (d.current.ram_pct !== undefined) root.ramUsage = Number(d.current.ram_pct) || 0;
                }
            } catch (_) {}
        }
    }

    // Watcher for atomic file updates
    FileView {
        id: stateFile
        path: root.statePath
        watchChanges: true

        onFileChanged: {
            stateFile.reload()
        }

        onLoaded: {
            root.parseState(stateFile.text())
        }
    }

    // Atomic inotify updates via FileView watchChanges (zero polling overhead)

    function parseState(raw) {
        if (!raw || raw.trim().length === 0) return
        try {
            const data = JSON.parse(raw)
            if (data.timestamp !== undefined && data.timestamp !== root.timestamp) {
                root.timestamp = data.timestamp
                root.volume = data.volume ?? root.volume
                root.muted = data.muted ?? root.muted
                root.inputVolume = data.input_volume ?? root.inputVolume
                root.inputMuted = data.input_muted ?? root.inputMuted
                root.brightness = data.brightness ?? root.brightness
                root.bluetoothEnabled = data.bluetooth_enabled ?? root.bluetoothEnabled
                root.wifiEnabled = data.wifi_enabled ?? root.wifiEnabled
                root.airplaneEnabled = data.airplane_enabled ?? root.airplaneEnabled
                root.nightlightEnabled = data.nightlight_enabled ?? root.nightlightEnabled
                root.nightlightMode = data.nightlight_mode ?? root.nightlightMode
                root.nightlightTemperature = data.nightlight_temperature ?? root.nightlightTemperature
                root.screenFilter = data.screen_filter ?? root.screenFilter
                root.dnd = data.dnd ?? root.dnd
                root.batteryPercentage = data.battery_percentage ?? root.batteryPercentage
                root.batteryCharging = data.battery_charging ?? root.batteryCharging
                root.onBattery = data.on_battery ?? root.onBattery
                root.batteryWatts = data.battery_power_watts ?? root.batteryWatts
                root.batteryHealth = data.battery_health_percentage ?? root.batteryHealth
                root.batteryTimeToFull = data.battery_time_to_full ?? root.batteryTimeToFull
                root.batteryTimeToEmpty = data.battery_time_to_empty ?? root.batteryTimeToEmpty
                root.wifiConnected = data.wifi_connected ?? root.wifiConnected
                root.wifiSsid = data.wifi_ssid ?? root.wifiSsid
                root.wifiSignal = data.wifi_signal ?? root.wifiSignal
                root.wifiHasInternet = data.wifi_has_internet ?? root.wifiHasInternet
                root.bluetoothConnected = data.bluetooth_connected ?? root.bluetoothConnected
                root.bluetoothDeviceName = data.bluetooth_device_name ?? root.bluetoothDeviceName
                root.bluetoothDeviceType = data.bluetooth_device_type ?? root.bluetoothDeviceType
                root.bluetoothDeviceBattery = data.bluetooth_device_battery ?? root.bluetoothDeviceBattery
                root.powerSaverMode = data.power_saver_mode ?? root.powerSaverMode
                root.powerSaverActive = data.power_saver_active ?? root.powerSaverActive
                root.powerProfile = data.power_profile ?? root.powerProfile
                root.dynamicOpticsReduction = data.dynamic_optics_reduction ?? root.dynamicOpticsReduction
            }
        } catch (e) {
            // Ignore partial/in-flight reads safely without throwing errors
        }
    }

    // Process to request a full hardware sync from nexad
    Process {
        id: syncProcess
        command: [root.nexadPath, "state", "sync"]
        running: false

        stdout: SplitParser {
            onRead: data => {
                root.parseState(data)
            }
        }
    }

    function sync() {
        if (!syncProcess.running) {
            syncProcess.running = true
        }
    }

    Component.onCompleted: {
        sync()
    }
}
