#!/usr/bin/env bash
# Godot может завершить импорт с кодом 0 даже при ошибке скрипта.
set -euo pipefail
cd "$(dirname "$0")/.."
log=$(mktemp)
trap 'rm -f -- "$log"' EXIT
godot --headless --import 2>&1 | tee "$log"
if grep -q 'ERROR:' "$log"; then exit 1; fi
