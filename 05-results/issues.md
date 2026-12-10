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
