#!/usr/bin/env bash
# TC17 무중단 운영. 기준: 롤아웃 중 연속 요청 200만 (백엔드 롤아웃과 게이트웨이 롤아웃을 분리 측정).
#   backend : echo Deployment 롤아웃 (재시도 없음 / 게이트웨이 재시도) — 각 ROUNDS 회
#   gateway : Envoy Deployment 롤아웃 — MODE=gateway 로 실행 (사람 확인 후. wrk03 CPU 여유 필요)
cd "$(dirname "$0")" && source ../lib.sh
MODE=${MODE:-backend}; ROUNDS=${ROUNDS:-2}
build_hitter
TMP=$(mktemp -d); trap 'rm -rf $TMP' EXIT

# during <설명> <host> <명령...>: 명령 실행 동안 keep-alive·신규 연결 hitter 를 돌리고 결과를 PASS/FAIL 로
during() {
  local label=$1 h=$2; shift 2
  rm -f $TMP/stop
  $HITTER -url "$GW/" -host $h -c 4 -i 10ms -d 900s -stopfile $TMP/stop > $TMP/ka 2>&1 & local p1=$!
  $HITTER -url "$GW/" -host $h -c 2 -i 10ms -d 900s -stopfile $TMP/stop -newconn > $TMP/nc 2>&1 & local p2=$!
  sleep 3
  "$@"
  sleep 5; touch $TMP/stop; wait $p1; local r1=$?; wait $p2; local r2=$?
  echo "-- $label keep-alive"; cat $TMP/ka; echo "-- $label 신규 연결"; cat $TMP/nc
  check "$label: keep-alive 요청 200만" 0 $r1
  check "$label: 신규 연결 요청 200만" 0 $r2
}
roll_echo() { kubectl -n $NS rollout restart deploy/echo >/dev/null && kubectl -n $NS rollout status deploy/echo --timeout=180s >/dev/null; }

step "적용"
kubectl apply -f manifest.yaml
wait_route tc17 && wait_route tc17-retry
for i in $(seq 30); do s=$(pstatus backendtrafficpolicy tc17-retry); [[ "$s" == *Accepted=True* ]] && break; sleep 1; done
info "BackendTrafficPolicy tc17-retry: $s"
wait_code tc17.gw-test.local / 200; wait_code tc17-retry.gw-test.local / 200; sleep 2
info "echo 롤아웃 전략: $(kubectl -n $NS get deploy echo -o jsonpath='{.spec.strategy}') terminationGracePeriod=$(kubectl -n $NS get deploy echo -o jsonpath='{.spec.template.spec.terminationGracePeriodSeconds}') preStop=$(kubectl -n $NS get deploy echo -o jsonpath='{.spec.template.spec.containers[0].lifecycle}')"

if [ "$MODE" = backend ]; then
  for r in $(seq $ROUNDS); do
    step "백엔드 롤아웃 $r/$ROUNDS — 재시도 없음 (tc17)"
    during "backend#$r no-retry" tc17.gw-test.local roll_echo
  done
  for r in $(seq $ROUNDS); do
    step "백엔드 롤아웃 $r/$ROUNDS — 게이트웨이 재시도 (tc17-retry)"
    during "backend#$r retry" tc17-retry.gw-test.local roll_echo
  done
fi

if [ "$MODE" = gateway ]; then
  EDEP=$(kubectl -n envoy-gateway-system get deploy -l gateway.envoyproxy.io/owning-gateway-name=eg -o jsonpath='{.items[0].metadata.name}')
  roll_envoy() { kubectl -n envoy-gateway-system rollout restart deploy/$EDEP >/dev/null && kubectl -n envoy-gateway-system rollout status deploy/$EDEP --timeout=300s; }
  step "게이트웨이(Envoy) 롤아웃"
  during "gateway" tc17.gw-test.local roll_envoy
fi

summary
