# TC08 결과: **PASS**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: 기본값(제한 없음), BackendTrafficPolicy requestBuffer (BufferAndLimit 10Mi)
- 재현: `./test.sh` (원시 출력: `output.txt`)

## 근거
- 기본값: 100MB POST 200(0.15s), chunked 100MB 200, **1GB POST 200** — 모두 전량 수신. 업로드 전후 Envoy 메모리 24Mi 그대로(스트리밍)
- requestBuffer 10Mi: 5MB 200, 정확히 10MiB 200(경계 포함), 11MB 413, 길이 미지정(chunked) 11MB 413, 100MB 413(0.01s 만에 거부)

## 비고
- **마이그레이션 주의**: ingress-nginx 는 기본 `client-body-size 1m` 이라 초과 시 413 이지만, EG 는 **기본 제한이 없다**. 기존 annotation(`proxy-body-size`)을 쓰던 Ingress 는 requestBuffer 로 옮겨야 같은 보호가 된다
- BufferAndLimit 는 본문 전체를 Envoy 메모리에 버퍼링하므로 limit × 동시 업로드 수만큼 메모리를 고려해야 하고, 해당 Route 에서는 WebSocket 등 upgrade 가 꺼진다
