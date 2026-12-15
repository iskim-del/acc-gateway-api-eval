#!/usr/bin/env bash
# TC03 Redirect. 기준: 상태 코드와 Location 헤더.
cd "$(dirname "$0")" && source ../lib.sh
H=tc03.gw-test.local

step "적용"
kubectl apply -f manifest.yaml
wait_route tc03 && wait_code $H /secure 301 || fail "반영 대기 시간 초과"

redir() { curl -s -o /dev/null -m 10 -w '%{http_code} %{redirect_url}' -H "Host: $H" "$GW$1"; }

step "http → https"
check "/secure/a?x=1 (포트 미지정)" "301 https://tc03.gw-test.local/secure/a?x=1" "$(redir '/secure/a?x=1')"
check "/secure-np/a (31443 지정)" "301 https://tc03.gw-test.local:31443/secure-np/a" "$(redir /secure-np/a)"

step "경로 redirect"
check "/old-page/x → /new-page/x (302)" "302 http://tc03.gw-test.local/new-page/x" "$(redir /old-page/x)"
check "/moved → /here (statusCode 미지정 기본 302)" "302 http://tc03.gw-test.local/here" "$(redir /moved)"
info "원 요청 포트 처리: Location 에 31080 포함 여부 → $(redir /moved | awk '{print $2}')"

step "호스트 redirect"
check "/elsewhere → www.gw-test.local (301)" "301 http://www.gw-test.local/elsewhere" "$(redir /elsewhere)"

step "redirect 대상 아닌 경로"
check "/plain → 200 (echo)" 200 "$(hcode $H /plain)"

summary
