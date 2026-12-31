# NEXA Desktop

A sleek, fluid, and modern desktop experience for Linux built on **Hyprland (Lua)** and **Quickshell (QML)**, powered by a high-speed **Rust backend** (`nexad`).

Designed to feel polished, tactile, and reactive like a modern OS while keeping the tiling efficiency, speed, and limitless customization of Hyprland.

---

## 📸 Preview

<div align="center">

### Desktop Overview
*Top bar with workspaces, live clock/weather, system telemetry pills, and desktop clock & calendar widgets.*

<img src="assets/desktop_overview.png" alt="NEXA Desktop Overview" width="100%" />

<br/><br/>

| **Controls & Live Telemetry** | **3D Wallpaper Carousel** |
| :---: | :---: |
| <img src="assets/controls_window.png" alt="NEXA Controls & Telemetry" width="100%" /><br/>*Quick controls with live CPU/MEM/GPU graph, Wi-Fi, Bluetooth, power profiles, sliders & session actions* | <img src="assets/wallpaper_picker.png" alt="NEXA Wallpaper Picker" width="100%" /><br/>*Slanted 3D carousel for Stills, GIFs, and Video wallpapers with live Material You palette chips* |

<br/>

| **System Themes Studio** | **Motion & Physics Workshop** |
| :---: | :---: |
| <img src="assets/system_themes.png" alt="NEXA System Themes" width="100%" /><br/>*113+ curated themes, Dark/Light mode, live preview, Material You extraction, filters & GPU shaders* | <img src="assets/settings_motion.png" alt="NEXA Motion & Physics" width="100%" /><br/>*Animation profiles, speed scale, reduce/slow motion & interactive cubic-bezier curve editor* |

<br/>

| **Profile & Identity Settings** | **Desktop Widgets & Waveforms** |
| :---: | :---: |
| <img src="assets/settings_profile.png" alt="NEXA Profile Settings" width="100%" /><br/>*Circular avatar masking, lock & wallpaper previews, system specs and quick actions* | <img src="assets/settings_widgets.png" alt="NEXA Desktop Widgets" width="100%" /><br/>*Desktop clock/calendar/notes, GPU audio waveforms (Classic, Bars, Ribbon, Edge Aura) & visualizers* |

</div>

---

## 🧠 How NEXA Works

NEXA is split into three tightly integrated layers so UI stays silky-smooth while heavy work happens natively in Rust:

```text
┌────────────────────────────────────────────────────────────────────┐
│  1. Hyprland (Lua config: ~/.config/hypr/)                         │
│     • Master keybinds (binds.lua), window rules, borders, shaders  │
│     • Native 0ms window/workspace dispatch + lua timers/events     │
└───────────────────────────────┬────────────────────────────────────┘
                                │ calls `nexad` CLI / global shortcuts
┌───────────────────────────────▼────────────────────────────────────┐
│  2. nexad (Rust daemon & CLI: ~/.config/nexa/rust/)                │
│     • Runs as a single daemon over Unix socket (nexad.sock)        │
│     • Handles scratchpad state machines, clipboard, notifications, │
│       app search, display hotplug, wallpaper apply/depth & Matugen │
│     • Watches hardware (battery, network, brightness, telemetry)   │
└───────────────────────────────┬────────────────────────────────────┘
                                │ JSON IPC + live file watching
┌───────────────────────────────▼────────────────────────────────────┐
│  3. Quickshell (QML UI: ~/.config/nexa/quickshell/)                │
│     • Renders TopBar, Dynamic Island, Dock, Controls, Settings,    │
│       Popups, Lock Screen, Desktop Widgets & Depth Wallpaper       │
│     • Shared `NewNexaUI` tokens: NexaColors, NexaMotion,           │
│       NexaOptics, NexaTypography                                   │
└────────────────────────────────────────────────────────────────────┘
```

- **State & Theming:** Settings live in `~/.config/nexa/config/*.json`. Changing a wallpaper runs `nexad` + Matugen to regenerate palettes for Quickshell, Hyprland (`colors.lua`), GTK, Qt/KDE, terminals, and browsers.
- **Unified Motion (`NexaMotion`):** Bar popups, island transitions, and controls read `motion.json` (`enabled`, `reduceMotion`, `motionScale`, `preset`, custom cubic-bezier curves) for consistent speed and easing across the shell.
- **Native Display Engine (`nexad display daemon`):** Connects directly to Hyprland's `.socket2.sock` for zero-shell hotplug, EDID-keyed 2D topology memory, workspace evacuation/affinity restore, native `zbus` clamshell lid inhibition, lock-screen hotplug/unplug failsafe, and a 15-second Rust auto-revert watchdog.
- **Spatial Depth Wallpapers:** `wallpaperDepth/` and `rust/src/wallpaper_depth/` support parallax depth maps and foreground subject occlusion using precompiled `.frag.qsb` GPU shaders.
- **Zero-Lag Scratchpads:** Terminal (`Super + Shift + Return`), File Manager (`Super + E`), and Music (`Super + M`) are managed by a Rust state machine with focus memory and mutual exclusion.

---

## ⚡ Quick Start

### 1. Install NEXA (Arch Linux / CachyOS)

```bash
git clone https://github.com/shnx-07/nexa.git dotfiles
cd dotfiles
chmod +x install.sh uninstall.sh
./install.sh
```

The installer:
- Bootstraps `yay` if needed and installs required fonts, icons, audio, and Wayland packages.
- Backs up existing configs into `~/.config/nexa_backups/`.
- Deploys Hyprland, Quickshell, Kitty, Alacritty, WezTerm, Matugen, GTK, Qt/Qt6ct, KDE Globals, and Starship.
- Compiles the Rust backend (`nexad`) in release mode and sets up runtime/cache directories.
- Updates `hyprpm` and enables `hyprglass` and `dynamic-cursors`.

### 2. Uninstall / Restore

```bash
cd dotfiles
./uninstall.sh
```

### 3. Unified Management CLI (`nexa.sh`)

Located at `~/.config/nexa/scripts/nexa.sh`:

```bash
nexa start        # Start Quickshell & nexad daemon
nexa stop         # Stop Nexa cleanly
nexa restart      # Restart shell cleanly
nexa build        # Recompile nexad
nexa theme-sync   # Propagate active palette to Hyprland, GTK, Qt, terminals & browsers
nexa status       # Check status of all Nexa processes
```

---

## ✨ Key Features

- **TopBar & Unified Popups:** Multi-monitor bar (`top`, `bottom`, `left`, `right`) with Notification, Music, redesigned Clock/Weather (3-column Day/Night sun-moon arc + 5-day forecast), Brightness, Volume, Performance, Power, Wi-Fi (native Rust DNS & Cloudflare speed test), Bluetooth, and Battery popups—all synced to `NexaMotion`.
- **Dynamic Island & OSDs:** Interactive notch for quick status, search palette (`Super + Space`), and zero-latency volume, mic, brightness, lock-key, and airplane-mode OSDs.
- **Controls Window (`Super + C` / ``Super + ` ``):** Compact quick-control dashboard with live CPU/MEM/GPU telemetry graph, Wi-Fi, Bluetooth, power profiles, volume/brightness sliders, and hold-to-confirm session actions.
- **Dock & Settings Hub (`Super + ,`):** Dedicated settings for Profile, Connections, Performance, Sound & Audio, Display, Power & Sleep, Recording, Bars, Dock, Widgets, Decorations, Motion & Physics, Lock Screen, Window Manager, and System Themes.
- **System Themes Studio:** 113+ curated presets, Dark/Light switching, live preview, Material You wallpaper extraction, fullscreen filters, and GPU shaders.
- **Motion & Physics Workshop:** Live compositor animation profiles, speed scaling, reduce motion, slow-mo inspection, and interactive cubic-bezier curve editor.
- **3D Wallpaper Carousel & Depth Parallax (`Super + W`):** Supports Stills, GIFs, and Video wallpapers with automated slideshow plus spatial depth/parallax shaders (`wallpaperDepth/`).
- **Desktop Widgets & GPU Waveforms:** Desktop clock, calendar, notes, day progress ring, configurable audio visualizer, and 4 GPU waveforms (`Classic`, `Bars`, `Ribbon`, `Edge Aura`).
- **Workspace Switcher & Overview:** Fast switcher ribbon (`Super + Tab` / `Super + Shift + Tab`) and full visual Workspace Manager (`Super + Shift + W` / `Super + O`).
- **Live Keybinds Cheat-Sheet (`Super + /`):** Built-in overlay reading directly from your active keybinds.
- **Multi-Monitor Display Subsystem & Projection (`Super + Alt + P` / `XF86Display`):** Scales to any number of monitors with per-EDID 2D layout memory, monitor selector chips, auto-extend overlap prevention, `Identify` overlay, 15s auto-revert watchdog, clamshell & lock-screen unplug failsafe, 3-state VRR, 8/10-bit depth, Gaming Native XWayland, per-monitor wallpapers (with `skwd-paper-v2` wildcard auto-split & busy retry), configurable Matugen source policy, and monitor-wise screenshot/recording.
- **Zero-Latency Game Mode (`Super + Alt + G`):** Toggle performance mode for gaming.
- **Custom Lock Screen & Avatars:** Animated lock screen with circular profile avatar (`nexa-avatar.sh`).

---

## ⌨️ Keyboard Shortcuts

All bindings live in `~/.config/hypr/config/binds.lua` and reload instantly on save. Press **`Super + /`** anytime for the live overlay.

### NEXA UI & Utilities
| Shortcut | Action |
| :--- | :--- |
| `Super + Space` | Dynamic Island Search Palette |
| `Super + Shift + Space` | Full Application Launcher |
| `Super + C` / ``Super + ` `` | Controls & Telemetry Window |
| `Super + N` | Dynamic Island Control Center |
| `Super + ,` | Open Settings Hub |
| `Super + W` | Open 3D Wallpaper Picker |
| `Super + V` | Clipboard History |
| `Super + /` | Live Keybindings Cheat-Sheet |
| `Super + L` | Lock Screen |
| `Super + Alt + L` | Lock Screen Settings |
| `Super + Alt + P` / `XF86Display` | Display Projection Switcher |
| `Super + Alt + G` | Toggle Game Mode |
| `Super + Shift + D` | Toggle Utility Dock |
| `Super + X` | Full Screenshot |
| `Super + Shift + S` | Snipping Tool (Region Screenshot) |

### Apps & Scratchpads
| Shortcut | Action |
| :--- | :--- |
| `Super + Return` | Open Terminal (`kitty`) |
| `Super + Shift + Return` | Toggle Scratchpad Terminal |
| `Super + E` | Toggle Scratchpad File Manager (`dolphin`) |
| `Super + M` | Toggle Scratchpad Music (`nexatunes`) |
| `Super + B` | Open Browser (`zen-browser`) |

### Window Management
| Shortcut | Action |
| :--- | :--- |
| `Super + Shift + Q` | Close Focused Window |
| `Super + Shift + X` | Force-Kill Focused Window |
| `Super + F` | Toggle Fullscreen |
| `Super + T` / `Super + Shift + T` | Toggle Floating |
| `Super + A` | Toggle Float, Resize (`1000×660`) & Center |
| `Super + P` | Toggle Pseudotile |
| `Super + D` | Show Desktop (Minimize / Restore Current Workspace) |
| `Super + Arrow Keys` | Move Focus |
| `Super + Shift + Arrow Keys` | Move Window |
| `Super + Left Drag` / `Right Drag` | Drag / Resize Window |

### Workspaces
| Shortcut | Action |
| :--- | :--- |
| `Super + 1..0` | Switch to Workspace 1–10 |
| `Super + Shift + 1..0` | Move Window to Workspace 1–10 |
| `Super + Tab` / `Super + Shift + Tab` | Workspace Switcher Ribbon (Next / Prev) |
| `Super + Shift + W` / `Super + O` | Full Workspace Manager Overview |
| `Alt + Tab` / `Alt + Shift + Tab` | Cycle Workspaces |
| `Super + Scroll Up / Down` | Cycle Workspaces |
| `Super + S` | Toggle Magic Special Workspace |

### Hardware, Media & Session
| Shortcut | Action |
| :--- | :--- |
| `F1` / `XF86AudioMute` | Toggle Audio Mute |
| `F2` / `F3` / Volume Keys | Volume Down / Up |
| `F4` / `XF86AudioMicMute` | Toggle Microphone Mute |
| `F5` / `F6` / Brightness Keys | Brightness Down / Up |
| `F8` / `XF86WLAN` | Toggle Airplane Mode |
| `XF86AudioPlay / Pause / Next / Prev` | Media Playback Controls (`playerctl`) |
| `Super + G` | Toggle Workspace Gaps |
| `Super + Escape` | Power Menu |
| `Super + Shift + C` | Reload Hyprland |
| `Super + Shift + M` | Exit Hyprland |
| `Super + Shift + R` | Reboot |
| `Super + Shift + P` | Power Off |

---

## 📂 Project Directory Structure

```text
~/.config/nexa/
├── config/                    # User configs (bar, dock, island, motion, themes, wallpaper_depth, etc.)
├── quickshell/                # QML UI
│   ├── decorations/           # Window & rail decorations
│   ├── island/                # Dynamic Island, OSDs & Control Center
│   ├── modules/               # appLauncher, bar, battery, clipboard, controls, desktopWidgets,
│   │                          # display, dock, keybinds, lockthemes, network, power, search,
│   │                          # settings, wallpaper (+ wallpaperDepth/), waveform, workspace
│   ├── NewNexaUI/             # Core tokens (NexaColors, NexaMotion, NexaOptics, NexaTypography)
│   ├── services/              # Daemon IPC, theming, dock, bar, weather & system state
│   └── shell.qml              # Main shell entry point
├── rust/                      # `nexad` Rust backend daemon & CLI
│   └── src/                   # core, desktop, display, hardware (incl. dns, speedtest),
│                              # hyprland, media_tools, palette, services, wallpaper, wallpaper_depth
└── scripts/                   # Management scripts (nexa.sh, nexa-avatar.sh, nexa-eq, etc.)
```

---

## 📜 License

Distributed under the MIT License.
