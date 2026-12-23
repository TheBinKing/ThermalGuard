#!/bin/bash
# Builds the daemon, the app and the tests into build/
set -euo pipefail
cd "$(dirname "$0")"
OUT=build; TMP=$OUT/tmp; APP="$OUT/ThermalGuard.app"
mkdir -p "$TMP"
FLAGS=(-O -swift-version 5 -target arm64-apple-macosx14.0)
# Some Command Line Tools installs keep a duplicate module.modulemap that breaks every Swift build.
# Hide the old copy with an overlay instead of changing system files.
D=/Library/Developer/CommandLineTools/usr/include/swift
if [ -f $D/module.modulemap ] && [ -f $D/bridging.modulemap ]; then
  : > "$TMP/empty.modulemap"
  cat > "$TMP/overlay.yaml" <<Y
{"version":0,"case-sensitive":"false","roots":[{"type":"directory","name":"$D","contents":[{"type":"file","name":"module.modulemap","external-contents":"$PWD/$TMP/empty.modulemap"}]}]}
Y
  FLAGS+=(-vfsoverlay "$TMP/overlay.yaml" -Xcc -ivfsoverlay -Xcc "$TMP/overlay.yaml")
fi
if [ ! -f Resources/AppIcon.icns ]; then
  swiftc "${FLAGS[@]}" Tools/icon.swift -o "$TMP/icon" && "$TMP/icon" "$TMP/AppIcon.iconset" && iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
fi
pids=()
swiftc "${FLAGS[@]}" Sources/Shared/*.swift Sources/Daemon/main.swift -o "$TMP/thermalguardd" & pids+=($!)
swiftc "${FLAGS[@]}" Sources/Shared/Model.swift Sources/Shared/History.swift Sources/App/Lang.swift Tests/main.swift -o "$TMP/tests" & pids+=($!)
if ls Sources/App/*.swift >/dev/null 2>&1; then
  swiftc "${FLAGS[@]}" -parse-as-library Sources/Shared/*.swift Sources/App/*.swift -o "$TMP/ThermalGuard" & pids+=($!)
fi
for p in "${pids[@]}"; do wait "$p"; done
[ -f "$TMP/ThermalGuard" ] || exit 0
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$TMP/ThermalGuard" "$TMP/thermalguardd" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp -R Resources/helper.sh Resources/AppIcon.icns Resources/*.lproj "$APP/Contents/Resources/"
xattr -cr "$APP"
codesign --force -s - "$APP/Contents/MacOS/thermalguardd"
codesign --force -s - "$APP"
echo "Built: $PWD/$APP"
