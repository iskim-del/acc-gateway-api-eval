#!/usr/bin/env bash
# TC04 요청·응답 헤더 추가/삭제. 기준: echo 응답(요청 헤더)과 응답 헤더로 확인.
cd "$(dirname "$0")" && source ../lib.sh
H=tc04.gw-test.local

step "적용"
kubectl apply -f manifest.yaml
wait_route tc04 && wait_code $H / 200 || fail "반영 대기 시간 초과"

step "요청 헤더 (클라이언트가 X-Req-Set: client, X-Req-Add: client, X-Remove-Me: secret 전송)"
R=$(hbody $H / -H 'X-Req-Set: client' -H 'X-Req-Add: client' -H 'X-Remove-Me: secret')
hdr() { echo "$R" | jget "','.join(j['headers'].get('$1',['<없음>']))"; }
check "set: 클라이언트 값을 덮어씀" set-by-gw "$(hdr X-Req-Set)"
check "add: 클라이언트 값에 추가" "client,added-by-gw" "$(hdr X-Req-Add)"
check "remove: 백엔드에 전달 안 됨" "<없음>" "$(hdr X-Remove-Me)"

step "응답 헤더 (echo는 X-Pod 를 응답함)"
RH=$(curl -s -o /dev/null -D - -m 10 -H "Host: $H" "$GW/" | tr -d '\r')
rh() { echo "$RH" | grep -i "^$1:" | sed 's/^[^:]*: //' | paste -sd, -; }
check "set" set-by-gw "$(rh X-Resp-Set)"
check "add" added-by-gw "$(rh X-Resp-Add)"
check "remove: X-Pod 없음" "" "$(rh X-Pod)"

summary
