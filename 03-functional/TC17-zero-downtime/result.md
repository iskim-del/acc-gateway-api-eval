# TC17 결과: **부분 (백엔드 롤아웃만 측정, 게이트웨이 롤아웃 보류)**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: Deployment rollout restart, BackendTrafficPolicy retry (connect-failure, reset, 503 / 3회)
- 재현: `./test.sh` (원시 출력: `output*.txt`)

## 근거
- 백엔드(echo) 롤아웃, 재시도 없음: 2회 모두 FAIL — keep-alive 3,750건 중 503 4건 / 3,642건 중 6건, 신규 연결 1,830건 중 1건 / 1,775건 중 3건
  - 원인(진단 재실행 `output-diag.txt`): `UF` connection refused 8건, `UC` connection termination 2건. echo 에 graceful shutdown·preStop 이 없어 엔드포인트 제거 전에 프로세스가 종료됨 → **백엔드 쪽 문제**
- 백엔드 롤아웃 + 게이트웨이 재시도: 2회 모두 **에러 0건** (keep-alive 3,460·3,354건, 신규 연결 1,690·1,668건)
- 게이트웨이(Envoy) 롤아웃: **미실행** — wrk03 CPU 여유 부족으로 새 Envoy Pod 가 뜰 수 없음(ISSUE-006). `MODE=gateway ./test.sh` 로 실행 가능하게 준비해 둠
- HPA·PDB: 미실행 (Envoy replica 2 이상이 전제라 같은 이유로 보류)

## 비고
- 운영 권장: 백엔드에 preStop sleep(5~10초) + graceful shutdown, 게이트웨이에 retry(connect-failure·reset) 정책
- 게이트웨이 롤아웃 측정 방법은 사람 결정 필요(ISSUE-006)
