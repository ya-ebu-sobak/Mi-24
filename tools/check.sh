#!/usr/bin/env bash
# Проверка после импорта ресурсов в Godot 4.7 (Linux).
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_DATA_HOME="$tmp/data" XDG_CACHE_HOME="$tmp/cache" XDG_CONFIG_HOME="$tmp/config" MI24_TEST=1
timeout 90 godot --headless --quit-after 300 -s res://tests/campaign.gd >"$tmp/log" 2>&1 || { cat "$tmp/log"; exit 1; }
cat "$tmp/log"
if grep -q 'ERROR:' "$tmp/log"; then exit 1; fi
grep -qx CAMPAIGN_OK "$tmp/log"
