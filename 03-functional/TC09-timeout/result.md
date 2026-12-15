# TC09 결과: **PASS**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: HTTPRoute timeouts.request, BackendTrafficPolicy timeout.http.requestTimeout
- 재현: `./test.sh` (원시 출력: `output.txt`)

## 근거
- **기본값(미설정): `/sleep?s=120` → 15초에 504** (`upstream request timeout`). EG 가 route timeout 을 지정하지 않아 Envoy 기본 15s 적용
- HTTPRoute 5s → 5.0초 504, sleep 3s 는 200
- BackendTrafficPolicy 10s → 10.0초 504
- 둘 다 설정(HTTPRoute 5s + BTP 10s) → **5초 (HTTPRoute 값 우선)**
- HTTPRoute 130s → `/sleep?s=120` 200 (120.0초)

## 비고
- **마이그레이션 주의**: ingress-nginx 기본 `proxy-read-timeout` 60s 보다 짧다. 15초 넘게 걸리는 API·다운로드·리포트 화면은 Route 별 timeout 을 반드시 지정해야 한다
