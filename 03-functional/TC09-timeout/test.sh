#!/usr/bin/env bash
# TC09 Timeout. 기준: /sleep?s=120 요청의 기본값 동작과, HTTPRoute·BackendTrafficPolicy timeout 설정 후 동작 비교.
cd "$(dirname "$0")" && source ../lib.sh
TMP=$(mktemp -d); trap 'rm -rf $TMP' EXIT

step "적용"
kubectl apply -f manifest.yaml
for r in tc09-default tc09-route5 tc09-btp10 tc09-both tc09-route130; do wait_route $r; wait_code $r.gw-test.local /healthz 200; done
for p in tc09-btp10 tc09-both; do info "BackendTrafficPolicy $p: $(pstatus backendtrafficpolicy $p)"; done

# req <route> <초> → "코드 소요초"
req() { curl -s -o $TMP/$1.body -m 200 -w '%{http_code} %{time_total}' -H "Host: $1.gw-test.local" "$GW/sleep?s=$2"; }
secs() { echo "$1" | awk '{printf "%d", $2+0.5}'; }

step "/sleep?s=120 장시간 요청 (기본값 / 130s) — 병렬 실행"
req tc09-default 120 > $TMP/default.out &
req tc09-route130 120 > $TMP/route130.out &

step "짧은 timeout (sleep 30s)"
R=$(req tc09-route5 30);  check "HTTPRoute 5s → 504" 504 "${R% *}"; info "HTTPRoute 5s: $R s, 본문=$(cat $TMP/tc09-route5.body)"
[ "$(secs "$R")" = 5 ] && pass "HTTPRoute 5s: 약 5초에 종료" || fail "HTTPRoute 5s: 소요 $(secs "$R")s"
R=$(req tc09-btp10 30);   check "BTP 10s → 504" 504 "${R% *}"; info "BTP 10s: $R s"
[ "$(secs "$R")" = 10 ] && pass "BTP 10s: 약 10초에 종료" || fail "BTP 10s: 소요 $(secs "$R")s"
R=$(req tc09-both 30);    info "HTTPRoute 5s + BTP 10s 동시 설정: $R s → $(secs "$R")초에 종료 (우선순위 기록)"
R=$(req tc09-route5 3);   check "HTTPRoute 5s, sleep 3s → 200" 200 "${R% *}"

step "장시간 요청 결과"
wait
R=$(cat $TMP/default.out); info "기본값(timeout 미설정) /sleep?s=120: $R s"
info "  → 기본 route timeout: $(egctl config envoy-proxy route -n envoy-gateway-system -l gateway.envoyproxy.io/owning-gateway-name=eg -o json 2>/dev/null | python3 -c '
import sys,json
d=json.load(sys.stdin)
def walk(o):
    if isinstance(o,dict):
        for v in o.get("virtualHosts",[]) or []:
            if "tc09-default" in v.get("name",""):
                for r in v.get("routes",[]): print("timeout=",r.get("route",{}).get("timeout","(미지정→Envoy 기본 15s)"), "idleTimeout=",r.get("route",{}).get("idleTimeout","-")); return True
        return any(walk(x) for x in o.values())
    if isinstance(o,list): return any(walk(x) for x in o)
    return False
walk(d)' 2>/dev/null)"
R=$(cat $TMP/route130.out); check "HTTPRoute 130s, sleep 120s → 200" 200 "${R% *}"; info "130s: $R s"

summary
