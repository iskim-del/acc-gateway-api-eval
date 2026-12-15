#!/usr/bin/env bash
# TC10 추가 실험: 설정 변경 시 기존 장시간 연결(WebSocket)·keep-alive HTTP 연결이 끊기는지.
# 1차 실행에서 Gateway 리스너 추가(http-pp) 시점에 WebSocket 3개가 동시에 끊겨서 원인을 분리 확인한다.
#  t=20s  ① HTTPRoute 추가        (Route 변경)
#  t=60s  ② ClientTrafficPolicy 적용 (http 리스너 변경)
#  t=100s ③ ClientTrafficPolicy 삭제 (http 리스너 변경)   — ONLY_APPLY=1 이면 ③ 생략 (②만의 영향 확인)
cd "$(dirname "$0")" && source ../lib.sh
build_hitter
TMP=$(mktemp -d); trap 'rm -rf $TMP' EXIT
kubectl delete -f listener-change-route.yaml -f listener-change-ctp.yaml --ignore-not-found >/dev/null; sleep 5

T0=$(date +%s)
ts() { echo "$(( $(date +%s) - T0 ))s"; }
for i in 1 2 3; do python3 ../tools/wsclient.py $GW_IP 31080 tc10-long.gw-test.local --hold 140 --every 2 > $TMP/ws$i 2>&1 & done
$HITTER -url "$GW/" -host tc10.gw-test.local -c 4 -i 20ms -d 145s > $TMP/hit 2>&1 &

sleep 20;  echo "  [$(ts)] ① Route 추가";      kubectl apply -f listener-change-route.yaml >/dev/null
sleep 40;  echo "  [$(ts)] ② CTP 적용(http 리스너 변경)"; kubectl apply -f listener-change-ctp.yaml >/dev/null
for i in $(seq 20); do s=$(pstatus clienttrafficpolicy tc10-listener-change); [[ "$s" == *Accepted=True* ]] && break; sleep 1; done; echo "  [$(ts)] CTP status: $s"
if [ "${ONLY_APPLY:-0}" = 1 ]; then wait; kubectl delete -f listener-change-ctp.yaml >/dev/null
else sleep 35;  echo "  [$(ts)] ③ CTP 삭제";      kubectl delete -f listener-change-ctp.yaml >/dev/null; wait; fi
for i in 1 2 3; do echo "  ws$i: $(grep RESULT $TMP/ws$i)"; done
cat $TMP/hit
kubectl delete -f listener-change-route.yaml >/dev/null
