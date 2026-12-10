# Phase 1: Envoy Gateway 설치 결과 (2026-12-10)

## 버전 (고정)
| 구성요소 | 버전 | 근거 |
|---|---|---|
| Envoy Gateway | v1.10.0 (chart `oci://docker.io/envoyproxy/gateway-helm` 1.10.0) | 설치 시점 최신 안정 버전(2026-11-06). 호환성 매트릭스상 K8s v1.34~v1.37 지원, EOL 2027/05/05 |
| Envoy Proxy | `envoyproxy/envoy:distroless-v1.40.2` | EG v1.10 기본 이미지 |
| Gateway API CRD | v1.6.1, **standard** 채널 | EG v1.10에 포함된 버전. experimental은 사용하지 않음 |
| Helm | v4.3.3 (`~/.local/bin/helm`, sha256 검증) | |

참고: gateway-api-bench 보고서는 EG v1.9.3 기준이라 버전 차이가 있다.

## 설치된 것
- CRD 18개(Gateway API 10, EG 8) + ValidatingAdmissionPolicy/Binding `safe-upgrades.gateway.networking.k8s.io` (구버전 CRD로 다운그레이드 방지). 파일: `crds-v1.10.0.yaml`
- Helm 릴리스 `eg` (`envoy-gateway-system`), 컨트롤러 1 replica, wrk04 고정, requests cpu 500m/mem 512Mi, limit mem 1Gi. 파일: `eg-values.yaml`
- EnvoyProxy `eg-proxy` + GatewayClass `eg`: Envoy 1 replica, wrk03 고정, cpu 2 / mem 1Gi (request=limit), Service NodePort `externalTrafficPolicy: Local`, 80→31080. 파일: `envoyproxy.yaml`
- Gateway `gw-test/eg`: HTTP 80 리스너(같은 네임스페이스 Route만 허용). 파일: `gateway.yaml`
- 재현: `./install.sh` (멱등, 재실행 확인)

## 확인 결과
| 항목 | 결과 |
|---|---|
| `kubectl get gatewayclass` | `eg` ACCEPTED=True |
| Gateway `gw-test/eg` | Programmed=True, ADDRESS 10.140.20.85 |
| 컨트롤러 Pod | Running, wrk04 |
| Envoy Pod | 2/2 Running, wrk03 |
| `curl http://10.140.20.85:31080/` | 404 (Route 없음, 데이터 경로 정상) |

## 설치 중 이슈
`../05-results/issues.md`의 ISSUE-001, ISSUE-002 참고.
