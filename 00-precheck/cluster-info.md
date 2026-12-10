# Phase 0: 클러스터 정보 (수집일 2026-12-10)

## 클러스터
| 항목 | 값 |
|---|---|
| kube context | `kubernetes-admin@kubernetes` (iskim-host-cluster, Accordion 호스트 클러스터) |
| Kubernetes | v1.35.5, containerd 2.1.5, Rocky Linux 9.8, kernel 5.14.0-687.12.1.el9_8 |
| 노드 | 마스터 3 (mst01~03, 10.140.20.80~82), 워커 4 (wrk01~04, 10.140.20.83~86). 모두 4 vCPU / 16GB, VMware VM |
| 테인트 | 마스터: control-plane / wrk01·wrk02: `accordion-role` / wrk03·wrk04: 없음 |
| CNI | Cilium v1.18.4 (내부 레지스트리 이미지), routing-mode=tunnel(geneve), kube-proxy-replacement=false, external-envoy-proxy=true(cilium-envoy DS) |
| Cilium Gateway API | 비활성 (`enable-gateway-api` 키 없음) |
| Cilium LB IPAM | 켜짐, CiliumLoadBalancerIPPool 없음, L2 announcement 없음 → LoadBalancer Service는 IP 미할당 |
| 이미지 레지스트리 | 내부 `base.registry.accordions.co.kr:5000`(실행 중 이미지 대부분). 마스터에서 docker.io·ghcr.io·cr.kgateway.dev 접근 가능(HTTP 401 응답 = 도달 가능) |
| 기존 Ingress | HAProxy Kubernetes Ingress 3.1.14 (`acc-system/haproxy-kubernetes-ingress` DS, hostNetwork, wrk03·wrk04, 포트 80/443/1024/6060, requests cpu 250m·mem 400Mi, limit 없음). IngressClass `haproxy` 1개, Ingress 리소스 0개 |
| 모니터링 | `acc-system` Prometheus(operator) + Thanos(querier/sidecar/store), node-exporter DS |

## Gateway API 사전 확인 (안전 규칙 3)
- `kubectl get crd | grep gateway.networking.k8s.io` → **없음** (Gateway API CRD 미설치, 소유자 충돌 없음)
- `kubectl get gatewayclass` → 리소스 타입 자체가 없음
- 결론: Phase 1에서 Gateway API CRD를 새로 설치해야 하며, 설치 전 사람 확인 필요

## 노출 방식 (2026-12-10 결정)
- NodePort + `externalTrafficPolicy: Local`, Envoy는 wrk03에 고정
- 사용 중인 NodePort: 30000, 30001, 30002, 30003, 30443, 30584, 31000, 32593
- 테스트용 예정: HTTP 31080, HTTPS 31443 → 호출 주소 `10.140.20.85:31080` / `10.140.20.85:31443`
- 기준선 HAProxy는 hostNetwork(NAT 없음), Envoy는 NodePort(kube-proxy iptables NAT) → 성능 비교 시 경로 차이 명시

## 테스트 노드 현황 (수집 시점)
| 노드 | 역할 | CPU 사용 | 메모리 사용 | requests(cpu/mem) | Pod 수 |
|---|---|---|---|---|---|
| wrk03 | 게이트웨이 | 57m (1%) | 739Mi (4%) | 567m / 852Mi | 9 |
| wrk04 | 부하 발생기 | 47m (1%) | 665Mi (4%) | 457m / 654Mi | 8 |

## 노드 파라미터 점검 (`check_node_settings.sh`)
결과 원본: `node-settings-wrk03.txt`, `node-settings-wrk04.txt`. **두 노드 모두 기준 미달 0건.**

| 항목 | 기준 | wrk03·wrk04 |
|---|---|---|
| net.core.somaxconn | ≥ 8192 | 32768 |
| net.core.netdev_max_backlog | ≥ 30000 | 30000 |
| net.ipv4.tcp_max_syn_backlog | ≥ 1024 | 2048 |
| rmem_max / wmem_max | ≥ 16777216 | 26214400 |
| nofile (shell / containerd) | ≥ 32767 | 65536 / 524288 |
| lxc*·cilium_* rp_filter (실효값) | 0 | 0 |

기준은 없지만 성능 해석에 영향 가능한 값(조치하지 않음, 보고만):
- `net.netfilter.nf_conntrack_max=131072`: kube-proxy가 iptables 모드라 NodePort 트래픽이 conntrack을 쓴다. P4(keep-alive off)·P5(동시 연결 10k)에서 테이블 포화 가능성 → 측정 중 `conntrack -C` 함께 기록
- `net.ipv4.ip_local_port_range=32768 60999`(약 28k 포트), `tcp_fin_timeout=60`: 부하 발생기(wrk04)의 keep-alive off 시나리오에서 ephemeral 포트 고갈 가능
- 노드당 4 vCPU: 부하 발생기 CPU 80% 무효 기준에 일찍 걸릴 수 있음. P1 최대 RPS는 부하 발생기 한계일 수 있으므로 함께 확인
- VMware VM이라 CPU steal 가능성 → 측정 중 노드 steal 값 기록

## gateway-api-bench Go 도구 확인
- go1.26.3(서버 설치본)으로 `tests/probe`, `routechange`, `rollout`, `attachedroutes`, `backendfailover` 빌드 성공
- `badconfig`는 Go 도구가 아니라 셸 스크립트(인라인 heredoc apply, `default` 네임스페이스) → 시나리오만 가져와 TC19 매니페스트로 재작성
- 각 도구는 클러스터 kubeconfig와 게이트웨이 주소를 사용. 대상 네임스페이스·백엔드 이미지(`howardjohn/hyper-server`) 의존 여부는 Phase 3 착수 시 플래그를 확인해 `gw-test`용으로 맞춘다

## 생성한 리소스
- 네임스페이스 `envoy-gateway-system`, `gw-test`, `gw-bench` (라벨 `purpose=gateway-api-eval`, `namespaces.yaml`)

## Phase 1 전 필요 사항
- Gateway API CRD 설치 승인 (현재 미설치)
- 이 서버에 `helm` 미설치 → 설치 필요
