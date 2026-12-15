#!/usr/bin/env bash
# TC05 가중치 라우팅 90/10. 기준: 1000회 요청 시 분포 오차 ±5%p 이내 (canary 50~150건).
cd "$(dirname "$0")" && source ../lib.sh
H=tc05.gw-test.local
N=${N:-1000}

step "적용"
kubectl apply -f manifest.yaml
kubectl -n $NS rollout status deploy/echo-canary --timeout=120s
wait_route tc05 && wait_code $H / 200 || fail "반영 대기 시간 초과"
sleep 3

count() { # $1: 추가 curl 옵션 설명, 나머지: curl 옵션
  local label=$1; shift
  local main=0 canary=0 other=0 p
  for i in $(seq $N); do
    p=$(curl -s -o /dev/null -D - -m 5 -H "Host: $H" "$@" "$GW/" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-pod"{print $2}')
    case "$p" in echo-canary-*) canary=$((canary+1));; echo-*) main=$((main+1));; *) other=$((other+1));; esac
  done
  echo "$label: echo=$main canary=$canary 기타=$other"
  CANARY=$canary; OTHER=$other
}

step "새 연결로 ${N}회 (요청마다 연결 생성)"
count "new-conn"
check "실패 응답 0건" 0 "$OTHER"
if [ "$CANARY" -ge 50 ] && [ "$CANARY" -le 150 ]; then pass "canary 비율 $((CANARY/10)).$((CANARY%10))% (허용 5~15%)"; else fail "canary 비율 $((CANARY/10)).$((CANARY%10))% (허용 5~15%)"; fi

step "keep-alive 1개 연결로 ${N}회 (요청 단위 분배 확인)"
RES=$(python3 - "$GW_IP" 31080 "$H" "$N" <<'PY'
import http.client, sys
ip, port, host, n = sys.argv[1], int(sys.argv[2]), sys.argv[3], int(sys.argv[4])
c = http.client.HTTPConnection(ip, port, timeout=5)
canary = main = other = 0
for _ in range(n):
    c.request("GET", "/", headers={"Host": host})
    r = c.getresponse(); r.read()
    pod = r.getheader("x-pod") or ""
    if pod.startswith("echo-canary-"): canary += 1
    elif pod.startswith("echo-"): main += 1
    else: other += 1
print(main, canary, other)
PY
)
read -r M C O <<<"$RES"
echo "keepalive: echo=$M canary=$C 기타=$O"
check "실패 응답 0건" 0 "$O"
if [ "$C" -ge 50 ] && [ "$C" -le 150 ]; then pass "keep-alive canary 비율 $((C/10)).$((C%10))% (허용 5~15%)"; else fail "keep-alive canary 비율 $((C/10)).$((C%10))% (허용 5~15%)"; fi

summary
