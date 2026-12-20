# NEXA

NEXA is a high-performance, modular Wayland desktop environment engineered around **Quickshell (Qt6 / QML)**, **Hyprland (Lua configuration)**, and a unified **Rust backend & JSON-RPC daemon (`nexad`)**.

> **Core Philosophy:** Keep UI surfaces reactive and demand-loaded in QML (`NewNexaUI`), run system orchestration and IPC in zero-fork native Rust (`nexad`), and configure the compositor cleanly in hot-reloadable Lua (`~/.config/hypr/hyprland.lua`).

---

## 📸 Showcase

<div align="center">

### Dynamic Island & Quick Management Control Center
*Fluid spring-animated notch hub with multi-page navigation, hardware toggles, per-app PipeWire mixer, and live system telemetry.*

<img src="assets/control_center.png" alt="NEXA Control Center & Quick Settings" width="100%" />

<br/><br/>

| **3D Wallpaper Carousel & Theme Engine** | **Dynamic Island Clock, Focus & Stopwatch** |
| :---: | :---: |
| <img src="assets/wallpaper_picker.png" alt="Wallpaper Picker" width="100%" /><br/>*Hardware-accelerated carousel with Image, GIF & Video filters, hue sorting, and slideshow daemon* | <img src="assets/dynamic_island_clock.png" alt="Dynamic Island Clock" width="100%" /><br/>*Interactive calendar, focus timer, and persistent context pill* |

<br/>

| **Application Launcher & Raycast-Grade Omnibar** | **NewNexaUI Optics, Shaders & HyprGlass** |
| :---: | :---: |
| <img src="assets/app_launcher.png" alt="App Launcher" width="100%" /><br/>*Zero-fork socket RPC search, frecency ranking, inline math/unit/color omnibar & window switcher* | <img src="assets/theme_customizer.png" alt="Theme Customizer & Liquid Glass" width="100%" /><br/>*85+ presets, Matugen Material You extraction, GLSL shader substrates, and 10 HyprGlass optical presets* |

<br/>

### Interactive Workspace Manager & Exposé
*Visual workspace overview with live Wayland window geometry, scratchpad docks, and zero-fork Hyprland socket streaming.*

<img src="assets/workspace_manager.png" alt="NEXA Workspace Manager" width="100%" />

</div>

---

## 🏗️ Architecture Overview

NEXA is split into three tightly integrated layers:

1. **`nexad` (Unified Rust Daemon & CLI — `~/.config/nexa/rust`):**
   * **Persistent Unix Domain Socket RPC (`$XDG_RUNTIME_DIR/nexa/nexad.sock`):** Serves zero-fork JSON-RPC requests and pub/sub broadcasts to Quickshell (`Services.NexaDaemon`) for sub-millisecond search, clipboard, audio, brightness, display, network, and power actions.
   * **Staged Boot Orchestrator (`nexad hypr autostart run`):** Manages Polkit, `hyprpm` plugins, `quickshell`, wallpaper restoration, `playerctld`, credential-guarded clipboard watchers, and native background watchers.
   * **Native Wayland & Hardware Engines:** Direct Wayland `ext-idle-notify-v1` idle client (replaces `hypridle`), native multi-monitor topology & hotplug `display` daemon, PAM authentication (`pam`), D-Bus notification daemon (`zbus`), and direct Hyprland Socket1/Socket2 IPC.
2. **Quickshell UI & `NewNexaUI` Design System (`~/.config/nexa/quickshell`):**
   * **Demand-Loaded Memory Management:** Heavy panels (`WallpaperView`, `SettingsWindow`, `ControlsWindow`, `Clipboard`, `WorkspaceManager`) lazy-load on first open and automatically reclaim RAM after 90s idle closed (saving ~350MB+ idle RAM).
   * **`NewNexaUI` Token & Optics Engine:** Unified typography, motion spring physics (`NexaMotion`), 4-stop OLED convexity micro-gradients, top/bottom chamfer specular highlights, GLSL shader substrates (`NexaOptics` / `NexaShaderSubstrate`), and instant Solid ↔ Liquid Glass switching.
3. **Modular Lua Hyprland Config (`~/.config/hypr/hyprland.lua` & `config/*.lua`):**
   * Pure Lua configuration (`variables.lua`, `autostart.lua`, `binds.lua`, `monitors.lua`, `workspaces.lua`, `rules.lua`, `decorations.lua`, `animations.lua`, `plugins.lua`) with zero-compile live reload on save.
   * Integrated **HyprGlass** (10 optical presets including `crystal_clear`, `ios_2`, `apple`, `frost_velvet`, `crystal_prism`, `obsidian_tint`), **Dynamic Cursors** (velocity stretch/tilt/rotate + macOS Shake-to-Find), **HyprFocus**, and **Scroll Overview**.

---

## ✨ Core Subsystems & Latest Features

### 🔍 Dynamic Island Omnibar & Frecency Search (`Super + Space`)
* **Sub-Millisecond In-Memory RPC:** Keeps the desktop app, AppImage, folder-bundle, and user file index warm in `nexad daemon` RAM with `mtime` auto-invalidation and **0ms input debounce** (with automatic CLI fallback).
* **Frecency Ranking:** Learns which apps and files you actually open (`~/.cache/nexa/search-frecency.json`), surfacing your daily drivers immediately on empty query (`search.initial`).
* **Inline Math, Percentage & Unit Converter:** Evaluate expressions like `128 * 1.18`, `20% of 450`, `100 + 18%`, `sqrt(144) + 2^3`, `48px to rem`, `2048 mb to gb`, `98.6 f to c`, `255 to hex`, or `0xff to dec` with `Enter` to copy.
* **Live Hex / RGB Color Inspector:** Type `#7aa2f7` or `rgb(255, 128, 0)` to render a live color swatch tile with instant RGB & HSL conversion and 1-key copy.
* **Cross-Workspace Open Window Switcher:** Type `w ` (or `win:`) to filter all live Hyprland windows & scratchpads across workspaces and jump focus directly (`Focus ↵`).

### 🌟 Top Bar, Dynamic Island, Shima Dock & Desktop Surfaces
* **Dual Bar Modes (`BarConfig`):** Seamlessly switch between **Dynamic Island Mode** and full **Top/Bottom Bar Mode** (with multi-monitor primary/all routing) plus centered fallback overlays (`SearchCenter`, `AppLauncherCenter`, `OsdOverlay`, `NotificationToastOverlay`).
* **Controls & Quick Management Hub (`Super + C` / ``Super + ` ``):** Dedicated overlay (`ControlsWindow.qml`) and integrated Island Control Center with PipeWire per-app audio mixer, Sound Equalizer (`nexa-eq`), Wi-Fi / Hotspot / DNS / Speedtest / Network Isolation, Bluetooth & BT-Audio codec controls, Night Light (`screenTemp` manual/wallpaper/sunset schedules), Screen Filters, and live hardware telemetry graphs.
* **Shima Dock (`modules/dock`):** Auto-hiding / edge-melting dock supporting horizontal & vertical edges, cursor-proximity magnification, pinned apps, running window indicators, and space reservation.
* **Desktop Widgets, Visualizer & ConstellationRail:** Modular desktop widgets (`MusicWidget`), multi-screen CAVA audio `Visualizer`, `DesktopWaveform`, and `ConstellationRail` window/screen decorations.

### 📸 NexaShot Capture & Annotation Studio (`quickshell/nexashot`)
* **Unified Capture & Snipping (`Super + X` / `Super + Shift + S`):** Freeze-frame region, window-snap, and full-monitor capture plus screen recording (`RecordPill` with pause/resume/audio).
* **Full Annotation & Redaction Suite:** Select, Rectangle, Ellipse, Line, Arrow, Freehand Pen, Highlighter, Numbered Step Counter, Text, Blur, Mosaic/Block Redaction, Spotlight lens, Magnifier zoom, and rough/hand-drawn stroke styles.
* **Instant OCR, Visual Search, Beautify & Phone Share:** Extract on-screen text (`OCR`), pin floating reference captures, open shots in the gradient/frame Beautify studio (`NEXASHOT_OPEN`), or beam captures directly to your phone.

### 🎵 NexaTunes Native QML Music Client (`~/.config/nexa/nexatunes`)
* **Dedicated Music App & Persistent Scratchpad (`Super + M`):** Artwork-driven bloom backdrop with collapsible navigation rail, `Ctrl + K` command palette, Now Playing stage, persistent **Queue & Synced Lyrics** side panel, **Sound DSP Dialog** (tempo, pitch, reverb, bass, stereo width), **Listen Together** sheet, and floating **MiniPlayer**.

### 🖥️ Native Multi-Monitor Display Engine (`rust/src/display`)
* **Zero-Flicker Topology Daemon (`nexad display daemon`):** Automatic monitor identity matching (EDID / physical mm / connector), DPI & GDK/XWayland scale snapping, workspace migration, safety rollback, and lock-screen hotplug guard.
* **Display Projection OSD (`XF86Display` / `Super + Alt + P`) & Monitor Identify Overlay:** Instant Extend / Mirror / Primary-Only / External-Only projection switching and visual monitor identification cards.

### 📋 Security-Hardened Clipboard Manager (`Super + V`)
* **Zero-Fork Socket Preview & Filtering:** Instant `All / Text / Image / Link / Code / Pinned` tabs, live image preview caching (`0600` permissions), URL one-click launch, and character/word/line stats.
* **Automatic Credential & Secret Guard:** Redacts and blocks private SSH/PGP keys, GitHub/GitLab/Slack tokens, OpenAI/Anthropic `sk-` keys, AWS `AKIA` keys, JWTs, and password-manager MIME hints from ever being written to clipboard history.

### ⚡ Mutual-Exclusion Persistent Scratchpads & Game Mode
* **Rust-Managed Scratchpad State Machine (`rust/src/hyprland/binds.rs`):** Zero-race persistent scratchpads for **Terminal** (`Super + Shift + Return`), **File Manager** (`Super + E`, auto-adopting non-file-manager windows launched from inside it onto your active workspace), and **NexaTunes Music** (`Super + M`) with exact previous-window and cursor focus restoration.
* **Zero-Latency Game Mode (`Super + Alt + G`) & Dynamic Battery Throttling:** One-key compositor animation/blur/glass bypass for gaming, plus automatic `power-saver` optics throttling on battery via `nexad power watch`.
* **Lock Screen & SDDM Theme Sync (`sddm/`):** PAM-authenticated glass lock screen (`Super + L`) with GLSL lock shaders, media controls, avatar presets (`nexa-avatar.sh`), and matching SDDM login theme shim (`SddmThemesTab`, `sddm-apply.sh`).

---

## ⌨️ Master Keybindings Reference (`~/.config/hypr/config/binds.lua`)

### 🖥️ Desktop UI, Search & Hubs
| Shortcut | Action |
| :--- | :--- |
| `Super + Space` | **Dynamic Island Omnibar Search** (Apps, Files, Math, Units, `#Colors`, `w ` Windows) |
| `Super + Shift + Space` | **Application Launcher** (Categorized Grid Modal) |
| `Super + C` / ``Super + ` `` | Toggle **Controls / Quick Management Window** |
| `Super + N` | Toggle **Dynamic Island Control Center** |
| `Super + ,` | Open **Unified NEXA Settings Hub** (15 sections) |
| `Super + W` | Toggle **3D Wallpaper Picker & Slideshow Manager** |
| `Super + Tab` / `Super + Shift + Tab` | Cycle **Workspace Switcher Ribbon** (**Sideview** or **Top-to-Down**, configurable in *Window Manager → Hyprland*) |
| `Super + Shift + W` / `Super + O` | Toggle **Full Workspace Manager / Exposé Grid** |
| `Super + V` | Toggle **Clipboard History Manager** |
| `Super + /` | Toggle **Live Keybindings Cheat-Sheet Overlay** |
| `Super + Alt + P` / `XF86Display` | Toggle **Display Projection Switcher OSD** |
| `Super + Alt + G` | Toggle **Zero-Latency Game Mode** |
| `Super + Shift + D` | Toggle **Utility Dock** |

### 🚀 Applications & Persistent Scratchpads
| Shortcut | Action |
| :--- | :--- |
| `Super + Return` | Open **Tiled Terminal** (`kitty`) |
| `Super + Shift + Return` | Toggle **Persistent Floating Scratchpad Terminal** (with focus restore) |
| `Super + E` | Toggle **Persistent Scratchpad File Manager** (auto-adopts launched apps) |
| `Super + M` | Toggle **Persistent Scratchpad Music Player** (`nexatunes`) |
| `Super + B` | Launch **Web Browser** (`variables.lua`) |
| `Super + S` | Toggle **Magic Special Workspace** |

### 🪟 Window & Workspace Management
| Shortcut | Action |
| :--- | :--- |
| `Super + Shift + Q` | Graceful Close Active Window |
| `Super + Shift + X` | Force-Kill Active Window |
| `Super + F` | Toggle Fullscreen |
| `Super + T` / `Super + Shift + T` | Toggle Floating for Active Window |
| `Super + A` | Toggle Floating + Resize (`1000×660`) & Center |
| `Super + P` | Toggle Pseudotile |
| `Super + D` | **Show Desktop** (Toggle minimize/restore all windows on current workspace) |
| `Super + G` | Toggle All Workspace Gaps |
| `Super + Arrow Keys` | Move Focus (`Left` / `Right` / `Up` / `Down`) |
| `Super + Shift + Arrow Keys` | Move Active Window (`Left` / `Right` / `Up` / `Down`) |
| `Super + Left / Right Drag` | Move / Resize Window with Mouse |
| `Super + 1..0` | Switch to Workspace `1..10` |
| `Super + Shift + 1..0` | Move Active Window to Workspace `1..10` |
| `Alt + Tab` / `Super + Scroll` | Cycle Next / Previous Occupied Workspace |

### 📸 Capture, Hardware & Session Controls
| Shortcut | Action |
| :--- | :--- |
| `Super + X` | Instant Screenshot (`nexad screenshot capture`) |
| `Super + Shift + S` | Interactive Snipping & NexaShot Studio (`nexad snipping capture`) |
| `Super + L` | Lock Screen (`nexa:lock`) |
| `Super + Alt + L` | Open Lock Screen & Theme Settings |
| `Super + Escape` | Open Dynamic Island Power Menu |
| `Super + Shift + C` | Hot-Reload Hyprland Configuration |
| `Super + Shift + M` | Exit Hyprland Session |
| `Super + Shift + R` / `Super + Shift + P` | System Reboot / System Power Off |
| `Super + F1 / F2 / F3` *(or Media Keys)* | Audio Mute / Volume Down / Volume Up (Dynamic Island OSD) |
| `Super + F4` *(or `XF86AudioMicMute`)* | Microphone Mute Toggle (Dynamic Island OSD) |
| `Super + F5 / F6` *(or Brightness Keys)* | Brightness Down / Brightness Up (Dynamic Island OSD) |
| `Super + F8` *(or `XF86WLAN`)* | Airplane Mode Toggle (Dynamic Island OSD) |

---

## 🛠️ `nexad` CLI & Daemon Quick Reference

```bash
# Check staged autostart & background daemon health
nexad hypr autostart status

# Run / restart the persistent Unix socket RPC daemon ($XDG_RUNTIME_DIR/nexa/nexad.sock)
nexad daemon

# Search & Omnibar CLI
nexad search initial
nexad search query "128 * 1.18"
nexad search refresh

# Multi-monitor display & projection engine
nexad display info
nexad display profiles

# Theme, Matugen palette & GLSL shaders
nexad theme status
nexad theme presets
qs -p ~/.config/nexa/quickshell ipc call shader toggle

# Wallpaper & slideshow controls
nexad wallpaper list --json
nexad wallpaper apply ~/Pictures/Wallpapers/sample.png
nexad wallpaper slideshow next
```

---

## 📂 Project Directory Structure

```text
~/.config/hypr/
├── hyprland.lua             # Root modular Lua entrypoint
└── config/                  # variables.lua, binds.lua, autostart.lua, monitors.lua,
                             # workspaces.lua, rules.lua, decorations.lua, animations.lua, plugins/

~/.config/nexa/
├── config/                  # Runtime & user state (bar.json, island.json, motion.json,
│                            # power.json, shaders.json, shapes.json, settings-state.json, etc.)
├── nexatunes/               # Native QML music player client & desktop launcher
├── quickshell/              # Qt6 / Quickshell Desktop Shell
│   ├── shell.qml            # Root shell orchestrator, IPC handlers & demand-loaders
│   ├── NewNexaUI/           # Core design tokens, NexaOptics, NexaMotion & reusable controls
│   ├── services/            # Singletons (NexaDaemon, SystemState, DesktopTheme, BarConfig, DockConfig, etc.)
│   ├── island/              # Dynamic Island geometry, IslandContent, OSD & Water effects
│   ├── nexashot/            # Freeze-screen capture, OCR, redaction, beautify & annotation studio
│   ├── decorations/         # Desktop & window decorations (ConstellationRail)
│   ├── shaders/             # Custom GLSL theme & lock screen fragment shaders
│   └── modules/             # bar, dock, settings (15 tabs), controls, search, appLauncher,
│                            # workspace, wallpaper, display, lockscreen, lockthemes, sddm,
│                            # clipboard, notifications, recorder, visualizer, waveform, weather, etc.
├── rust/                    # Rust backend & RPC daemon (nexad)
│   └── src/
│       ├── core/            # daemon.rs (Unix socket JSON-RPC), state.rs, system.rs, fs_utils.rs
│       ├── desktop/         # island.rs, lock.rs, power.rs, workspace.rs
│       ├── display/         # Multi-monitor discovery, DPI, planner, persistence, safety & hotplug
│       ├── hardware/        # audio, battery, brightness, bt_audio, network, screenFilter, screenTemp, sound
│       ├── hyprland/        # autostart.rs, binds.rs (scratchpad engine), idle.rs (Wayland idle), rules, etc.
│       ├── media_tools/     # media, recorder, screenshot, snipping, visualizer
│       ├── palette/         # Matugen integration, 85+ presets, theme & cache
│       ├── services/        # search.rs (Omnibar + Frecency), appLauncher.rs, clipboard.rs, notifications, weather
│       ├── decorations/     # constellation_rail backend state & config
│       └── wallpaper/       # list, preview/thumbnail worker, layout, transition, apply & slideshow
├── scripts/                 # Helper utilities (nexa-eq, nexa-dns, nexa-speedtest, nexa-bt-audio, nexa-avatar.sh, etc.)
└── sddm/                    # SDDM QML shim & bundled login themes
```

---

## 📜 License

Personal desktop environment and configuration. Distributed under the MIT License.
