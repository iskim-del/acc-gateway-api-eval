#!/usr/bin/env bash
# TC15용 백엔드 인증서 생성 (certs/ 는 .gitignore 대상)
#  - ca.crt/key   : 백엔드용 테스트 CA → ConfigMap backend-ca (Envoy 가 백엔드 인증서 검증에 사용)
#  - server.crt/key: echo-tls.gw-test.svc 인증서 → Secret echo-tls-cert (echo Pod 에 마운트)
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p certs && cd certs
openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=gw-eval-backend-ca" -keyout ca.key -out ca.crt 2>/dev/null
openssl req -newkey rsa:2048 -nodes -subj "/CN=echo-tls.gw-test.svc" -keyout server.key -out server.csr 2>/dev/null
openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 30 -out server.crt \
  -extfile <(printf 'subjectAltName=DNS:echo-tls.gw-test.svc,DNS:echo-tls.gw-test.svc.cluster.local\nextendedKeyUsage=serverAuth') 2>/dev/null
kubectl create secret tls echo-tls-cert -n gw-test --cert=server.crt --key=server.key --dry-run=client -o yaml > secret.yaml
kubectl create configmap backend-ca -n gw-test --from-file=ca.crt=ca.crt --dry-run=client -o yaml > configmap-ca.yaml
echo "생성: $(openssl x509 -in server.crt -noout -subject -ext subjectAltName | tr '\n' ' ')"
