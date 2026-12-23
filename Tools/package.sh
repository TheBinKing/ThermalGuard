#!/bin/bash
# 把程序打成 dmg，放在 dist/。不带参数时先编译；也可以指定一个编译好的 .app。
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${1:-}"
[ -n "$APP" ] || { ./build.sh; APP=build/ThermalGuard.app; }
VER=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
codesign --verify --deep --strict "$APP"
STAGE=$(mktemp -d); mkdir "$STAGE/dmg"; trap 'hdiutil detach -force "$STAGE/mnt" >/dev/null 2>&1 || true; rm -rf "${STAGE:?}"' EXIT
ditto --norsrc --noextattr "$APP" "$STAGE/dmg/ThermalGuard.app"
ln -s /Applications "$STAGE/dmg/应用程序"
cat > "$STAGE/dmg/安装说明.txt" <<T
散热管家 $VER

1. 把 ThermalGuard 拖到旁边的“应用程序”。
2. 第一次打开会被系统拦住：到“系统设置 → 隐私与安全性”，点“仍要打开”。
3. 要调风扇，在程序里点安装控制组件的按钮，并输入管理员密码。
4. 卸载时先在程序里卸载控制组件，再删程序。

只在 MacBook Pro 16 寸 M4 Pro 上完整验证过。没有风扇的 Mac 和 M3 系列请不要安装风扇控制组件。
T
# 不用 `hdiutil create -srcfolder`：它经常一直卡住，在云端也一样。改成建空盘、挂载、拷入、压缩。
MNT="$STAGE/mnt"; mkdir "$MNT"
hdiutil create -size 40m -fs HFS+ -volname "ThermalGuard $VER" "$STAGE/rw.dmg" >/dev/null
hdiutil attach -nobrowse -noautoopen -mountpoint "$MNT" "$STAGE/rw.dmg" >/dev/null
ditto --norsrc --noextattr "$STAGE/dmg" "$MNT"
rm -rf "${MNT:?}/.fseventsd" "${MNT:?}/.Trashes"
for _ in 1 2 3 4 5; do hdiutil detach "$MNT" >/dev/null 2>&1 && break; sleep 1; done
hdiutil convert "$STAGE/rw.dmg" -format UDZO -o "$STAGE/out.dmg" >/dev/null
mkdir -p dist; OUT="dist/ThermalGuard-$VER.dmg"; cp -X "$STAGE/out.dmg" "$OUT"
(cd dist && shasum -a 256 ThermalGuard-*.dmg > SHA256SUMS.txt)
echo "完成：$OUT"
