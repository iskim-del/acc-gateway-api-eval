# TC18 결과: **미실행 (정보 대기)**

테스트 클러스터에는 ingress-nginx 가 없어 변환 대상 Ingress 가 없다. 다음 중 하나가 필요하다.
- 실제 운영 중인 ingress-nginx Ingress 매니페스트 export (`kubectl get ingress -A -o yaml`, Secret 제외) — annotation 목록을 뽑고 ingress2gateway 로 변환
- 또는 현재 HAProxy Ingress(acc-system) 를 대상으로 할지 결정 (ingress2gateway 의 HAProxy 지원 범위 확인 필요)

변환 결과는 TC01~TC13 결과와 대조하고, 변환되지 않는 annotation 은 목록화한다. 이번 Phase 3 에서 확인된 기본값 차이(아래)는 변환 시 반드시 반영해야 한다.
- body size: nginx 기본 1m vs EG 제한 없음 (TC08)
- timeout: nginx 기본 60s vs EG 기본 15s (TC09)
- WebSocket 유휴: EG 기본 5분 (TC10)
