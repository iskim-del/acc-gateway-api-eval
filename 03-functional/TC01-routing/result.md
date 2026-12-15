# TC01 결과: **PASS**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: HTTPRoute path match (Exact / PathPrefix / RegularExpression), hostnames (exact·wildcard)
- 재현: `./test.sh` (원시 출력: `output.txt`)

## 근거
- Exact: `/exact` 만 매칭. `/exact/`, `/exact/sub`, `/exactly` 는 404
- PathPrefix 는 경로 요소 단위: `/api` 가 `/api2`·`/apix/y` 에 오매칭되지 않음. 겹치는 접두사는 긴 쪽(`/api/v2`) 우선, `/api/v20` 은 `/api`
- RegularExpression `/re/[0-9]+`: 전체 일치(`/re/123/extra` → 404), 쿼리는 매칭에서 제외
- 와일드카드 `*.wild.gw-test.local` 은 다단계 서브도메인(`a.b.wild...`)도 매칭, 접두 없는 `wild.gw-test.local` 은 미매칭 (Gateway API 규격과 일치)
- Host 대소문자 무시, Host 헤더에 포트(`:31080`)가 붙어도 매칭
