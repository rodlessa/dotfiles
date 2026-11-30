#!/bin/bash
# ~/.config/waywallen/theme-watch.sh
#
# Listens for Waywallen's CurrentWallpaperId D-Bus property change,
# resolves the ID to a file path via its sqlite library, and regenerates
# the Quickshell color theme (matugen or pywal) from the new wallpaper.
#
# Requires: busctl (systemd), jq, sqlite3, and matugen or wal in PATH.
#
# Run persistently, e.g. as a systemd --user service or an exec-once
# line in your compositor config:
#   exec-once = ~/.config/waywallen/theme-watch.sh

set -uo pipefail

DB="$HOME/.local/share/waywallen/waywallen-v2.db"
BUS_NAME="org.waywallen.waywallen.Daemon"
OBJ_PATH="/org/waywallen/waywallen/Daemon"

apply_theme() {
    local wallpaper="$1"
    if [[ ! -f "$wallpaper" ]]; then
        echo "theme-watch: resolved path doesn't exist: $wallpaper" >&2
        return 1
    fi

    echo "theme-watch: applying theme from $wallpaper"

    if command -v matugen &>/dev/null; then
        # matugen >= 4 needs an explicit source-color preference when no
        # terminal is attached (systemd); "darkness" keeps the scheme dark.
        matugen image "$wallpaper" --prefer darkness --config ~/.config/matugen/config.toml
    elif command -v wal &>/dev/null; then
        wal -i "$wallpaper" -n -q
    else
        echo "theme-watch: neither matugen nor wal found in PATH" >&2
        return 1
    fi

    # Uncomment if your Quickshell config doesn't auto-reload via FileView:
    # pkill -SIGUSR1 quickshell 2>/dev/null || true
}

resolve_path() {
    local id="$1"
    local row type full_path full_preview

    row=$(sqlite3 -readonly -separator '|' "$DB" "
        SELECT item.type,
               library.path || '/' || item.path,
               CASE WHEN item.preview_path IS NOT NULL
                    THEN library.path || '/' || item.preview_path
                    ELSE NULL END
        FROM item JOIN library ON item.library_id = library.id
        WHERE item.id = $id;
    " 2>/dev/null)

    IFS='|' read -r type full_path full_preview <<<"$row"

    if [[ "$type" == "image" ]]; then
        echo "$full_path"
    elif [[ -n "$full_preview" ]]; then
        # video/scene wallpapers: fall back to the static preview thumbnail
        echo "$full_preview"
    fi
}

# GIF thumbnails work in some matugen/pywal builds but not reliably.
# If ffmpeg is available, grab a single frame as a PNG instead.
normalize_source() {
    local src="$1"
    if [[ "$src" == *.gif ]] && command -v ffmpeg &>/dev/null; then
        local tmp="/tmp/waywallen-theme-frame.png"
        ffmpeg -y -loglevel error -i "$src" -vframes 1 "$tmp" && echo "$tmp" || echo "$src"
    else
        echo "$src"
    fi
}

echo "theme-watch: listening for wallpaper changes on $BUS_NAME..."

busctl --user monitor --json=short "$BUS_NAME" 2>/dev/null | while IFS= read -r line; do
    # Only care about PropertiesChanged signals carrying CurrentWallpaperId
    id=$(jq -r 'select(.member == "PropertiesChanged")
                | .payload.data[1].CurrentWallpaperId.data // empty' <<<"$line" 2>/dev/null)

    if [[ -n "$id" ]]; then
        path=$(resolve_path "$id")
        if [[ -n "$path" ]]; then
            source_img=$(normalize_source "$path")
            apply_theme "$source_img"
        else
            echo "theme-watch: no path found in db for id=$id" >&2
        fi
    fi
done
