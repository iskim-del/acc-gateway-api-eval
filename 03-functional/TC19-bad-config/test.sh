#!/usr/bin/env bash
# TC19 잘못된 설정 격리.
# ① 정상 Route 적용·동작 확인 → ② 잘못된 Route 적용 → ③ 다른 정상 Route 적용. ③이 반영되면 PASS.
# ②의 Route status가 실제 상태와 일치하는지 기록. ④ 잘못된 Route 삭제 후 복구 여부도 기록.
# Route는 응답에 x-route 태그가 있어야 동작으로 인정한다(catch-all 404/다른 Route 응답에 속지 않도록).
cd "$(dirname "$0")" && source ../lib.sh
TIMEOUT=${TIMEOUT:-30}

works() { curl -s -o /dev/null -D - -m 3 -H "Host: tc19-$1.gw-test.local" "$GW/" | tr -d '\r' | grep -qi "^x-route: $1$"; }
wait_works() { local i; for i in $(seq $TIMEOUT); do works "$1" && { echo $i; return 0; }; sleep 1; done; echo timeout; return 1; }
rstatus() { kubectl -n $NS get httproute "$1" -o jsonpath='{range .status.parents[*].conditions[*]}{.type}={.status}({.reason}) {end}'; }

step "정리 (이전 실행 잔여물)"
kubectl delete -f bad.yaml -f good-after.yaml --ignore-not-found
sleep 3

step "① 정상 Route 적용"
kubectl apply -f good-before.yaml
r=$(wait_works good-before) && pass "good-before 동작 (${r}s)" || fail "good-before 동작 안 함"

step "② 잘못된 Route 적용"
kubectl apply -f bad.yaml
sleep 5
info "tc19-bad status: $(rstatus tc19-bad)"
info "tc19-bad 메시지: $(kubectl -n $NS get httproute tc19-bad -o jsonpath='{range .status.parents[*].conditions[*]}{.type}: {.message}; {end}')"
info "tc19-bad 요청 결과: $(curl -s -o /dev/null -m 3 -w '%{http_code}' -H 'Host: tc19-bad.gw-test.local' $GW/foo) (/foo), $(curl -s -o /dev/null -m 3 -w '%{http_code}' -D - -H 'Host: tc19-bad.gw-test.local' $GW/bar | tr -d '\r' | grep -i '^x-discount' || echo 'x-discount 없음') (/bar)"
works good-before && pass "② 이후에도 good-before 동작" || fail "② 이후 good-before 동작 안 함"

step "③ 다른 정상 Route 적용"
kubectl apply -f good-after.yaml
r=$(wait_works good-after) && pass "good-after 반영 (${r}s) — 잘못된 Route가 이후 설정을 막지 않음" || fail "good-after ${TIMEOUT}s 내 반영 안 됨 — 잘못된 Route가 이후 설정 반영을 막음"
info "tc19-good-after status: $(rstatus tc19-good-after)"
info "컨트롤러 로그(최근 2분, 에러): $(kubectl -n envoy-gateway-system logs deploy/envoy-gateway --since=2m 2>/dev/null | grep -iE '"level":"error"|nack|rejected' | tail -3 | cut -c1-400)"

step "④ 잘못된 Route 삭제 후 복구"
kubectl delete -f bad.yaml
r=$(wait_works good-after) && info "삭제 후 good-after 동작 (${r}s)" || info "삭제 후에도 good-after 동작 안 함"
works good-before && info "good-before 동작" || info "good-before 동작 안 함"

summary
