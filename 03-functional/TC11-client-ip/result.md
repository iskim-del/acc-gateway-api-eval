# TC11 결과: **PASS**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: 기본 XFF 처리, ClientTrafficPolicy proxyProtocol (리스너 http-pp 한정)
- 재현: `./test.sh` (원시 출력: `output.txt`)

## 근거
- NodePort + `externalTrafficPolicy: Local` 이라 클라이언트 IP 보존: mst01 요청 XFF `10.140.20.80`, mst02 요청 `10.140.20.81`, `X-Envoy-External-Address` 동일
- X-Forwarded-Proto: http / https 정확
- 클라이언트가 `X-Forwarded-For: 1.2.3.4` 를 보내면 백엔드는 `1.2.3.4,10.140.20.80` 수신(기존 값 뒤에 실제 IP 추가). `X-Envoy-External-Address` 는 실제 IP
- PROXY protocol 리스너(31081): `curl --haproxy-protocol` → XFF 실제 IP, PROXY 헤더에 임의 출발지 `192.0.2.10` → XFF `192.0.2.10`, PROXY 헤더 없는 요청은 연결 종료, 다른 리스너(31080)는 영향 없음

## 비고
- 백엔드 앱이 XFF 의 **첫 번째 값**을 클라이언트 IP 로 쓰면 위조 가능. 마지막 값 또는 `X-Envoy-External-Address` 를 써야 한다
- 앞단 HAProxy 를 둘 경우: PROXY protocol(이번 검증) 또는 ClientTrafficPolicy `clientIPDetection.xForwardedFor.numTrustedHops` 사용
- 이 TC 를 위해 Gateway 에 리스너 `http-pp`(8081→NodePort 31081)를 추가함 (`01-install/gateway.yaml`, `envoyproxy.yaml`)
