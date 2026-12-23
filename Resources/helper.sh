#!/bin/bash
# Runs as root to install or uninstall the fan control component. Called by a button in the app; can also be run with sudo.
# Messages are bilingual because the app shows them in its interface.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
LABEL=local.thermalguard.daemon
BIN=/Library/PrivilegedHelperTools/$LABEL
PLIST=/Library/LaunchDaemons/$LABEL.plist
STATE="/Library/Application Support/ThermalGuard"
[ "$(id -u)" = 0 ] || { echo "需要管理员权限 (administrator rights required)" >&2; exit 1; }

stop() {  # A normal stop lets the daemon return the fans to macOS first
  launchctl bootout "system/$LABEL" 2>/dev/null || true
  for _ in $(seq 1 50); do launchctl print "system/$LABEL" >/dev/null 2>&1 || return 0; sleep 0.1; done
}

case "${1:-}" in
install)
  OWNER="${2:?缺少用户 ID (missing user ID)}"
  [[ "$OWNER" =~ ^[0-9]+$ ]] || { echo "用户 ID 不合法 (invalid user ID)" >&2; exit 1; }
  SRC="$(cd "$(dirname "$0")/../MacOS" && pwd)/thermalguardd"
  stop
  install -d -o root -g wheel -m 1755 /Library/PrivilegedHelperTools
  install -d -o root -g wheel -m 755 "$STATE"
  install -o root -g wheel -m 755 "$SRC" "$BIN"
  echo "$OWNER" > "$STATE/owner"; chmod 644 "$STATE/owner"
  cat > "$PLIST" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$BIN</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>3</integer>
  <key>StandardOutPath</key><string>$STATE/daemon.log</string>
  <key>StandardErrorPath</key><string>$STATE/daemon.log</string>
</dict></plist>
P
  chown root:wheel "$PLIST"; chmod 644 "$PLIST"
  launchctl bootstrap system "$PLIST"
  echo "已安装 (installed)" ;;
uninstall)
  stop
  rm -f "$PLIST" "$BIN" /var/run/thermalguard.sock
  rm -f "$STATE/owner" "$STATE/config.json" "$STATE/holding" "$STATE/daemon.log"
  rmdir "$STATE" 2>/dev/null || true
  echo "已卸载 (uninstalled)" ;;
*) echo "用法 (usage): helper.sh install <user ID> | uninstall" >&2; exit 2 ;;
esac
