#!/usr/bin/env bash
# TC13 Rate limit (local). 기준: 임계치 초과 시 429.
cd "$(dirname "$0")" && source ../lib.sh
H=tc13.gw-test.local

step "적용"
kubectl apply -f manifest.yaml
wait_route tc13
for i in $(seq 30); do s=$(pstatus backendtrafficpolicy tc13); [[ "$s" == *Accepted=True* ]] && break; sleep 1; done
info "BackendTrafficPolicy tc13: $s"
wait_code $H / 200; sleep 3   # 정책이 xDS로 반영될 시간

# burst <N> [헤더]: 한 연결로 N회 연속 요청 → "200수 429수 기타수"
burst() {
  local n=$1 hdr=${2:-} args=()
  for i in $(seq $n); do args+=(-o /dev/null -w '%{http_code}\n' -H "Host: $H"); [ -n "$hdr" ] && args+=(-H "$hdr"); args+=("$GW/"); [ $i -lt $n ] && args+=(--next); done
  curl -s "${args[@]}" | awk '{if($1=="200")o++; else if($1=="429")l++; else x++} END{printf "%d %d %d", o, l, x}'
}

step "초당 10회 제한 (50회 연속)"
sleep 1.1
read -r ok lim oth <<<"$(burst 50)"
info "200=$ok 429=$lim 기타=$oth"
[ "$lim" -gt 0 ] && pass "초과분 429 발생 ($lim건)" || fail "429 없음"
[ "$ok" -ge 8 ] && [ "$ok" -le 20 ] && pass "허용 건수 $ok (10 근처, 토큰 버킷 경계에 따라 1초 창이 둘로 나뉠 수 있음)" || fail "허용 건수 $ok"
info "제한 직후 응답 헤더: $(curl -s -o /dev/null -D - -H "Host: $H" $GW/ | tr -d '\r' | grep -iE '^(HTTP|x-ratelimit|retry-after)' | paste -sd' ' -)"
sleep 1.5
check "1초 후 다시 200" 200 "$(hcode $H /)"

step "헤더 x-tier: free → 분당 5회 (10회 연속)"
read -r ok lim oth <<<"$(burst 10 'x-tier: free')"
info "200=$ok 429=$lim"
check "free 등급 허용 5건" 5 "$ok"; check "free 등급 429 5건" 5 "$lim"
sleep 1.5
check "free 등급 1초 뒤에도 429 (분 단위)" 429 "$(hcode $H / -H 'x-tier: free')"
check "다른 등급(x-tier: gold)은 초당 규칙만 적용 → 200" 200 "$(hcode $H / -H 'x-tier: gold')"

step "다른 Route 영향 없음"
check "tc11 50회 중 429 없음" 0 "$(for i in $(seq 50); do hcode tc11.gw-test.local /; echo; done | grep -c 429)"

summary
