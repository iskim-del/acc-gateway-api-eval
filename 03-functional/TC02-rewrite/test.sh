#!/usr/bin/env bash
# TC02 URL rewrite. 기준: 백엔드(echo)가 받은 path·host 확인.
cd "$(dirname "$0")" && source ../lib.sh
H=tc02.gw-test.local

step "적용"
kubectl apply -f manifest.yaml
wait_route tc02 && wait_code $H /old 200 || fail "반영 대기 시간 초과"

path() { hbody $H "$1" | jget 'j["path"]'; }

step "ReplacePrefixMatch /old → /new"
check "/old → /new" /new "$(path /old)"
check "/old/ → /new/" /new/ "$(path /old/)"
check "/old/a/b → /new/a/b" /new/a/b "$(path /old/a/b)"
check "쿼리 유지 /old/a?x=1" "x=1" "$(hbody $H '/old/a?x=1' | jget 'j["query"]')"
check "/older → 404 (경로 요소 단위)" 404 "$(hcode $H /older)"

step "ReplacePrefixMatch /strip → / (접두사 제거)"
check "/strip → /" / "$(path /strip)"
check "/strip/ → /" / "$(path /strip/)"
check "/strip/a → /a" /a "$(path /strip/a)"
check "/strip/a/ → /a/" /a/ "$(path /strip/a/)"

step "ReplaceFullPath /full* → /fixed"
check "/full → /fixed" /fixed "$(path /full)"
check "/full/x/y → /fixed" /fixed "$(path /full/x/y)"

step "Hostname rewrite"
R=$(hbody $H /host/a)
check "host → backend.internal" backend.internal "$(echo "$R" | jget 'j["host"]')"
check "path 유지" /host/a "$(echo "$R" | jget 'j["path"]')"
info "원래 Host 보존 헤더: X-Forwarded-Host=$(echo "$R" | jget 'j["headers"].get("X-Forwarded-Host")')"

summary
