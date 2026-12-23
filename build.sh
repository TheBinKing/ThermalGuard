#!/bin/bash
# 编译守护进程、菜单栏程序和测试，产物在 build/
set -euo pipefail
cd "$(dirname "$0")"
OUT=build; TMP=$OUT/tmp; APP="$OUT/ThermalGuard.app"
mkdir -p "$TMP"
FLAGS=(-O -swift-version 5 -target arm64-apple-macosx14.0)
# 部分命令行工具里残留了一份重复的 module.modulemap，会让所有 Swift 编译失败。
# 这里用覆盖层把旧的那份遮住，不改系统文件。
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
swiftc "${FLAGS[@]}" Sources/Shared/Model.swift Sources/Shared/History.swift Tests/main.swift -o "$TMP/tests" & pids+=($!)
if ls Sources/App/*.swift >/dev/null 2>&1; then
  swiftc "${FLAGS[@]}" -parse-as-library Sources/Shared/*.swift Sources/App/*.swift -o "$TMP/ThermalGuard" & pids+=($!)
fi
for p in "${pids[@]}"; do wait "$p"; done
[ -f "$TMP/ThermalGuard" ] || exit 0
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$TMP/ThermalGuard" "$TMP/thermalguardd" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/helper.sh Resources/AppIcon.icns "$APP/Contents/Resources/"
xattr -cr "$APP"
codesign --force -s - "$APP/Contents/MacOS/thermalguardd"
codesign --force -s - "$APP"
echo "完成：$PWD/$APP"
