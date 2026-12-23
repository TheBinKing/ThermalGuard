#!/bin/bash
# 演练模式端到端测试：不写硬件，不需要 root。六组互不相干，同时跑。
cd "$(dirname "$0")/.."; D=$PWD/build/tmp/thermalguardd
T=$(mktemp -d /tmp/tg.XXXXXX); trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$T"' EXIT
q(){ python3 -c 'import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1]))' "$1" 2>/dev/null; }
ok(){ if [ "$2" = "$3" ]; then echo "通过  $1"; else echo "失败  $1（得到 $2，应为 $3）"; fi; }
begin(){ N=$1; shift; mkdir -p "$T/$N"; A="--socket $T/$N/s --state $T/$N"; "$D" --dry-run $A "$@" >>"$T/$N/log" 2>&1 & P=$!
  for _ in $(seq 1 100); do "$D" status $A >/dev/null && return; sleep 0.2; done; echo "失败  $N 启动超时"; exit 1; }
marker(){ [ -e "$T/$N/holding" ] && echo 有 || echo 无; }
main(){ begin main
  ok "默认不接管" "$($D status $A | q 'd["holding"]')" False
  ok "全速接管到最高转速" "$($D set full $A | q '(d["holding"], d["targetRPM"], d.get("error"))')" "(True, [5777, 5777], None)"
  ok "接管后留下标记" "$(marker)" 有
  $D set curve balanced $A >/dev/null; sleep 5
  ok "曲线转速在范围内且未误报冲突" "$($D status $A | q '(all(1350<=x<=5777 for x in d["targetRPM"]), d["conflict"])')" "(True, False)"
  ok "坏曲线被拒且原设置不变" "$(python3 - "$T/$N/s" <<'P' | q '(bool(d.get("error")), d["config"]["preset"])'
import socket,sys,json
s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.sendall(json.dumps({"cmd":"set","config":{"mode":"curve","preset":"x","curve":[{"temp":60,"pct":0},{"temp":90,"pct":10}]}}).encode()+b"\n"); print(s.recv(9999).decode())
P
)" "(True, 'balanced')"
  kill -9 $P; wait $P 2>/dev/null; ok "强杀后标记还在" "$(marker)" 有
  begin main; ok "重启后先交还" "$(grep -c '先交还风扇' "$T/$N/log")" 1
  ok "重启后恢复原模式" "$($D status $A | q '(d["config"]["mode"], d["holding"])')" "('curve', True)"
  ok "低功耗请求能通过" "$(python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.sendall(b"{\"cmd\":\"lowpower\",\"lowPower\":true}\n"); print(s.recv(9999).decode())' "$T/$N/s" | q 'd.get("error")')/$(grep -c '低功耗模式 开' "$T/$N/log")" "None/1"
  $D set auto $A >/dev/null; ok "切回自动即交还" "$($D status $A | q 'd["holding"]')/$(marker)" "False/无"
  $D set full $A >/dev/null; kill -TERM $P; wait $P; ok "正常停止会交还并清标记" "$?/$(marker)" "0/无"; }
refuse(){ begin refuse --fault refuse; $D set full $A >/dev/null
  ok "系统拒绝时报错并交还" "$($D status $A | q '(d["holding"], bool(d.get("error")))')/$(marker)" "(False, True)/无"; kill $P; }
override(){ begin override --fault override; $D set curve quiet $A >/dev/null; sleep 9
  ok "被别的程序抢风扇能发现" "$($D status $A | q 'd["conflict"]')" True; kill $P; }
locked(){ begin locked --fault locked; $D set full $A >/dev/null
  ok "被系统占着时显示正在接管" "$($D status $A | q '(d["holding"], d["taking"], d.get("error"))')/$(marker)" "(False, True, None)/有"; sleep 7
  ok "系统让出后接管成功" "$($D status $A | q '(d["holding"], d["taking"], d["targetRPM"], d.get("error"), d["conflict"])')" "(True, False, [5777, 5777], None, False)"
  $D set auto $A >/dev/null; ok "交还时收回让出请求" "$($D status $A | q '(d["holding"], d["taking"])')/$(marker)" "(False, False)/无"
  $D set full $A >/dev/null; kill -9 $P; wait $P 2>/dev/null; begin locked; ok "等待让出时被强杀，重启后先交还" "$(grep -c '先交还风扇' "$T/$N/log")" 1; kill $P; }
stuck(){ begin stuck --fault stuck; $D set full $A >/dev/null; sleep 10
  ok "系统一直不让出时报错并交还" "$($D status $A | q '(d["holding"], d["taking"], "没让出" in (d.get("error") or ""))')/$(marker)" "(False, False, True)/无"
  ok "失败后不反复折腾" "$(grep -c '请系统让出' "$T/$N/log")" 1; kill $P; }
retake(){ begin retake --fault retake; $D set full $A >/dev/null; sleep 21
  ok "接管后被抢回，能重新接管" "$($D status $A | q '(d["holding"], d.get("error"))')/$(grep -c '已接管风扇' "$T/$N/log")" "(True, None)/2"; kill $P; }
main & a=$!; refuse & b=$!; override & c=$!; locked & e=$!; stuck & f=$!; retake & g=$!; wait $a $b $c $e $f $g 2>/dev/null
