#!/usr/bin/env bash
# NEXA Profile Picture Manager
# Fast raster profile picture shared across Profile Settings, Lock Screens, and SDDM.

set -uo pipefail

CONFIG_DIR="$HOME/.config/nexa/config"
AVATAR_FILE="$CONFIG_DIR/avatar.png"
AVATAR_JSON="$CONFIG_DIR/avatar.json"
CACHE_AVATAR="$HOME/.cache/current_avatar"
FACE_FILE="$HOME/.face"

write_json() {
    local path="$1"
    local ts
    ts=$(date +%s%3N 2>/dev/null || date +%s)
    printf '{"path":"%s","updated":%s}\n' "$path" "$ts" > "$AVATAR_JSON"
}

set_avatar() {
    local chosen="${1:-}"
    if [ -z "$chosen" ] || [ ! -f "$chosen" ]; then
        echo "Error: Image file not found: $chosen" >&2
        exit 1
    fi

    mkdir -p "$CONFIG_DIR" "$HOME/.cache"
    rm -f "$HOME/.config/nexa"/avatar.* 2>/dev/null || true

    if command -v ffmpeg >/dev/null 2>&1; then
        if ! ffmpeg -y -loglevel error -i "$chosen" \
            -vf "scale='min(512,iw)':'min(512,ih)':force_original_aspect_ratio=decrease" \
            "$AVATAR_FILE" 2>/dev/null; then
            cp -f "$chosen" "$AVATAR_FILE"
        fi
    else
        cp -f "$chosen" "$AVATAR_FILE"
    fi

    cp -f "$AVATAR_FILE" "$CACHE_AVATAR"
    cp -f "$AVATAR_FILE" "$FACE_FILE"
    write_json "$AVATAR_FILE"
    echo "$AVATAR_FILE"
}

clear_avatar() {
    mkdir -p "$CONFIG_DIR"
    rm -f "$AVATAR_FILE" "$CACHE_AVATAR" "$FACE_FILE" "$HOME/.config/nexa"/avatar.* 2>/dev/null || true
    write_json ""
}

pick_avatar() {
    local picked=""
    if command -v zenity >/dev/null 2>&1; then
        picked=$(zenity --file-selection --title="Choose Profile Picture" \
            --file-filter="Images | *.png *.jpg *.jpeg *.webp *.bmp" 2>/dev/null || true)
    elif command -v kdialog >/dev/null 2>&1; then
        picked=$(kdialog --getopenfilename "$HOME/Pictures" "Image files (*.png *.jpg *.jpeg *.webp *.bmp)" 2>/dev/null || true)
    fi

    if [ -n "$picked" ] && [ -f "$picked" ]; then
        set_avatar "$picked"
    fi
}

case "${1:-}" in
    set)
        set_avatar "${2:-}"
        ;;
    pick)
        pick_avatar
        ;;
    clear|remove)
        clear_avatar
        ;;
    get)
        for f in "$AVATAR_FILE" "$CACHE_AVATAR" "$FACE_FILE"; do
            if [ -f "$f" ]; then
                echo "$f"
                exit 0
            fi
        done
        ;;
    *)
        echo "NEXA Profile Picture Manager"
        echo "  nexa-avatar pick           Open file picker to choose a profile picture"
        echo "  nexa-avatar set <path>     Set profile picture from an image file"
        echo "  nexa-avatar clear          Remove profile picture"
        echo "  nexa-avatar get            Print current profile picture path"
        ;;
esac
