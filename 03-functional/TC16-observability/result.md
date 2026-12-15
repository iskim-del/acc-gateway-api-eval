# TC16 결과: **부분 PASS (Prometheus 연동은 사람 확인 대기)**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: Envoy `/stats/prometheus`(19001), 컨트롤러 `/metrics`(19001), EnvoyProxy telemetry.accessLog
- 재현: `./test.sh` (원시 출력: `output*.txt`)

## 근거
- Envoy 메트릭: 시계열 11,539개, 메트릭 이름 508개 (HTTPRoute 28개, Envoy cluster 39개 시점). `envoy_cluster_upstream_*` 이 5,798개로 절반 — **cluster(=Route 규칙 × 백엔드) 수에 비례해 증가**
- 컨트롤러 메트릭: 시계열 1,570개
- 기본 access log: JSON, stdout (authority, 응답 코드, response_flags, upstream_cluster 등 포함)
- 커스텀 access log(JSON 필드 지정): EnvoyProxy patch 후 10초 안에 반영, Envoy Pod 재시작 없음. client_ip·xff·route·request_id 등 원하는 필드 출력 확인 후 원복

## 비고
- **기존 Prometheus 수집은 아직 하지 않았다.** acc-system 의 prometheus-operator Prometheus 는 `podMonitorSelector`·`podMonitorNamespaceSelector` 가 비어 있어 PodMonitor 하나만 만들면 바로 수집된다. 운영 Prometheus(메모리 request 400Mi, retention 15d)에 Envoy 시계열이 늘어나므로 사람 확인 후 `podmonitor.yaml.disabled`(metricRelabelings 로 필요한 계열만 남기는 예시 포함)를 적용한다
- P7(Route 1000~2000개)에서 시계열 수가 크게 늘 것으로 예상 — 외부 보고서 30만 개 이상. P7 에서 측정
- access log 설정 변경은 리스너 변경이라 ISSUE-003 처럼 WebSocket 연결을 끊을 수 있다
- 성능 측정(Phase 4) 중에는 access log 가 CPU 를 쓰므로 HAProxy 와 로그 조건을 맞춘다(conditions.md 에 기록 예정)
