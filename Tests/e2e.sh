#!/bin/bash
# End-to-end tests in dry-run mode: no hardware writes, no root. The six groups are independent and run in parallel.
# Quoted Chinese text matches messages in the component log.
cd "$(dirname "$0")/.."; D=$PWD/build/tmp/thermalguardd
T=$(mktemp -d /tmp/tg.XXXXXX); trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$T"' EXIT
q(){ python3 -c 'import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1]))' "$1" 2>/dev/null; }
ok(){ if [ "$2" = "$3" ]; then echo "PASS  $1"; else echo "FAIL  $1 (got $2, expected $3)"; fi; }
begin(){ N=$1; shift; mkdir -p "$T/$N"; A="--socket $T/$N/s --state $T/$N"; "$D" --dry-run $A "$@" >>"$T/$N/log" 2>&1 & P=$!
  for _ in $(seq 1 100); do "$D" status $A >/dev/null && return; sleep 0.2; done; echo "FAIL  $N start timed out"; exit 1; }
marker(){ [ -e "$T/$N/holding" ] && echo yes || echo no; }
main(){ begin main
  ok "does not take over by default" "$($D status $A | q 'd["holding"]')" False
  ok "full speed takes over at maximum RPM" "$($D set full $A | q '(d["holding"], d["targetRPM"], d.get("error"))')" "(True, [5777, 5777], None)"
  ok "marker exists after takeover" "$(marker)" yes
  $D set curve balanced $A >/dev/null; sleep 5
  ok "curve speed is in range with no false conflict" "$($D status $A | q '(all(1350<=x<=5777 for x in d["targetRPM"]), d["conflict"])')" "(True, False)"
  ok "invalid curve is rejected and settings are kept" "$(python3 - "$T/$N/s" <<'P' | q '(bool(d.get("error")), d["config"]["preset"])'
import socket,sys,json
s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.sendall(json.dumps({"cmd":"set","config":{"mode":"curve","preset":"x","curve":[{"temp":60,"pct":0},{"temp":90,"pct":10}]}}).encode()+b"\n"); print(s.recv(9999).decode())
P
)" "(True, 'balanced')"
  kill -9 $P; wait $P 2>/dev/null; ok "marker survives a kill" "$(marker)" yes
  begin main; ok "releases first after restart" "$(grep -c '先交还风扇' "$T/$N/log")" 1
  ok "restores the previous mode after restart" "$($D status $A | q '(d["config"]["mode"], d["holding"])')" "('curve', True)"
  ok "Low Power Mode request is accepted" "$(python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.sendall(b"{\"cmd\":\"lowpower\",\"lowPower\":true}\n"); print(s.recv(9999).decode())' "$T/$N/s" | q 'd.get("error")')/$(grep -c '低功耗模式 开' "$T/$N/log")" "None/1"
  $D set auto $A >/dev/null; ok "switching to auto releases the fans" "$($D status $A | q 'd["holding"]')/$(marker)" "False/no"
  $D set full $A >/dev/null; kill -TERM $P; wait $P; ok "normal stop releases the fans and clears the marker" "$?/$(marker)" "0/no"; }
refuse(){ begin refuse --fault refuse; $D set full $A >/dev/null
  ok "reports an error and releases when rejected" "$($D status $A | q '(d["holding"], bool(d.get("error")))')/$(marker)" "(False, True)/no"; kill $P; }
override(){ begin override --fault override; $D set curve quiet $A >/dev/null; sleep 9
  ok "detects another app changing the fans" "$($D status $A | q 'd["conflict"]')" True; kill $P; }
locked(){ begin locked --fault locked; $D set full $A >/dev/null
  ok "shows takeover in progress while macOS holds the fans" "$($D status $A | q '(d["holding"], d["taking"], d.get("error"))')/$(marker)" "(False, True, None)/yes"; sleep 7
  ok "takes over after macOS yields" "$($D status $A | q '(d["holding"], d["taking"], d["targetRPM"], d.get("error"), d["conflict"])')" "(True, False, [5777, 5777], None, False)"
  $D set auto $A >/dev/null; ok "withdraws the yield request on release" "$($D status $A | q '(d["holding"], d["taking"])')/$(marker)" "(False, False)/no"
  $D set full $A >/dev/null; kill -9 $P; wait $P 2>/dev/null; begin locked; ok "killed while waiting: releases first after restart" "$(grep -c '先交还风扇' "$T/$N/log")" 1; kill $P; }
stuck(){ begin stuck --fault stuck; $D set full $A >/dev/null; sleep 10
  ok "reports an error and releases when macOS never yields" "$($D status $A | q '(d["holding"], d["taking"], "没让出" in (d.get("error") or ""))')/$(marker)" "(False, False, True)/no"
  ok "does not keep retrying after a failure" "$(grep -c '请系统让出' "$T/$N/log")" 1; kill $P; }
retake(){ begin retake --fault retake; $D set full $A >/dev/null; sleep 21
  ok "takes over again after losing the fans" "$($D status $A | q '(d["holding"], d.get("error"))')/$(grep -c '已接管风扇' "$T/$N/log")" "(True, None)/2"; kill $P; }
main & a=$!; refuse & b=$!; override & c=$!; locked & e=$!; stuck & f=$!; retake & g=$!; wait $a $b $c $e $f $g 2>/dev/null
