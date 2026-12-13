#!/usr/bin/env bash
# Godot может завершить импорт с кодом 0 даже при ошибке скрипта.
set -euo pipefail
cd "$(dirname "$0")/.."
log=$(mktemp)
trap 'rm -f -- "$log"' EXIT
godot --headless --import 2>&1 | tee "$log"
if grep -q 'ERROR:' "$log"; then exit 1; fi

# Один расчёт постоянной сетки перед проверками и экспортом.
timeout 90 godot --headless --quit-after 300 -s res://tools/bake_heights.gd 2>&1 | tee "$log"
if grep -q 'ERROR:' "$log"; then exit 1; fi
grep -qx HEIGHTS_OK "$log"
