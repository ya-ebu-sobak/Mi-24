#!/usr/bin/env bash
# Проверки после импорта ресурсов в Godot 4.7 (Linux).
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache"

# Изолированные просмотры не импортируются при сборке основной игры.
for config in studies/*/project.godot; do
    [ -f "$config" ] || continue
    dir=${config%/*}
    echo "Проверка $dir"
    export XDG_DATA_HOME="$tmp/studies"
    timeout 90 godot --headless --path "$dir" --import >"$tmp/study" 2>&1 || { cat "$tmp/study"; exit 1; }
    timeout 45 godot --headless --path "$dir" --quit-after 300 -s res://check.gd >>"$tmp/study" 2>&1 || { cat "$tmp/study"; exit 1; }
    if grep -q 'ERROR:' "$tmp/study" || ! grep -qx STUDY_OK "$tmp/study"; then cat "$tmp/study"; exit 1; fi
    grep -E '^(STUDY_OK|Модель )' "$tmp/study"
done

# Каждый тест получает пустой каталог сохранений, даже если предыдущий оставил файлы.
run_check() {
    local test_name=$1 marker=$2
    shift 2
    echo "Проверка $test_name $*"
    XDG_DATA_HOME=$(mktemp -d "$tmp/$test_name.XXXXXX")
    export XDG_DATA_HOME
    export MI24_TEST_DIR="$XDG_DATA_HOME"
    local frames=300
    # Число кадров без графики меняется, пока ждём загрузку или ответ второго участника.
    case "$test_name" in
        showroom|source_models|coop_lobby|scenic|atlas_menu|atlas_search|planning_geography|arena_menu|arena_link|arena_frame|arena_session|arena_pair|courier_view|courier_audio) frames=4000 ;;
    esac
    timeout 90 godot --headless --quit-after "$frames" -s "res://tests/$test_name.gd" -- "$@" >"$tmp/log" 2>&1 || { cat "$tmp/log"; exit 1; }
    cat "$tmp/log"
    if grep -q 'ERROR:' "$tmp/log"; then exit 1; fi
    if [ "$test_name" = coop_lobby ] && grep -q 'above the MTU' "$tmp/log"; then exit 1; fi
    grep -qx "$marker" "$tmp/log"
}

MI24_TEST=1 run_check campaign CAMPAIGN_OK
run_check factions FACTIONS_OK
run_check campaign_profiles CAMPAIGN_PROFILES_OK
run_check save_integrity SAVE_OK
run_check campaign_guard GUARD_OK
run_check training_flights TRAINING_OK
run_check training_flights TRAINING_OK --training-flights
run_check training_traffic TRAFFIC_OK
run_check courier_route COURIER_ROUTE_OK
run_check courier_surface COURIER_SURFACE_OK
run_check courier_audio COURIER_AUDIO_OK
run_check courier_view COURIER_VIEW_OK
run_check showroom SHOWROOM_OK
run_check registered REGISTERED_OK
run_check source_models SOURCES_OK --require-models
run_check relief RELIEF_OK
run_check overview OVERVIEW_OK
run_check balkans BALKANS_OK
run_check scenic SCENIC_OK
run_check atlas_menu ATLAS_MENU_OK
run_check places PLACES_OK
run_check atlas_labels ATLAS_LABELS_OK
run_check atlas_search ATLAS_SEARCH_OK
run_check planning_geography PLAN_GEOGRAPHY_OK
run_check arena_flight ARENA_FLIGHT_OK
run_check arena_vista ARENA_VISTA_OK
run_check arena_shore ARENA_SHORE_OK
run_check arena_traffic ARENA_TRAFFIC_OK
run_check arena_menu ARENA_MENU_OK
run_check arena_link ARENA_LINK_OK
run_check arena_frame ARENA_FRAME_OK
run_check arena_session ARENA_SESSION_OK
run_check arena_pair ARENA_PAIR_OK
run_check planning_clock PLANNING_OK --training-flights
run_check planning_return PLANNING_RETURN_OK
run_check snapshot_transport SNAPSHOT_OK
run_check menu_navigation NAVIGATION_OK
run_check menu_idle IDLE_OK
run_check settings_panel SETTINGS_OK
run_check lobby_fields LOBBY_FIELDS_OK
run_check coop_lobby LOBBY_OK
run_check delete_campaign DELETE_OK
run_check height_grid GRID_OK --expect-grid
run_check terrain_cache TERRAIN_CACHE_OK --expect-grid
run_check terrain_interrupt INTERRUPT_OK
run_check groves GROVES_OK
run_check daylight DAYLIGHT_OK
run_check daylight DAYLIGHT_OK --no-clouds --simple-ground --simple-trees --simple-water
run_check daylight DAYLIGHT_OK --no-clouds --simple-buildings
run_check terrain_interrupt INTERRUPT_OK --simple-buildings --simple-trees
run_check terrain_interrupt INTERRUPT_OK --simple-ground
run_check road_surface ROAD_OK --expect-grid
run_check road_height ROAD_HEIGHT_OK
run_check split_loading SPLIT_LOADING_OK
run_check split_preview SPLIT_PREVIEW_OK --split-preview=user://missing.hgt
run_check observer_stream OBSERVER_OK
run_check panel_surface SURFACE_OK
run_check panel_resources RESOURCES_OK
run_check panel_resources RESOURCES_OK --flight-display
run_check cockpit_map COCKPIT_MAP_OK --flight-display
run_check controller CONTROLLER_OK
run_check planning_input PLANNING_INPUT_OK --flight-display
run_check panel_resources RESOURCES_OK --original-panel --flight-display
run_check bezels BEZELS_OK
run_check bezels BEZELS_OK --original-panel
run_check scenery SCENERY_OK --original-panel --flight-display
run_check scenery SCENERY_OK
run_check scenery SCENERY_OK --flight-display
run_check scenery SCENERY_OK --no-clouds --simple-water --simple-ground --simple-smoke --original-panel
run_check smoke SMOKE_OK
run_check session SESSION_OK 2
