#!/usr/bin/env bash
# TC15 백엔드 TLS. 기준: BackendTLSPolicy 로 HTTPS 백엔드 연결.
cd "$(dirname "$0")" && source ../lib.sh
H=tc15.gw-test.local

step "적용"
[ -f certs/secret.yaml ] || ./gen-certs.sh
kubectl apply -f certs/secret.yaml -f certs/configmap-ca.yaml -f manifest.yaml
kubectl -n $NS rollout status deploy/echo-tls --timeout=120s
wait_route tc15
for p in echo-tls echo-tls-wrong; do
  for i in $(seq 30); do s=$(pstatus backendtlspolicy $p); [[ "$s" == *Accepted=True* ]] && break; sleep 1; done
  info "BackendTLSPolicy $p: $s"
done
wait_code $H / 200 || true; sleep 2

step "정상 (hostname 일치, CA 검증)"
R=$(hbody $H /hello)
check "HTTP 200" 200 "$(hcode $H /hello)"
check "백엔드가 TLS로 받음 (echo tls=true)" True "$(echo "$R" | jget 'j["tls"]')"
info "백엔드가 받은 proto=$(echo "$R" | jget 'j["proto"]'), host=$(echo "$R" | jget 'j["host"]')"

step "hostname 불일치 (wrong.example.com)"
C=$(hcode $H /wrong)
check "인증서 검증 실패로 거부 (503)" 503 "$C"
info "응답 본문: $(hbody $H /wrong | head -c 300)"

summary
