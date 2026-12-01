#!/usr/bin/env bash
# ==============================================================================
#  NEXA Dotfiles Automated Installer
#  Target OS: Arch Linux / CachyOS
# ==============================================================================

set -e

# Colors for terminal output
BOLD="\033[1m"
GREEN="\033[1;32m"
BLUE="\033[1;34m"
YELLOW="\033[1;33m"
RED="\033[1;31m"
CYAN="\033[1;36m"
RESET="\033[0m"

log_info()    { echo -e "${BLUE}ℹ [INFO]${RESET} $*"; }
log_step()    { echo -e "\n${BOLD}${CYAN}==>${RESET} ${BOLD}$*${RESET}"; }
log_success() { echo -e "${GREEN}✔ [SUCCESS]${RESET} $*"; }
log_warn()    { echo -e "${YELLOW}⚠ [WARNING]${RESET} $*"; }
log_error()   { echo -e "${RED}✖ [ERROR]${RESET} $*"; }

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_BASE="$HOME/.config/nexa_backups"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
BACKUP_DIR="$BACKUP_BASE/backup_$TIMESTAMP"

# ------------------------------------------------------------------------------
# 1. Pre-flight Checks
# ------------------------------------------------------------------------------
log_step "Checking System Compatibility"

if [ ! -f /etc/arch-release ]; then
    log_error "NEXA installer is designed specifically for Arch Linux and CachyOS."
    exit 1
fi
log_success "Arch Linux environment detected."

if [ "$EUID" -eq 0 ]; then
    log_error "Please run this script as a normal user with sudo privileges, NOT as root."
    exit 1
fi

# Request sudo upfront and keep session alive in background
sudo -v
while true; do sudo -n true; sleep 60; kill -0 "$$" || exit; done 2>/dev/null &
SUDO_KEEP_ALIVE_PID=$!
trap 'kill "$SUDO_KEEP_ALIVE_PID" 2>/dev/null || true' EXIT

# ------------------------------------------------------------------------------
# 2. Bootstrap yay (AUR Helper) if missing
# ------------------------------------------------------------------------------
log_step "Checking for AUR Helper (yay / paru)"

AUR_HELPER=""
if command -v yay >/dev/null 2>&1; then
    AUR_HELPER="yay"
    log_success "Found yay: $(yay --version | head -n 1)"
elif command -v paru >/dev/null 2>&1; then
    AUR_HELPER="paru"
    log_success "Found paru: $(paru --version | head -n 1)"
else
    log_warn "No AUR helper found. Bootstrapping yay from source..."
    sudo pacman -S --needed --noconfirm base-devel git
    
    YAY_TMP="$(mktemp -d)"
    git clone https://aur.archlinux.org/yay.git "$YAY_TMP/yay"
    (
        cd "$YAY_TMP/yay"
        makepkg -si --noconfirm
    )
    rm -rf "$YAY_TMP"
    AUR_HELPER="yay"
    log_success "Successfully installed yay!"
fi

# ------------------------------------------------------------------------------
# 3. Install Official Arch Packages (pacman)
# ------------------------------------------------------------------------------
log_step "Installing Official Packages via pacman"

PACMAN_PACKAGES=(
    # Hyprland Core & Compositor
    hyprland
    hypridle
    hyprpicker
    hyprcursor
    xdg-desktop-portal-hyprland
    xdg-desktop-portal-gtk
    polkit-kde-agent

    # Display Manager (SDDM & Qt6 Wayland Dependencies)
    sddm
    qt6-5compat
    qt6-declarative
    qt6-svg
    qt6-multimedia
    qt6-quicktimeline
    qt6-shadertools

    # Build & Development & Programming Toolchains
    base-devel
    git
    neovim
    rust
    cargo
    gcc
    clang
    gdb
    pkgconf
    cmake
    ninja
    meson
    cpio
    openssl
    python
    python-pip
    python-gobject
    jdk21-openjdk
    code

    # Audio, Media & Playback Tools
    pipewire
    wireplumber
    pipewire-pulse
    pipewire-alsa
    playerctl
    mpv
    yt-dlp
    cava
    ffmpeg
    webkit2gtk-4.1
    libappindicator-gtk3

    # Hardware, Power & Network
    brightnessctl
    bluez
    bluez-utils
    networkmanager
    power-profiles-daemon
    upower
    util-linux
    pam

    # Screen Capture & Clipboard
    grim
    slurp
    satty
    wf-recorder
    wl-clipboard
    cliphist
    tesseract
    tesseract-data-eng

    # Qt Frameworks & Theming
    qt5-wayland
    qt6-wayland
    qt5ct
    qt6ct
    kvantum
    breeze
    breeze-icons
    adwaita-icon-theme
    adw-gtk-theme

    # Terminals & File Managers & Media Viewers
    alacritty
    kitty
    wezterm
    nemo
    dolphin
    yazi
    gwenview
    kimageformats
    qt6-imageformats

    # Shell & System Utilities
    zsh
    starship
    btop
    htop
    jq
    glib2
    socat
    libnotify
    file

    # Fonts
    ttf-jetbrains-mono-nerd
    ttf-jetbrains-mono
    ttf-nerd-fonts-symbols
    noto-fonts
    noto-fonts-cjk
    noto-fonts-emoji
    otf-font-awesome
)

log_info "Synchronizing repositories and installing official packages..."
sudo pacman -S --needed --noconfirm "${PACMAN_PACKAGES[@]}"
log_success "Official packages installed successfully."

# ------------------------------------------------------------------------------
# 4. Install AUR Packages (yay / paru)
# ------------------------------------------------------------------------------
log_step "Installing AUR Packages via $AUR_HELPER"

AUR_PACKAGES=(
    auto-cpufreq
    quickshell-git
    matugen-bin
    skwd-paper-bin      # Nexa default Vulkan wallpaper transition engine
    mpvpaper            # Video wallpaper engine fallback
    hyprsunset
    otf-apple-sf-pro
    otf-apple-fonts
    nwg-look
)

log_info "Installing AUR packages: ${AUR_PACKAGES[*]}"
$AUR_HELPER -S --needed --noconfirm "${AUR_PACKAGES[@]}" || {
    log_warn "Some AUR packages failed. Checking Quickshell..."
    if ! command -v quickshell >/dev/null 2>&1; then
        log_warn "Quickshell not found! Building quickshell-git directly via makepkg..."
        QS_BUILD_DIR="$(mktemp -d)"
        git clone https://aur.archlinux.org/quickshell-git.git "$QS_BUILD_DIR/quickshell-git"
        (
            cd "$QS_BUILD_DIR/quickshell-git"
            makepkg -si --noconfirm
        )
        rm -rf "$QS_BUILD_DIR"
    fi
}
log_success "AUR packages installed successfully."

# ------------------------------------------------------------------------------
# 5. Backup Existing Configurations
# ------------------------------------------------------------------------------
log_step "Backing Up Existing Configurations"

mkdir -p "$BACKUP_DIR"
echo "$BACKUP_DIR" > "$BACKUP_BASE/.latest_backup"

CONFIG_TARGETS=(
    "hypr"
    "nexa"
    "kitty"
    "alacritty"
    "wezterm"
    "btop"
    "fastfetch"
    "fontconfig"
    "matugen"
    "gtk-3.0"
    "gtk-4.0"
    "qt5ct"
    "qt6ct"
    "kdeglobals"
    "mimeapps.list"
    "nvim"
    "starship.toml"
    "mpd"
    "rmpc"
    "chrome-flags.conf"
    "chromium-flags.conf"
    "brave-flags.conf"
    "electron-flags.conf"
)

BACKED_UP_COUNT=0
for item in "${CONFIG_TARGETS[@]}"; do
    if [ -e "$HOME/.config/$item" ]; then
        log_info "Backing up ~/.config/$item -> $BACKUP_DIR/$item"
        cp -a "$HOME/.config/$item" "$BACKUP_DIR/"
        BACKED_UP_COUNT=$((BACKED_UP_COUNT + 1))
    fi
done

if [ -f "$HOME/.zshrc" ]; then
    log_info "Backing up ~/.zshrc -> $BACKUP_DIR/.zshrc"
    cp -a "$HOME/.zshrc" "$BACKUP_DIR/.zshrc"
    BACKED_UP_COUNT=$((BACKED_UP_COUNT + 1))
fi

if [ "$BACKED_UP_COUNT" -gt 0 ]; then
    log_success "Backed up $BACKED_UP_COUNT items to $BACKUP_DIR"
else
    log_info "No existing configurations found to back up."
fi

# ------------------------------------------------------------------------------
# 6. Deploy NEXA Dotfiles
# ------------------------------------------------------------------------------
log_step "Deploying NEXA Dotfiles"

mkdir -p "$HOME/.config"

for item in "${CONFIG_TARGETS[@]}"; do
    # Skip nvim here; handled conditionally below with LazyVim override logic
    if [ "$item" = "nvim" ]; then
        continue
    fi
    if [ -e "$DOTFILES_DIR/$item" ]; then
        log_info "Deploying $item -> ~/.config/$item"
        rm -rf "$HOME/.config/$item"
        cp -a "$DOTFILES_DIR/$item" "$HOME/.config/$item"
    fi
done

# Deploy LazyVim Configuration (Only when LazyVim is installed)
is_lazyvim_installed() {
    if command -v nvim >/dev/null 2>&1; then
        if [ -f "$HOME/.config/nvim/lazyvim.json" ] || \
           [ -d "$HOME/.local/share/nvim/lazy/LazyVim" ] || \
           grep -q "lazyvim" "$HOME/.config/nvim/lua/config/lazy.lua" 2>/dev/null; then
            return 0
        fi
    fi
    return 1
}

if [ -d "$DOTFILES_DIR/nvim" ]; then
    if ! is_lazyvim_installed; then
        log_info "Bootstrapping LazyVim starter to ~/.config/nvim..."
        rm -rf "$HOME/.config/nvim"
        git clone --depth 1 https://github.com/LazyVim/starter "$HOME/.config/nvim" >/dev/null 2>&1 || true
        rm -rf "$HOME/.config/nvim/.git"
    fi
    log_info "Deploying NEXA IDE configurations to ~/.config/nvim..."
    mkdir -p "$HOME/.config/nvim"
    cp -a "$DOTFILES_DIR/nvim/." "$HOME/.config/nvim/"
    log_success "NEXA LazyVim IDE configuration deployed."
fi

# Deploy .zshrc
if [ -f "$DOTFILES_DIR/.zshrc" ]; then
    log_info "Deploying .zshrc -> ~/.zshrc"
    cp -a "$DOTFILES_DIR/.zshrc" "$HOME/.zshrc"
fi

# Setup VS Code / Code - OSS dynamic Material You theming
log_info "Configuring VS Code dynamic Material You theming..."
mkdir -p "$HOME/.config/Code/User"
mkdir -p "$HOME/.config/Code - OSS/User"
if [ -d "$HOME/.config/Code - OSS" ]; then
    ln -sf "$HOME/.config/Code/User/settings.json" "$HOME/.config/Code - OSS/User/settings.json" 2>/dev/null || true
fi

# Ensure all scripts are executable
chmod +x "$HOME"/.config/nexa/scripts/* 2>/dev/null || true
chmod +x "$HOME"/.config/hypr/scripts/* 2>/dev/null || true
mkdir -p "$HOME/.local/bin"
mkdir -p "$HOME/.local/share/applications"
ln -sf "$HOME/.config/nexa/scripts/nexa-avatar.sh" "$HOME/.local/bin/nexa-avatar" 2>/dev/null || true
ln -sf "$HOME/.config/nexa/nexatunes/bin/nexatunes" "$HOME/.local/bin/nexatunes" 2>/dev/null || true
ln -sf "$HOME/.config/nexa/nexatunes/bin/nexatunes-qml" "$HOME/.local/bin/nexatunes-qml" 2>/dev/null || true

# Deploy custom utilities and desktop entries
if [ -f "$DOTFILES_DIR/bin/yazi" ]; then
    log_info "Deploying yazi wrapper -> ~/.local/bin/yazi"
    cp -a "$DOTFILES_DIR/bin/yazi" "$HOME/.local/bin/yazi"
    chmod +x "$HOME/.local/bin/yazi"
fi

if [ -f "$DOTFILES_DIR/applications/yazi.desktop" ]; then
    log_info "Deploying yazi desktop entry -> ~/.local/share/applications/yazi.desktop"
    cp -a "$DOTFILES_DIR/applications/yazi.desktop" "$HOME/.local/share/applications/yazi.desktop"
    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
    fi
fi

# Pre-create required runtime directories and deploy default wallpaper
mkdir -p "$HOME/.cache/nexa/theme"
mkdir -p "$HOME/.cache/nexa/wallpapers"
mkdir -p "$HOME/.cache/nexa/wallpapers/video"
mkdir -p "$HOME/Pictures/Wallpapers"
mkdir -p "$HOME/.local/share/color-schemes"

if [ -d "$DOTFILES_DIR/wallpapers" ]; then
    log_info "Deploying bundled wallpapers to ~/Pictures/Wallpapers..."
    cp -n "$DOTFILES_DIR/wallpapers"/* "$HOME/Pictures/Wallpapers/" 2>/dev/null || true
fi

# Fix any hardcoded username paths to match current user's $HOME
log_info "Configuring user-specific paths for $(whoami)..."
for conf_file in \
    "$HOME/.config/nexa/config/wallpaper.conf" \
    "$HOME/.config/nexa/config/lockscreen.conf" \
    "$HOME/.config/nexa/config/slideshow.json" \
    "$HOME/.config/nexa/config/theme.conf" \
    "$HOME/.config/qt5ct/qt5ct.conf" \
    "$HOME/.config/qt6ct/qt6ct.conf" \
    "$HOME/.config/nexa/config/settings-state.json" \
    "$HOME/.config/nexa/nexatunes/desktop/nexatunes.desktop"; do
    if [ -f "$conf_file" ]; then
        sed -i "s|/home/[^/]*|$HOME|g" "$conf_file" 2>/dev/null || true
    fi
done

log_success "Dotfiles deployed successfully."

# ------------------------------------------------------------------------------
# 7. Configure SDDM Display Manager & Themes
# ------------------------------------------------------------------------------
log_step "Configuring SDDM Display Manager & Themes"

if command -v sddm >/dev/null 2>&1; then
    log_info "Setting up SDDM configuration directories..."
    sudo mkdir -p /etc/sddm.conf.d
    sudo rm -f /etc/sddm.conf.d/10-ryoku-wayland.conf /etc/sddm.conf.d/99-ryoku.conf 2>/dev/null || true
    sudo mkdir -p /usr/share/sddm/themes

    # Configure SDDM to run natively on Wayland with layer-shell integration
    log_info "Configuring SDDM for Wayland..."
    sudo tee /etc/sddm.conf.d/10-wayland.conf >/dev/null <<'SDDM_WAYLAND'
[General]
DisplayServer=wayland
GreeterEnvironment=QT_WAYLAND_SHELL_INTEGRATION=layer-shell
SDDM_WAYLAND

    # Deploy bundled SDDM themes from Nexa
    SDDM_SRC_DIR="$HOME/.config/nexa/sddm"
    if [ -d "$SDDM_SRC_DIR/themes" ]; then
        log_info "Installing Nexa SDDM themes to /usr/share/sddm/themes/..."
        for theme_dir in "$SDDM_SRC_DIR/themes"/*; do
            if [ -d "$theme_dir" ]; then
                theme_name="$(basename "$theme_dir")"
                sudo rm -rf "/usr/share/sddm/themes/$theme_name"
                sudo cp -r "$theme_dir" "/usr/share/sddm/themes/$theme_name"

                # Copy compatibility QML imports into each theme
                if [ -d "$SDDM_SRC_DIR/imports" ]; then
                    sudo cp -r "$SDDM_SRC_DIR/imports/"* "/usr/share/sddm/themes/$theme_name/" 2>/dev/null || true
                fi

                # Ensure QtVersion=6 in metadata.desktop
                META_FILE="/usr/share/sddm/themes/$theme_name/metadata.desktop"
                if [ -f "$META_FILE" ]; then
                    if grep -q "^QtVersion=" "$META_FILE"; then
                        sudo sed -i "s|^QtVersion=.*|QtVersion=6|" "$META_FILE"
                    else
                        printf "\nQtVersion=6\n" | sudo tee -a "$META_FILE" >/dev/null
                    fi
                fi
            fi
        done
        log_success "Nexa SDDM themes installed."
    fi

    # Set default SDDM theme (clockwork or material-you)
    DEFAULT_SDDM_THEME="clockwork"
    if [ -f "$HOME/.config/nexa/config/sddm_theme" ]; then
        SAVED_THEME="$(tr -d ' \n\r' < "$HOME/.config/nexa/config/sddm_theme")"
        if [ -n "$SAVED_THEME" ] && [ -d "/usr/share/sddm/themes/$SAVED_THEME" ]; then
            DEFAULT_SDDM_THEME="$SAVED_THEME"
        fi
    fi

    log_info "Setting active SDDM theme to '$DEFAULT_SDDM_THEME'..."
    sudo tee /etc/sddm.conf.d/theme.conf >/dev/null <<SDDM_THEME
[Theme]
Current=$DEFAULT_SDDM_THEME
SDDM_THEME

    # Enable SDDM system service
    log_info "Enabling SDDM service (systemctl enable sddm.service)..."
    sudo systemctl enable sddm.service 2>/dev/null || true
    log_success "SDDM display manager configured and enabled."
else
    log_warn "SDDM package not found. Skipping SDDM configuration."
fi

# ------------------------------------------------------------------------------
# 8. Build Rust Backend (`nexad`) & Initialize Themes
# ------------------------------------------------------------------------------
log_step "Building NEXA Rust Daemon (nexad)"

if [ -d "$HOME/.config/nexa/rust" ]; then
    log_info "Compiling nexad with optimizations (cargo build --release)..."
    (
        cd "$HOME/.config/nexa/rust"
        cargo build --release
    )
    if [ -f "$HOME/.config/nexa/rust/target/release/nexad" ]; then
        log_success "nexad binary compiled successfully at ~/.config/nexa/rust/target/release/nexad"
        
        # Generate initial NEXA search index
        log_info "Generating initial NEXA application search index..."
        "$HOME/.config/nexa/rust/target/release/nexad" search refresh >/dev/null 2>&1 || true

        # Generate initial NEXA color palettes across apps via Matugen
        log_info "Generating initial theme palettes across apps (VS Code, Kitty, Alacritty, GTK, SDDM)..."
        "$HOME/.config/nexa/rust/target/release/nexad" theme apply-style preset dark >/dev/null 2>&1 || true
        log_success "Initial themes applied."
    else
        log_error "nexad build completed but binary was not found."
        exit 1
    fi
else
    log_warn "Rust backend directory ~/.config/nexa/rust not found. Skipping build."
fi

# Build Nexa.Picker C++ QML plugin for the current Qt6 version
if [ -d "$HOME/.config/nexa/cpp/nexa_picker" ]; then
    log_step "Building Nexa.Picker QML Plugin"
    PICKER_DIR="$HOME/.config/nexa/cpp/nexa_picker"
    rm -rf "$PICKER_DIR/build"
    if cmake -S "$PICKER_DIR" -B "$PICKER_DIR/build" -G Ninja -DCMAKE_BUILD_TYPE=Release && cmake --build "$PICKER_DIR/build"; then
        mkdir -p "$HOME/.config/nexa/quickshell/Nexa/Picker"
        cp -a "$PICKER_DIR/build/Nexa/Picker/"* "$HOME/.config/nexa/quickshell/Nexa/Picker/"
        rm -rf "$PICKER_DIR/build"
        log_success "Nexa.Picker QML plugin built and installed."
    else
        log_warn "Nexa.Picker build failed; falling back to bundled plugin if present."
    fi
fi

# Build and install NexaTunes music daemon & binaries
if [ -x "$HOME/.config/nexa/scripts/nexa-install-tunes.sh" ] && [ ! -x "$HOME/.config/nexa/nexatunes/bin/nexatunesd" ]; then
    log_step "Building NexaTunes Music System"
    bash "$HOME/.config/nexa/scripts/nexa-install-tunes.sh" || log_warn "NexaTunes build failed; you can retry later with ~/.config/nexa/scripts/nexa-install-tunes.sh"
fi

# ------------------------------------------------------------------------------
# 9. Setup Hyprland Plugins (hyprpm)
# ------------------------------------------------------------------------------
log_step "Configuring Hyprland Plugins via hyprpm"

if command -v hyprpm >/dev/null 2>&1; then
    log_info "Updating hyprpm repository cache..."
    hyprpm update -n 2>/dev/null || hyprpm update || log_warn "hyprpm update returned non-zero, continuing..."

    # Install HyprGlass
    log_info "Setting up HyprGlass plugin..."
    hyprpm add https://github.com/hyprnux/hyprglass 2>/dev/null || true
    hyprpm enable hyprglass 2>/dev/null || true

    # Install dynamic-cursors
    log_info "Setting up dynamic-cursors plugin..."
    hyprpm add https://github.com/VirtCode/dynamic-cursors 2>/dev/null || true
    hyprpm enable dynamic-cursors 2>/dev/null || true

    # Reload hyprpm
    hyprpm reload 2>/dev/null || true

    log_success "Hyprland plugins configured."
else
    log_warn "hyprpm not found. Skipping Hyprland plugin configuration."
fi

# ------------------------------------------------------------------------------
# 10. Hardware Services, Memory & Desktop Configuration
# ------------------------------------------------------------------------------
log_step "Configuring System Services & Optimizations"

# Enable essential hardware system services
log_info "Enabling essential hardware services (Bluetooth, Power Profiles, Auto-CPUFreq, NetworkManager)..."
sudo systemctl enable --now bluetooth.service 2>/dev/null || true
sudo systemctl enable --now power-profiles-daemon.service 2>/dev/null || true
sudo systemctl enable --now auto-cpufreq.service 2>/dev/null || true
sudo systemctl enable --now NetworkManager.service 2>/dev/null || true

# Ensure BlueZ respects user Bluetooth power state across reboots
if [ -f /etc/bluetooth/main.conf ]; then
    sudo sed -i "s/^#*AutoEnable=true/AutoEnable=false/" /etc/bluetooth/main.conf 2>/dev/null || true
fi

# Configure zram memory compression (vital for smooth performance on 8GB-16GB machines)
if ! swapon --show 2>/dev/null | grep -q "zram"; then
    log_info "Configuring zram real-time RAM compression..."
    if ! pacman -Qi zram-generator >/dev/null 2>&1; then
        sudo pacman -S --needed --noconfirm zram-generator 2>/dev/null || true
    fi
    if [ ! -f /etc/systemd/zram-generator.conf ]; then
        sudo tee /etc/systemd/zram-generator.conf >/dev/null <<'ZRAM_CONF'
[zram0]
zram-size = ram
compression-algorithm = zstd
ZRAM_CONF
        sudo systemctl daemon-reload 2>/dev/null || true
        sudo systemctl start /dev/zram0 2>/dev/null || sudo systemctl restart systemd-zram-setup@zram0 2>/dev/null || true
    fi
fi

# Refresh font cache so SF Pro Display and other fonts are immediately active
if command -v fc-cache >/dev/null 2>&1; then
    log_info "Updating system font cache (fc-cache -f)..."
    fc-cache -f >/dev/null 2>&1 || true
fi

# Configure GTK interface font and icon theme via gsettings
if command -v gsettings >/dev/null 2>&1; then
    log_info "Applying GNOME/GTK desktop font and icon settings..."
    gsettings set org.gnome.desktop.interface font-name 'SF Pro Display 11' 2>/dev/null || true
    gsettings set org.gnome.desktop.interface document-font-name 'SF Pro Display 11' 2>/dev/null || true
    gsettings set org.gnome.desktop.interface icon-theme 'Adwaita' 2>/dev/null || true
fi

# Set Gwenview as primary default image viewer across all image MIME types
if command -v xdg-mime >/dev/null 2>&1; then
    log_info "Setting Gwenview as default image viewer..."
    for mime in image/png image/jpeg image/gif image/webp image/bmp image/svg+xml image/tiff image/avif image/heic; do
        xdg-mime default org.kde.gwenview.desktop "$mime" 2>/dev/null || true
    done
fi

log_success "System services and optimizations configured."

if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -x "$HOME/.config/nexa/scripts/nexa.sh" ]; then
    log_info "Active Wayland session detected — starting NEXA..."
    bash "$HOME/.config/nexa/scripts/nexa.sh" restart || true
fi

# ------------------------------------------------------------------------------
# 11. Installation Complete
# ------------------------------------------------------------------------------
echo -e "\n${BOLD}${GREEN}==============================================================================${RESET}"
echo -e "${BOLD}${GREEN}  ✔ NEXA Installation Completed Successfully!${RESET}"
echo -e "${BOLD}${GREEN}==============================================================================${RESET}"
echo -e "
${BOLD}What's next:${RESET}
  1. ${CYAN}Reboot or log into Hyprland${RESET} via SDDM.
  2. To restart or control NEXA at any time:
     ${YELLOW}~/.config/nexa/scripts/nexa.sh restart${RESET}
  3. Keybindings reference:
     - ${BOLD}Super + Space${RESET}       : Dynamic Island Search
     - ${BOLD}Super + Shift + Space${RESET} : Dynamic Island Commands
     - ${BOLD}Super + A${RESET}           : App Launcher
     - ${BOLD}Super + W${RESET}           : Wallpaper Picker
     - ${BOLD}Super + N${RESET}           : Control Center Island
     - ${BOLD}Super + V${RESET}           : Clipboard History
     - ${BOLD}Super + Q${RESET}           : Close Active Window
  4. VS Code Theming:
     - ${GREEN}Enabled by default${RESET} (auto-syncs with active desktop palette).
     - To use custom themes (Dracula, One Dark, etc.):
       ${YELLOW}~/.config/nexa/scripts/nexa-vscode.sh disable${RESET} (restores your custom theme)
       ${YELLOW}~/.config/nexa/scripts/nexa-vscode.sh enable${RESET}  (re-enables live desktop sync)

${BLUE}Backup Info:${RESET} Your previous configs are safely stored in:
  ${CYAN}$BACKUP_DIR${RESET}
  (Run ${YELLOW}./uninstall.sh${RESET} at any time to completely revert).
"
