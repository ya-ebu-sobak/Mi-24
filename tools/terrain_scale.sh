#!/usr/bin/env bash
# Сравнить две площади в изолированной копии. Исходники и сохранения игры не меняются.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_DATA_HOME="$tmp/data" XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache"
echo 'config_version=5' > "$tmp/project.godot"
cp world.gd terrain.gd scenery.gd tests/terrain_scale.gd "$tmp/"
for factor in 1 2; do
    if [ "$factor" = 2 ]; then
        # Удваиваем сторону, сохраняя размер участка и шаг сетки.
        sed -i 's/^const SIZE := 24000\.0 /const SIZE := 48000.0 /;s/^const GRID_N := 420 /const GRID_N := 840 /' "$tmp/terrain.gd"
        sed -i 's/^const CHUNKS := 6$/const CHUNKS := 12/' "$tmp/world.gd"
    fi
    timeout 180 godot --headless --path "$tmp" -s terrain_scale.gd -- "$factor" > "$tmp/log" 2>&1 || { cat "$tmp/log"; exit 1; }
    cat "$tmp/log"
    if grep -q 'ERROR:' "$tmp/log"; then exit 1; fi
    grep -qx SCALE_OK "$tmp/log"
done
