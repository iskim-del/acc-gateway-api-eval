# TC04 결과: **PASS**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: HTTPRoute RequestHeaderModifier / ResponseHeaderModifier (set·add·remove)
- 재현: `./test.sh` (원시 출력: `output.txt`)

## 근거
- 요청: set 은 클라이언트 값 덮어씀, add 는 기존 값에 추가(`client,added-by-gw`), remove 는 백엔드에 전달 안 됨
- 응답: set·add 반영, 백엔드가 보낸 `X-Pod` 제거
