# TC12 결과: **PASS**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: SecurityPolicy authorization (defaultAction, rules principal.clientCIDRs, operation.path)
- 재현: `./test.sh` (원시 출력: `output.txt`)

## 근거
- 허용 목록(기본 Deny + mst01 허용): mst01 200, mst02 403(`RBAC: access denied`), mst02 의 `/public` 경로 규칙 200
- mst02 가 `X-Forwarded-For: 10.140.20.80` 을 위조해도 403 (XFF 가 아니라 실제 연결 IP 로 판단)
- 차단 목록(기본 Allow + mst01 차단): mst01 403, mst02 200
- CIDR `10.140.20.80/31`: .80·.81 200, wrk01(.83) 403
- 정책 없는 Route 영향 없음

## 비고
- operation(경로)만 있는 규칙은 CRD 검증에서 거부된다(`principal 또는 cel 필수`). 경로만으로 허용하려면 `clientCIDRs: [0.0.0.0/0]` 을 함께 지정
- **운영 주의**: 첫 실행 때 위 검증 오류로 SecurityPolicy 만 생성되지 않았고, 같은 파일의 HTTPRoute 는 생성돼 **제한 없이 열린 상태**가 됐다. 정책을 먼저 적용하고 Accepted 를 확인한 뒤 Route 를 붙이거나, CI 에서 `kubectl apply --dry-run=server` 로 사전 검증할 것
