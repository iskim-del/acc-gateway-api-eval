# TC06 결과: **PASS**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: Gateway HTTPS 리스너(TLS Terminate, Secret gw-tls), HTTPRoute sectionName
- 재현: `./test.sh` (원시 출력: `output.txt`)

## 근거
- HTTPS 200, 테스트 CA 로 검증 성공, 백엔드 `X-Forwarded-Proto: https`
- TLSv1.3 / TLS_AES_256_GCM_SHA384, ALPN h2 협상, TLS 1.1 거부
- sectionName=https Route 는 HTTP 리스너에서 404
- 인증서 교체 v1→v2, v2→v1 두 번 모두 **Secret apply 후 0.3초 안에 새 인증서 제공**
- 교체 중 연속 요청: 신규 연결(요청마다 TLS 핸드셰이크) 1642·1627건, keep-alive 1883·1879건 — **모두 200, 에러 0건**
- Envoy Pod 재시작 없음

## 비고
- 리스너 추가 작업: `01-install/gateway.yaml` 에 https 리스너, `envoyproxy.yaml` 에 443→31443 추가 (gateway 먼저 적용, ISSUE-001 회피). 추가 중 HTTP 연속 요청 2393건 모두 200
- 인증서·개인키는 `certs/`(gitignore)에 생성. git 에는 생성 스크립트만 있음
