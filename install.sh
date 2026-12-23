#!/bin/bash
# Copies the app to Applications and opens it. No administrator password needed; fan control is installed from within the app.
set -euo pipefail
cd "$(dirname "$0")"
BIN=build/ThermalGuard.app/Contents/MacOS/ThermalGuard
# Rebuild if there is no build yet or the source is newer
if [ ! -x "$BIN" ] || [ -n "$(find Sources Resources build.sh -type f -newer "$BIN" -print -quit)" ]; then ./build.sh; fi
DEST=/Applications/ThermalGuard.app
pkill -x ThermalGuard 2>/dev/null || true
for _ in $(seq 1 30); do pgrep -x ThermalGuard >/dev/null || break; sleep 0.2; done
rm -rf "$DEST"
cp -R build/ThermalGuard.app "$DEST"
open "$DEST" 2>/dev/null || { sleep 1; open "$DEST"; }   # Reopening right after quitting occasionally fails with "process not found"
echo "Installed to $DEST. Look for the temperature icon in the menu bar."
