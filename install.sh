#!/bin/bash
# 把程序放进“应用程序”并打开。不需要管理员密码；风扇控制组件在程序里点按钮安装。
set -euo pipefail
cd "$(dirname "$0")"
BIN=build/ThermalGuard.app/Contents/MacOS/ThermalGuard
# 没编译过，或源码比编译结果新，就重新编译
if [ ! -x "$BIN" ] || [ -n "$(find Sources Resources build.sh -type f -newer "$BIN" -print -quit)" ]; then ./build.sh; fi
DEST=/Applications/ThermalGuard.app
pkill -x ThermalGuard 2>/dev/null || true
for _ in $(seq 1 30); do pgrep -x ThermalGuard >/dev/null || break; sleep 0.2; done
rm -rf "$DEST"
cp -R build/ThermalGuard.app "$DEST"
open "$DEST" 2>/dev/null || { sleep 1; open "$DEST"; }   # 刚退出就重开，系统偶尔会报找不到进程
echo "已安装到 $DEST，看菜单栏右上角的温度图标"
