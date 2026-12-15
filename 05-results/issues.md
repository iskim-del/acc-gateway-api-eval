# 발견한 문제

## ISSUE-001: EnvoyProxy Service 패치에 리스너 없는 포트를 넣으면 Envoy Service 생성 실패 (설정 실수)
- 발생: Phase 1, EG v1.10.0
- 증상: Gateway `Programmed=False (AddressNotAssigned)`. 컨트롤러 로그 `Service "envoy-gw-test-eg-…" is invalid: spec.ports[1].name: Required value`
- 원인: `envoyService.patch`(StrategicMerge)에 443/31443을 넣었는데 Gateway에는 80 리스너만 있었다. 패치가 이름 없는 443 포트를 새로 추가해 Service가 거부됐다.
- 조치: 패치에서 443 제거. HTTPS NodePort(31443)는 TC06에서 443 리스너를 추가할 때 패치에 넣는다.
- 참고: 이 오류는 Gateway status에 원인이 드러나지 않고(AddressNotAssigned만 표시) 컨트롤러 로그에서만 확인됐다. 운영 시 트러블슈팅 포인트.

## ISSUE-002: Service를 고친 뒤에도 Gateway 주소가 할당되지 않음 → 컨트롤러 재시작 후 해결
- 발생: Phase 1, EG v1.10.0, NodePort
- 증상: ISSUE-001 수정 후 NodePort Service가 정상 생성되고 트래픽도 통과(404 응답)했지만, 약 3분 이상 Gateway가 `Programmed=False (AddressNotAssigned)`로 남음
- 조치: `kubectl -n envoy-gateway-system rollout restart deploy/envoy-gateway` 후 약 20초 만에 `Programmed=True`, 주소 10.140.20.85(Envoy가 뜬 wrk03의 InternalIP)
- 추정(미검증): 처음 실패한 뒤 Service가 생성될 때 Gateway status 재계산이 트리거되지 않은 것으로 보인다. 재현 여부는 이후 Gateway 재생성 시 다시 확인한다.

## ISSUE-003: Gateway 리스너 설정이 바뀌면 기존 WebSocket(장시간) 연결이 최대 60초 안에 끊김
- 발생: Phase 3 TC10, EG v1.10.0 (Envoy `--drain-strategy immediate --drain-time-s 60`)
- 증상: TC10 1차 실행 중 Gateway 에 리스너(http-pp)를 추가하자 진행 중이던 WebSocket 3개가 140~150초 시점에 동시에 끊김(closed by peer)
- 재현(`03-functional/TC10-websocket/listener-change.sh`):
  - HTTPRoute 추가(Route 변경)만으로는 끊기지 않음
  - http 리스너에 ClientTrafficPolicy 적용(리스너 변경) → 42~52초 뒤 WebSocket 3개 모두 종료
  - 같은 구간 HTTP keep-alive 요청 26,797건은 모두 200 (일반 HTTP 는 drain 중 연결만 정리되고 요청 에러 없음)
- 원인: 리스너 설정이 바뀌면 Envoy 가 기존 리스너를 drain 하고, drain 시간(60초)이 지나면 남은 연결(업그레이드된 WebSocket 포함)을 닫는다
- 영향: 리스너 단위 변경(리스너 추가·삭제, ClientTrafficPolicy, EnvoyProxy telemetry 등)은 같은 Gateway 의 모든 장시간 연결을 끊는다. 인증서 교체(TC06)는 해당 없음(SDS)
- 우회: WebSocket 클라이언트 자동 재연결 필수. 리스너 단위 변경은 작업 시간에 수행. 장시간 연결 서비스는 Gateway 분리 검토

## ISSUE-004: 잘못된 HTTPRoute 하나가 Gateway 전체의 이후 Route 반영을 막음 (TC19 FAIL)
- 발생: Phase 3 TC19, EG v1.10.0 (외부 보고서 v1.9.3 결과와 동일)
- 증상: 응답 헤더 값에 `%`(`100% off`)가 들어간 Route 적용 후, 다른 정상 Route(good-after)가 30초 넘게 반영되지 않음. 기존 Route 는 계속 동작
- 원인: 컨트롤러는 이 값을 걸러내지 못하고 xDS 로 보냄 → Envoy 가 RouteConfiguration 을 거부(NACK, `Incorrect configuration: 100% off. Couldn't find valid command at position 3`) → 같은 RouteConfiguration 에 대한 이후 업데이트가 모두 거부됨
- status 불일치: 문제 Route 는 `Accepted=True`(정규식 규칙만 `PartiallyInvalid`), 반영 안 된 good-after 도 `Accepted=True`. **status 만 보고는 장애를 알 수 없고** 컨트롤러 로그(`Envoy rejected the last update`)에서만 확인됨
- 추가 위험: 로그 메시지에 "a restarting proxy will fail to load this config" — 문제 Route 가 남아 있는 동안 Envoy Pod 가 재시작되면 Route 설정을 받지 못한다
- 정상 처리된 부분: lookahead 정규식은 컨트롤러가 걸러냄(규칙 0 삭제, PartiallyInvalid)
- 복구: 문제 Route 삭제 후 2초 안에 good-after 반영
- 대응: ① 컨트롤러 로그 `Envoy rejected` 에 대한 알림 ② CI 에서 헤더 값의 `%` 등 Envoy 포맷 문자 검사 ③ 운영 중 Envoy 재시작(롤아웃·노드 작업) 전에 NACK 여부 확인

## ISSUE-005: HTTPRoute 의 백엔드를 바꾸는 수정 중 일시적 500/503 (TC20 FAIL)
- 발생: Phase 3 TC20, EG v1.10.0 (외부 보고서 결과와 동일)
- 증상: 연속 요청(약 650 rps) 중 백엔드 포트를 바꾸는 Route 수정 20회 → 39,314건 중 500 50건·503 58건. 수정할 때마다 apply 후 약 0.6초 시점에 4~8건 발생
- 원인: Envoy access log `response_flags=NC`, `response_code_details=cluster_not_found`. Route 가 새 cluster 를 가리키는 시점과 cluster 생성·삭제 시점이 어긋남(make-before-break 미보장). 같은 원인인데 응답 코드가 500/503 으로 섞여 나옴
- 비교:
  - 헤더만 바꾸는 수정 20회: 39,056건 모두 200
  - 두 백엔드를 항상 나열하고 **가중치만 100/0 ↔ 0/100 전환** 20회: 39,082건 모두 200
- 대응: blue/green·백엔드 전환은 backendRefs 를 교체하지 말고 가중치로 전환한다. 게이트웨이 retry 는 cluster 를 찾지 못하는 경우라 효과 없음(미검증)

## ISSUE-006: Envoy 롤링 재시작이 불가능한 리소스 배치 (TC17 게이트웨이 롤아웃 보류)
- 발생: Phase 3 TC17
- 내용: Envoy 는 wrk03 고정, request=limit 2 vCPU. wrk03 CPU request 3,327m/4,000m(Envoy 2,000m 포함). 롤링 재시작에는 새 Envoy Pod(2 vCPU)가 잠시 함께 떠야 하는데 테스트 앱을 모두 빼도 4,577m 가 되어 들어가지 않음 → 새 Pod Pending, 롤아웃이 끝나지 않음
- 영향: 운영 설계 시 Envoy 노드에 최소 Envoy 1개분 CPU 여유 또는 replica 2 이상 + 노드 분산 필요
- 상태: 사람 결정 대기 (TC17 게이트웨이 롤아웃 방법)
