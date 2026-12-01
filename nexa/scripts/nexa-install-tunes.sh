#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# NexaTunes Builder & Installer
# Clones upstream source into a temporary directory, rebrands runtime/D-Bus/XDG
# identifiers to NexaTunes (dev.nexa.nexatunes / nexatunesd), compiles release
# binaries, installs only the precompiled binaries + runtime assets into
# ~/.config/nexa/nexatunes, and deletes all temporary build artifacts.
# ==============================================================================

REPO_URL="${NEXATUNES_REPO:-https://github.com/ryoku-dev/ryotunes.git}"
INSTALL_DIR="$HOME/.config/nexa/nexatunes"
APP_DIR="$HOME/.local/share/applications"
PROFILE="release"
KEEP_BUILD=false

for arg in "$@"; do
    case "$arg" in
        --release) PROFILE="release" ;;
        --keep-build) KEEP_BUILD=true ;;
        -h|--help)
            echo "Usage: $0 [--release] [--keep-build] [install-dir]"
            exit 0
            ;;
        -*) echo "Unknown option: $arg" >&2; exit 1 ;;
        *) INSTALL_DIR="$arg" ;;
    esac
done

BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nexatunes-build.XXXXXX")"
cleanup() {
    if [[ "$KEEP_BUILD" == false && -d "$BUILD_DIR" ]]; then
        echo "[NexaTunes] Cleaning temporary source & Cargo target ($BUILD_DIR)..."
        rm -rf "$BUILD_DIR"
    fi
}
trap cleanup EXIT

echo "[NexaTunes] Cloning source into $BUILD_DIR..."
git clone --depth 1 "$REPO_URL" "$BUILD_DIR/src"

echo "[NexaTunes] Rebranding identifiers to NexaTunes (dev.nexa.nexatunes)..."
python3 - "$BUILD_DIR/src" <<'PY'
import pathlib, sys

root = pathlib.Path(sys.argv[1])

def rep(rel, old, new):
    p = root / rel
    s = p.read_text()
    assert old in s, f"{old!r} not found in {p}"
    p.write_text(s.replace(old, new))

rep("crates/ryotunesd/Cargo.toml", 'name = "ryotunesd"\npath = "src/main.rs"', 'name = "nexatunesd"\npath = "src/main.rs"')
rep("crates/ryotunes-cli/Cargo.toml", 'name = "ryotunes-cli"\npath = "src/main.rs"', 'name = "nexatunes-cli"\npath = "src/main.rs"')
rep("crates/sync-server/Cargo.toml", 'name = "ryotunes-sync"\npath = "src/main.rs"', 'name = "nexatunes-sync"\npath = "src/main.rs"')

rep("crates/ryotunesd/src/app.rs", 'const APP_ID: &str = "dev.ryoku.ryotunes";', 'const APP_ID: &str = "dev.nexa.nexatunes";')
rep("crates/ryotunesd/src/app.rs", 'data_dir.join("ryotunes.sqlite")', 'data_dir.join("nexatunes.sqlite")')

rep("crates/protocol/src/lib.rs", 'format!("ryotunes-{}"', 'format!("nexatunes-{}"')
rep("crates/protocol/src/lib.rs", 'dir.join("ryotunes").join("ryotunesd.sock")', 'dir.join("nexatunes").join("nexatunesd.sock")')

rep("crates/ryotunesd/src/main.rs", 'dir.join("ryotunesd.sock.lock")', 'dir.join("nexatunesd.sock.lock")')

rep("crates/ryotunesd/src/tray.rs", '"ryotunes".into()', '"nexatunes".into()')
rep("crates/ryotunesd/src/tray.rs", '"Ryotunes".into()', '"Nexatunes".into()')
rep("crates/ryotunesd/src/tray.rs", '"Show Ryotunes"', '"Show Nexatunes"')
rep("crates/ryotunesd/src/tray.rs", '"ryotunes-qml"', '"nexatunes-qml"')

rep("crates/core/src/media.rs", 'dbus_name: "ryotunes", display_name: "Ryotunes"', 'dbus_name: "nexatunes", display_name: "Nexatunes"')
rep("crates/spotify/src/stream.rs", 'runtime_dir().join("ryotunes")', 'runtime_dir().join("nexatunes")')
PY

echo "[NexaTunes] Compiling ($PROFILE) binaries..."
cargo build --release --locked \
    --manifest-path "$BUILD_DIR/src/Cargo.toml" \
    --package ryotunesd \
    --package ryotunes-cli \
    --package sync-server

echo "[NexaTunes] Installing precompiled binaries & runtime assets to $INSTALL_DIR..."
mkdir -p "$INSTALL_DIR/bin" "$INSTALL_DIR/systemd" "$INSTALL_DIR/desktop/icons/256x256/apps" "$APP_DIR"

install -m 755 "$BUILD_DIR/src/target/release/nexatunesd" "$INSTALL_DIR/bin/nexatunesd"
install -m 755 "$BUILD_DIR/src/target/release/nexatunes-cli" "$INSTALL_DIR/bin/nexatunes-cli"
install -m 755 "$BUILD_DIR/src/target/release/nexatunes-sync" "$INSTALL_DIR/bin/nexatunes-sync"

for dir in skins dict matugen; do
    if [[ -d "$BUILD_DIR/src/$dir" ]]; then
        rm -rf "$INSTALL_DIR/$dir"
        cp -a "$BUILD_DIR/src/$dir" "$INSTALL_DIR/$dir"
    fi
done

if [[ ! -d "$INSTALL_DIR/client" && -d "$BUILD_DIR/src/client" ]]; then
    cp -a "$BUILD_DIR/src/client" "$INSTALL_DIR/client"
    sed -i 's|/ryotunes/ryotunesd\.sock|/nexatunes/nexatunesd.sock|g' "$INSTALL_DIR/client/Daemon.qml" 2>/dev/null || true
    sed -i 's|/ryotunes/ryotunesd\.sock\.lock|/nexatunes/nexatunesd.sock.lock|g' "$INSTALL_DIR/client/pages/SettingsPage.qml" 2>/dev/null || true
fi

cat > "$INSTALL_DIR/bin/nexatunes-qml" <<EOF
#!/usr/bin/env bash
set -euo pipefail
exec qs -p "$INSTALL_DIR/client/shell.qml" "\$@"
EOF
chmod 755 "$INSTALL_DIR/bin/nexatunes-qml"

cat > "$INSTALL_DIR/bin/nexatunes" <<EOF
#!/usr/bin/env bash
set -euo pipefail

BASE_DIR="$INSTALL_DIR"
export PATH="\$BASE_DIR/bin:\$PATH"
SOCK="\${XDG_RUNTIME_DIR:-/tmp}/nexatunes/nexatunesd.sock"

if ! pgrep -x nexatunesd >/dev/null 2>&1; then
    rm -f "\$SOCK"
    setsid "\$BASE_DIR/bin/nexatunesd" >/dev/null 2>&1 &
    disown || true
    for _ in \$(seq 1 30); do
        [ -S "\$SOCK" ] && break
        sleep 0.1
    done
fi

exec qs -p "\$BASE_DIR/client/shell.qml" "\$@"
EOF
chmod 755 "$INSTALL_DIR/bin/nexatunes"

cat > "$INSTALL_DIR/systemd/nexatunesd.service" <<EOF
[Unit]
Description=Nexatunes playback daemon
After=graphical-session.target
Requires=nexatunesd.socket

[Service]
ExecStart=$INSTALL_DIR/bin/nexatunesd
Environment=RUST_LOG=warn
Restart=on-failure
RestartSec=2
EOF

cat > "$INSTALL_DIR/systemd/nexatunesd.socket" <<EOF
[Unit]
Description=Nexatunes playback daemon socket

[Socket]
ListenStream=%t/nexatunes/nexatunesd.sock
SocketMode=0600
DirectoryMode=0700

[Install]
WantedBy=sockets.target
EOF

cat > "$INSTALL_DIR/systemd/90-nexatunes.preset" <<EOF
enable nexatunesd.socket
EOF

if [[ -f "$BUILD_DIR/src/packaging/linux/ryotunes-256.png" ]]; then
    cp -f "$BUILD_DIR/src/packaging/linux/ryotunes-256.png" "$INSTALL_DIR/desktop/icons/256x256/apps/nexatunes.png"
elif [[ -f "$BUILD_DIR/src/src-tauri/icons/128x128.png" ]]; then
    cp -f "$BUILD_DIR/src/src-tauri/icons/128x128.png" "$INSTALL_DIR/desktop/icons/256x256/apps/nexatunes.png"
fi

cat > "$INSTALL_DIR/desktop/nexatunes.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Nexatunes
GenericName=Music Player
Comment=Nexa's main music app — discover, stream, and enjoy your music collection
Exec=$INSTALL_DIR/bin/nexatunes
Icon=$INSTALL_DIR/desktop/icons/256x256/apps/nexatunes.png
Terminal=false
Categories=AudioVideo;Audio;Music;Player;
Keywords=music;youtube;player;nexa;lyrics;quickshell;
StartupNotify=true
StartupWMClass=nexatunes
EOF
cp -f "$INSTALL_DIR/desktop/nexatunes.desktop" "$APP_DIR/nexatunes.desktop"

echo "[NexaTunes] Installed precompiled binaries to $INSTALL_DIR/bin/"
