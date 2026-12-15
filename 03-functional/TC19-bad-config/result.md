# TC19 결과: **FAIL**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: HTTPRoute (잘못된 값: lookahead 정규식, 헤더 값의 `%`)
- 재현: `./test.sh` (원시 출력: `output*.txt`)

## 근거
- ① good-before 2초 만에 동작
- ② 잘못된 Route 적용: status `Accepted=True`, `PartiallyInvalid=True` — 정규식 규칙(0번)만 걸러짐. `%` 헤더 규칙은 걸러지지 않고 Envoy 로 전달됨. good-before 는 계속 동작
- ③ good-after: **30초 안에 반영 안 됨**. status 는 `Accepted=True` 로 정상처럼 보임
- 컨트롤러 로그: `Envoy rejected the last update for type RouteConfiguration ... Incorrect configuration: 100% off ... a restarting proxy will fail to load this config`
- ④ 잘못된 Route 삭제 → 2초 뒤 good-after 동작

## 비고
- 외부 보고서(EG v1.9.3)와 같은 결과. 상세와 대응은 `05-results/issues.md` ISSUE-004
- 테스트 종료 후 smoke·tc01 Route 정상 동작 확인
