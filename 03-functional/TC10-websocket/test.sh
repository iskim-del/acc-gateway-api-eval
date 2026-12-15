#!/usr/bin/env bash
# TC10 WebSocket. 기준: 업그레이드 성공, 장시간 연결 유지.
#  HOLD(기본 300초): 10초마다 메시지를 주고받는 활성 연결 유지
#  IDLE(기본 420초): 메시지 없는 유휴 연결이 언제 끊기는지 (기본값 vs streamIdleTimeout 1h)
cd "$(dirname "$0")" && source ../lib.sh
HOLD=${HOLD:-300}; IDLE=${IDLE:-420}
WS="python3 ../tools/wsclient.py"
TMP=$(mktemp -d); trap 'rm -rf $TMP' EXIT
res() { grep '^RESULT' "$1" | sed 's/^RESULT //'; }
val() { res "$1" | tr ' ' '\n' | awk -F= -v k="$2" '$1==k{print $2}'; }

step "적용"
kubectl apply -f manifest.yaml
wait_route tc10 && wait_route tc10-long
wait_code tc10.gw-test.local /healthz 200; wait_code tc10-long.gw-test.local /healthz 200
info "BackendTrafficPolicy tc10-long: $(pstatus backendtrafficpolicy tc10-long)"

step "업그레이드·에코"
$WS $GW_IP 31080 tc10.gw-test.local --count 100 > $TMP/basic 2>&1
check "HTTP 업그레이드 101" 101 "$(val $TMP/basic upgrade)"
check "메시지 100개 에코" 100/100 "$(val $TMP/basic echo_ok)"
$WS $GW_IP 31443 tc10.gw-test.local --tls --count 10 > $TMP/wss 2>&1
check "WSS(https 리스너) 101" 101 "$(val $TMP/wss upgrade)"
check "WSS 메시지 10개 에코" 10/10 "$(val $TMP/wss echo_ok)"

step "장시간 연결 (병렬: 활성 ${HOLD}s, 유휴 최대 ${IDLE}s × 기본값/1h)"
$WS $GW_IP 31080 tc10.gw-test.local --hold $HOLD --every 10 > $TMP/hold 2>&1 &
$WS $GW_IP 31080 tc10.gw-test.local --idle $IDLE > $TMP/idle-default 2>&1 &
$WS $GW_IP 31080 tc10-long.gw-test.local --idle $IDLE > $TMP/idle-long 2>&1 &
wait
info "활성: $(res $TMP/hold)"
HO=$(val $TMP/hold hold_ok); [ -n "$HO" ] || HO="연결끊김"
check "활성 연결 ${HOLD}s 동안 메시지 모두 성공" "$((HOLD/10))/$((HOLD/10))" "$HO"
info "유휴(기본값): $(res $TMP/idle-default)"
info "유휴(streamIdleTimeout 1h): $(res $TMP/idle-long)"
check "streamIdleTimeout 1h: ${IDLE}s 유휴 후에도 연결 유지·에코" True "$(val $TMP/idle-long after_idle_echo)"

summary
