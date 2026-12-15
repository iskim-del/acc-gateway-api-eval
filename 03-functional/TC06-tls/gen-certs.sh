#!/usr/bin/env bash
# TC06용 테스트 인증서 생성 (certs/ 는 .gitignore 대상. 개인키를 git에 넣지 않는다)
#  - ca.crt/key        : 테스트 CA
#  - v1.crt/key, v2.crt/key : *.gw-test.local 서버 인증서 (교체 전/후, 시리얼·CN 다름)
#  - secret-v1.yaml, secret-v2.yaml : Secret gw-tls 매니페스트 (kubectl apply -f 용)
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p certs && cd certs
[ -f ca.key ] || openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=gw-eval-test-ca" \
  -keyout ca.key -out ca.crt 2>/dev/null
for v in v1 v2; do
  openssl req -newkey rsa:2048 -nodes -subj "/CN=gw-test-$v" -keyout $v.key -out $v.csr 2>/dev/null
  openssl x509 -req -in $v.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 30 -out $v.crt \
    -extfile <(printf 'subjectAltName=DNS:*.gw-test.local,DNS:gw-test.local\nextendedKeyUsage=serverAuth') 2>/dev/null
  kubectl create secret tls gw-tls -n gw-test --cert=$v.crt --key=$v.key --dry-run=client -o yaml > secret-$v.yaml
  echo "$v: $(openssl x509 -in $v.crt -noout -subject -serial)"
done
