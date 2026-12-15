# TC05 결과: **PASS**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: HTTPRoute backendRefs weight 90/10 (echo / echo-canary)
- 재현: `./test.sh` (원시 출력: `output.txt`)

## 근거
- 새 연결 1000회: echo 900 / canary 100 (10.0%)
- keep-alive 한 연결 1000회: echo 900 / canary 100 (10.0%) — 연결 단위가 아니라 요청 단위로 분배

## 비고
- 두 번 모두 정확히 900:100. 난수가 아니라 결정적(가중 라운드로빈) 분배로 보임. 분포 오차 기준(±5%p)에 여유 있게 들어옴
