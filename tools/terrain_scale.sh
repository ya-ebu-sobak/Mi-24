#!/usr/bin/env bash
# Сравнить три размера карты в изолированной копии. Исходники и сохранения игры не меняются.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_DATA_HOME="$tmp/data" XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache"
echo 'config_version=5' > "$tmp/project.godot"
cp world.gd terrain_cache.gd terrain_batch.gd scenery.gd landscape.gdshader height_grid.gd road_mesh.gd road_cache.gd road.gdshader tests/terrain_scale.gd "$tmp/"
mkdir -p "$tmp/assets/scenery"
cp assets/scenery/*.gd assets/scenery/*.gdshader assets/scenery/*.png "$tmp/assets/scenery/"
for factor in 1 2 4; do
    # Одинаковый шаг сетки и размер участка при любом масштабе.
    sed -E "s/^const SIZE := 24000.0 /const SIZE := $((24000 * factor)).0 /;s/^const GRID_N := 420 /const GRID_N := $((420 * factor)) /" terrain.gd > "$tmp/terrain.gd"
    sed "s/^const CHUNKS := 6$/const CHUNKS := $((6 * factor))/" terrain_mesh.gd > "$tmp/terrain_mesh.gd"
    if [ "$factor" = 1 ]; then
        # Атласы домов и деревьев импортируем один раз в этой копии.
        timeout 90 godot --headless --path "$tmp" --import > "$tmp/log" 2>&1 || { cat "$tmp/log"; exit 1; }
        if grep -q 'ERROR:' "$tmp/log"; then cat "$tmp/log"; exit 1; fi
    fi
    timeout 180 godot --headless --path "$tmp" -s terrain_scale.gd -- "$factor" > "$tmp/log" 2>&1 || { cat "$tmp/log"; exit 1; }
    cat "$tmp/log"
    if grep -q 'ERROR:' "$tmp/log"; then exit 1; fi
    grep -qx SCALE_OK "$tmp/log"
done
