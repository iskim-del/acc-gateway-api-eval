#!/usr/bin/env bash
# TC08 대용량 업로드. 기준: 100MB POST 성공, 제한값 설정 시 초과 요청 413.
cd "$(dirname "$0")" && source ../lib.sh

step "적용"
kubectl apply -f manifest.yaml
wait_route tc08-nolimit && wait_route tc08-limit
for i in $(seq 30); do s=$(pstatus backendtrafficpolicy tc08-limit); [[ "$s" == *Accepted=True* ]] && break; sleep 1; done
info "BackendTrafficPolicy tc08-limit: $s"
wait_code tc08-nolimit.gw-test.local /healthz 200; wait_code tc08-limit.gw-test.local /healthz 200

# upload <host> <MB> [chunked]: "상태코드 수신바이트 소요초"
# 희소 파일(truncate)을 -T 로 스트리밍 전송: 디스크·메모리를 쓰지 않음. chunked 는 stdin(-T -)으로 길이 없이 전송
TMPF=$(mktemp -d); trap 'rm -rf $TMPF' EXIT
upload() {
  local f=$TMPF/$2M src
  [ -f $f ] || truncate -s $(($2*1024*1024)) $f
  if [ "${3:-}" = chunked ]; then src=(-T - ); else src=(-T $f); fi
  { if [ "${3:-}" = chunked ]; then cat $f; fi; } | curl -s -m 300 -X POST "${src[@]}" \
    -H "Host: $1" -H 'Content-Type: application/octet-stream' -H 'Expect:' -w '\n%{http_code} %{time_total}' "$GW/upload" \
    | awk '/^receivedBytes:/{b=$2} END{split($0,a," "); printf "%s %s %s", a[1], (b==""?"-":b), a[2]}'
}
envoy_mem() { kubectl -n envoy-gateway-system top pod -l gateway.envoyproxy.io/owning-gateway-name=eg --containers 2>/dev/null | awk '$2=="envoy"{print $4}'; }

step "제한 없음 (기본값)"
info "Envoy 메모리(전): $(envoy_mem)"
read -r c b t <<<"$(upload tc08-nolimit.gw-test.local 100)"
check "100MB POST → 200" 200 "$c"; check "100MB 전부 수신" 104857600 "$b"; info "소요 ${t}s"
read -r c b t <<<"$(upload tc08-nolimit.gw-test.local 100 chunked)"
check "100MB chunked POST → 200" 200 "$c"; check "100MB chunked 전부 수신" 104857600 "$b"
read -r c b t <<<"$(upload tc08-nolimit.gw-test.local 1024)"
check "1GB POST → 200 (참고: 기준 초과 검증)" 200 "$c"; info "1GB 수신 $b, ${t}s"
info "Envoy 메모리(후): $(envoy_mem) (스트리밍이면 크게 늘지 않아야 함)"

step "requestBuffer 10Mi"
read -r c b t <<<"$(upload tc08-limit.gw-test.local 5)"
check "5MB → 200" 200 "$c"
read -r c b t <<<"$(upload tc08-limit.gw-test.local 10)"
info "정확히 10MiB → $c (경계값)"
read -r c b t <<<"$(upload tc08-limit.gw-test.local 11)"
check "11MB → 413" 413 "$c"
read -r c b t <<<"$(upload tc08-limit.gw-test.local 11 chunked)"
check "11MB chunked(길이 미지정) → 413" 413 "$c"
read -r c b t <<<"$(upload tc08-limit.gw-test.local 100)"
check "100MB → 413" 413 "$c"; info "100MB 거부 소요 ${t}s"

summary
