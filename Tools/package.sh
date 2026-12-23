#!/bin/bash
# 把程序打成 dmg，放在 dist/。不带参数时先编译；也可以指定一个编译好的 .app。
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${1:-}"
[ -n "$APP" ] || { ./build.sh; APP=build/ThermalGuard.app; }
VER=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
codesign --verify --deep --strict "$APP"
STAGE=$(mktemp -d); mkdir "$STAGE/dmg"; trap 'rm -rf "${STAGE:?}"' EXIT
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
# hdiutil 偶尔会一直卡住（带 -quiet 时尤其容易），所以限时 40 秒，卡住就重来，最多三次
made=
for try in 1 2 3; do
  hdiutil create -volname "ThermalGuard $VER" -srcfolder "$STAGE/dmg" -srcowners off -fs HFS+ -format UDZO "$STAGE/out$try.dmg" >/dev/null & pid=$!
  for _ in $(seq 1 80); do kill -0 $pid 2>/dev/null || break; sleep 0.5; done
  if kill -0 $pid 2>/dev/null; then echo "第 $try 次卡住，重试" >&2; kill -9 $pid; wait $pid 2>/dev/null || true; continue; fi
  if wait $pid; then made="$STAGE/out$try.dmg"; break; fi
done
[ -n "$made" ] || { echo "制作 dmg 失败" >&2; exit 1; }
mkdir -p dist; OUT="dist/ThermalGuard-$VER.dmg"; cp -X "$made" "$OUT"
(cd dist && shasum -a 256 ThermalGuard-*.dmg > SHA256SUMS.txt)
echo "完成：$OUT"
