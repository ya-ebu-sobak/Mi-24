#!/bin/sh
# Сборка лаунчера Ми-24 под Windows (x64) из Linux/macOS.
# Требуется Go ( кросс-компиляция под windows/amd64 встроена ).
set -e
cd "$(dirname "$0")/../launcher"
GOOS=windows GOARCH=amd64 go build -trimpath -ldflags "-s -w -H windowsgui" -o Mi24-Launcher.exe .
echo "Готово: launcher/Mi24-Launcher.exe"
