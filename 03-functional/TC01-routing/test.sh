#!/usr/bin/env bash
# TC01 Host·Path 라우팅. 기준: 의도한 규칙으로 라우팅, 접두사가 겹치는 경로가 오매칭되지 않음.
cd "$(dirname "$0")" && source ../lib.sh

step "적용"
kubectl apply -f manifest.yaml
wait_route tc01-a && wait_route tc01-b
wait_code tc01-a.gw-test.local /exact 200 || fail "tc01-a 반영 대기 시간 초과"

A=tc01-a.gw-test.local
match() { hbody "$1" "$2" | jget 'j["headers"].get("X-Match",["-"])[0]'; }

step "Exact"
check "/exact → exact" exact "$(match $A /exact)"
check "/exact/ (끝 슬래시) → 404" 404 "$(hcode $A /exact/)"
check "/exact/sub → 404" 404 "$(hcode $A /exact/sub)"
check "/exactly → 404" 404 "$(hcode $A /exactly)"

step "Prefix (경로 요소 단위 매칭, 긴 접두사 우선)"
check "/api → prefix-api" prefix-api "$(match $A /api)"
check "/api/ → prefix-api" prefix-api "$(match $A /api/)"
check "/api/x → prefix-api" prefix-api "$(match $A /api/x)"
check "/api/v2 → prefix-api-v2" prefix-api-v2 "$(match $A /api/v2)"
check "/api/v2/x → prefix-api-v2" prefix-api-v2 "$(match $A /api/v2/x)"
check "/api/v20 → prefix-api (v2로 오매칭 안 됨)" prefix-api "$(match $A /api/v20)"
check "/api2 → 404 (/api로 오매칭 안 됨)" 404 "$(hcode $A /api2)"
check "/apix/y → 404" 404 "$(hcode $A /apix/y)"

step "Regex (/re/[0-9]+)"
check "/re/123 → regex" regex "$(match $A /re/123)"
check "/re/abc → 404" 404 "$(hcode $A /re/abc)"
info "/re/123/extra → $(hcode $A /re/123/extra) (전체 일치면 404, 부분 일치면 200. 구현 정의 사항이라 기록만)"
info "/re/123?q=1 → $(match $A '/re/123?q=1') (쿼리는 path 매칭에서 제외되어야 함)"

step "Host"
check "tc01-b 호스트 → host-b" host-b "$(match tc01-b.gw-test.local /anything)"
check "와일드카드 x.wild → host-b" host-b "$(match x.wild.gw-test.local /)"
check "와일드카드 a.b.wild → host-b (다단계 서브도메인)" host-b "$(match a.b.wild.gw-test.local /)"
check "wild.gw-test.local(접두 없음) → 404" 404 "$(hcode wild.gw-test.local /)"
check "알 수 없는 호스트 → 404" 404 "$(hcode unknown.gw-test.local /)"
check "Host 대소문자 무시 (TC01-A.GW-TEST.LOCAL)" exact "$(match TC01-A.GW-TEST.LOCAL /exact)"
check "Host에 포트 포함 (tc01-a...:31080)" exact "$(match tc01-a.gw-test.local:31080 /exact)"

summary
