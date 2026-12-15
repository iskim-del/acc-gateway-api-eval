# TC20 결과: **FAIL (백엔드 변경 시) / 우회 가능**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: HTTPRoute 연속 수정 (backendRef 포트 80↔8080 + backendRef 필터)
- 재현: `./test.sh` (원시 출력: `output*.txt`)

## 근거
- 백엔드 포트를 바꾸는 수정 20회(약 650 rps): 39,314건 중 **500 50건, 503 58건** — 20회 모두 수정 직후(apply 후 약 0.6초) 4~8건씩 발생 (`output.txt`)
- 원인(저속 재실행 `output-diag-lowrate.txt`, Envoy access log): `response_flags=NC`, `cluster_not_found` — Route 와 cluster 갱신 순서가 어긋남
- 비교 1, 헤더 값만 수정 20회: 39,056건 모두 200 (`output-header-only.txt`)
- 비교 2, 두 백엔드를 항상 나열하고 가중치만 100/0↔0/100 전환 20회: 39,082건 모두 200 (`output-weight-switch.txt`)
- 수정 반영 시간: 0.64~0.79초

## 비고
- 외부 보고서와 같은 결과. 상세는 `05-results/issues.md` ISSUE-005
- 배포 전환(blue/green·canary)은 backendRefs 교체가 아니라 가중치 전환으로 할 것
