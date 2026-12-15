# TC15 결과: **PASS**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: BackendTLSPolicy (gateway.networking.k8s.io/v1) validation.caCertificateRefs(ConfigMap) + hostname
- 재현: `./test.sh` (원시 출력: `output*.txt`)

## 근거
- 정상: 200, 백엔드(echo-tls)가 TLS 로 받음(`tls=true`)
- hostname 불일치(`wrong.example.com`): 503 `upstream connect error ... remote connection failure` — 인증서 검증 실패 시 연결하지 않음
- BackendTLSPolicy status: Accepted=True, ResolvedRefs=True

## 비고
- 백엔드 TLS 연결에서 ALPN 으로 **HTTP/2** 가 협상됨(백엔드가 받은 proto `HTTP/2.0`). HTTPS Tomcat 백엔드로 옮길 때 h2 지원 여부·동작 차이 확인 필요
- 인증서·키는 `certs/`(gitignore). `gen-certs.sh` 로 재생성
