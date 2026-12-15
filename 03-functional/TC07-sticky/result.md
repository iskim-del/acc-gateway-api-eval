# TC07 결과: **PASS (방식 선택 주의)**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: BackendTrafficPolicy loadBalancer ConsistentHash type Cookie
- 재현: `./test.sh` (원시 출력: `output.txt`)

## 근거
- **게이트웨이 발급 쿠키(GW-STICKY, ttl 1h)**: 20개 세션 × 11회 모두 같은 Pod·같은 JSESSIONID 유지 (20/20). 첫 요청 분산 11:9
- **JSESSIONID 해시**: 세션 확정 후에는 고정되지만, **첫 로그인 시 10/20 세션이 한 번 끊김**. 첫 요청(쿠키 없음)은 임의 Pod 로 가서 세션을 만들고, 두 번째 요청부터는 JSESSIONID 해시가 가리키는 Pod 로 가므로 Pod 2개 기준 약 50% 확률로 세션 재생성
- Pod 장애: 세션이 붙은 Pod 삭제 → 다른 Pod 로 재분배, 20초간 40건 모두 200(삭제된 Pod 가 graceful 종료 중 1건 더 처리). 새 Pod 가 뜨자 같은 쿠키가 새 Pod 로 다시 이동 → **장애 1회에 세션이 두 번 바뀜**

## 비고
- HTTPRoute `sessionPersistence` 는 experimental 채널 필드라 설치한 standard CRD 에 없음
- 권장: 게이트웨이 발급 쿠키 방식. 앱 쿠키(JSESSIONID) 해시는 쓰지 말 것
- consistent hash 는 Pod 수가 바뀌면(스케일·롤아웃·장애) 일부 세션이 이동한다. 세션 유실이 치명적이면 세션 저장소 외부화(Redis 등) 필요
- 쿠키 속성에 `HttpOnly` 를 지정하면 EG 기본값과 겹쳐 `HttpOnly; HttpOnly` 로 두 번 나감(무해, 지정 불필요)
