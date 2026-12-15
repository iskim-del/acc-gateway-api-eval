# TC13 결과: **PASS**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: BackendTrafficPolicy rateLimit.local (rules, clientSelectors.headers)
- 재현: `./test.sh` (원시 출력: `output*.txt`)

## 근거
- 초당 10회: 50회 연속 요청 → 200 10건, 429 40건. 1초 뒤 다시 200
- 429 응답 헤더: `retry-after: 1`, `x-ratelimit-limit: 10`, `x-ratelimit-remaining: 0`, `x-ratelimit-reset: 1`
- `x-tier: free` 분당 5회: 10회 중 200 5건·429 5건, 1초 뒤에도 429
- `x-tier: gold` 는 초당 규칙만 적용(200), 다른 Route 영향 없음

## 비고
- local rate limit 은 Envoy Pod 마다 따로 센다. replica 를 N 개로 늘리면 전체 허용량도 N 배가 된다. 정확한 전역 제한은 global(외부 ratelimit 서비스 + Redis) 필요 — 이번 범위 밖
