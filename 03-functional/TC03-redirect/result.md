# TC03 결과: **PASS**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: HTTPRoute RequestRedirect (scheme, port, path, hostname, statusCode)
- 재현: `./test.sh` (원시 출력: `output.txt`)

## 근거
- http→https 301, Location `https://tc03.gw-test.local/secure/a?x=1` (쿼리 유지)
- port 31443 지정 시 `https://...:31443/...`
- 경로 prefix redirect 302, statusCode 미지정 시 302
- 호스트 redirect 301

## 비고
- **NodePort 환경 주의**: redirect 에 port 를 지정하지 않으면 Location 에 요청 포트(31080)가 아니라 리스너 포트(80, 기본 포트라 생략)가 들어간다. Gateway API 규격대로의 동작이며, 운영에서 80/443 으로 노출하면 문제 없음. 테스트 환경에서 80 은 HAProxy 로 가므로 redirect 를 따라가면 엉뚱한 곳으로 간다.
