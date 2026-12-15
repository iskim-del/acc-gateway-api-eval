# Gateway API 컨트롤러 검증 프로젝트 (Envoy Gateway → kgateway)

## 목적
ingress-nginx 대체 후보인 Gateway API 컨트롤러를 기능·성능 측면에서 검증한다.
1차 대상은 **Envoy Gateway(EG)**, 2차는 **kgateway**이며, 두 번째 단계에서는 동일한 시나리오와 스크립트를 재사용해 비교한다.
기준선(baseline)은 테스트 클러스터에 이미 운영 중인 **HAProxy Ingress**(`acc-system`, IngressClass `haproxy`)로 하고, 같은 조건에서 측정한다. (테스트 클러스터에 ingress-nginx가 없어 2026-12-10에 사람이 결정)

## 환경 정보 (작업 시작 전에 사람이 채움)
| 항목 | 값 |
|---|---|
| 대상 클러스터 / kube context | `kubernetes-admin@kubernetes` (iskim-host-cluster, Accordion 호스트 클러스터. 마스터 3·워커 4, 노드당 4 vCPU/16GB) |
| Kubernetes 버전 | `v1.35.5` (containerd 2.1.5, Rocky Linux 9.8) |
| CNI | Cilium `v1.18.4` (Gateway API 기능 활성 여부: `no`, kube-proxy-replacement=false, tunnel/geneve, LB IPAM 켜짐·IP 풀 없음) |
| Envoy 노출 방식 | NodePort + `externalTrafficPolicy: Local`, Envoy는 wrk03 고정 (2026-12-10 결정. LB는 Cilium 전역 변경이 필요해 제외) |
| 테스트 VIP 또는 NodePort | `10.140.20.85:31080` (HTTP), `10.140.20.85:31443` (HTTPS), `10.140.20.85:31081` (PROXY protocol 리스너 http-pp, TC11) |
| 이미지 레지스트리 | 내부 `base.registry.accordions.co.kr:5000`, 외부(docker.io·ghcr.io·cr.kgateway.dev) 접근 가능 |
| 게이트웨이 전용 노드 | 없음. 테스트 Pod는 wrk03·wrk04에만 배치(포트 충돌 없을 때). 게이트웨이 wrk03, 부하 발생기 wrk04 기준. 두 노드에 HAProxy Ingress(hostNetwork 80/443/1024/6060)가 함께 떠 있음 |
| 부하 발생기 위치 | 클러스터 내부 Pod (`gw-bench`, wrk04) |

값이 비어 있으면 추측하지 말고 먼저 사람에게 물어볼 것. `kubectl config current-context`를 확인해서 위 컨텍스트와 다르면 즉시 중단한다.

## 안전 규칙 (반드시 지킬 것)
1. 작업 범위는 아래 네임스페이스로 한정한다.
   - `envoy-gateway-system` (EG 컨트롤러)
   - `gw-test` (샘플 앱, Gateway, Route, Policy)
   - `gw-bench` (부하 발생기)
   - 나중에 kgateway를 진행할 때는 `kgateway-system`
2. **사람 확인 후에만 실행할 것**
   - Gateway API CRD 설치·업그레이드 (클러스터 전역 영향, Cilium Gateway API와 충돌 가능)
   - 위 네임스페이스 밖의 리소스 생성·수정·삭제
   - 노드 sysctl 변경, 노드 라벨·taint 변경
   - 기존 HAProxy Ingress와 IngressClass 설정 변경 (기준선 측정용 Ingress는 `gw-test`에만 만든다)
3. CRD 설치 전에 다음을 확인하고 결과를 보고한다.
   - `kubectl get crd | grep gateway.networking.k8s.io` : 이미 설치된 버전과 소유자(Cilium 등)
   - `kubectl get gatewayclass` : 기존 GatewayClass 존재 여부
4. 운영 트래픽이 흐르는 Service, Ingress, VIP는 절대 건드리지 않는다.
5. 모든 매니페스트는 파일로 저장한 뒤 `kubectl apply -f`로 적용한다. 인라인 heredoc apply는 금지한다. 변경 이력을 git에 남긴다.
6. 정리(cleanup)는 테스트 네임스페이스 단위로만 하고, 실행 전에 삭제 대상 목록을 보여준다.

## 디렉터리 구조
```
.
├── CLAUDE.md
├── 00-precheck/        # 노드 파라미터 점검, 클러스터 정보 수집 결과
├── 01-install/         # EG Helm values, 설치 스크립트 (버전 고정)
├── 02-apps/            # 샘플 앱 매니페스트
├── 03-functional/      # 기능 테스트 케이스별 매니페스트와 검증 스크립트
│   └── TCxx-<이름>/{manifest.yaml, test.sh, result.md}
├── 04-perf/            # k6 스크립트, 실행 스크립트, 원시 결과(json)
├── 05-results/         # 요약 보고서 (기능 매트릭스, 성능 비교표)
└── baseline-haproxy/   # HAProxy Ingress 비교용 Ingress 매니페스트
```

## Phase 0: 사전 점검
- 클러스터 정보(노드 수, 노드 스펙, K8s 버전, Cilium 설정)를 수집해 `00-precheck/cluster-info.md`에 기록한다.
- 게이트웨이가 뜰 노드와 부하 발생기 노드에서 `check_node_settings.sh`를 실행해 결과를 저장한다.
  - 성능에 직접 영향을 주는 항목: `net.core.somaxconn>=8192`, `net.core.netdev_max_backlog>=30000`, `net.ipv4.tcp_max_syn_backlog>=1024`, `nofile>=32767`, `rmem/wmem_max>=16777216`
  - Cilium: `lxc*`와 `cilium_*` 인터페이스의 `rp_filter=0`
  - 기준에 미달하는 항목은 고치지 말고 **보고만** 한다. 조치는 사람이 결정한다.
- 테스트 네임스페이스를 생성한다.

## Phase 1: Envoy Gateway 설치
- Helm 차트: `oci://docker.io/envoyproxy/gateway-helm`
- 버전은 `helm show chart`로 최신 안정 버전(v1.x)을 확인한다. 공식 compatibility matrix로 K8s 버전과 Gateway API 버전 호환을 확인한 뒤 **버전을 고정**한다. `latest`나 `v0.0.0-latest`는 사용하지 않는다.
- CRD 포함 여부는 기존 Gateway API CRD 상태에 따라 결정하고, 결정 전에 사람에게 확인받는다(안전 규칙 2·3).
- 외부 이미지 pull이 막혀 있으면 필요한 이미지 목록(컨트롤러, envoy proxy, ratelimit)을 뽑아 Harbor 미러링을 요청한다.
- EnvoyProxy CR로 다음을 설정한다.
  - replicas
  - resources (limit과 request를 같게 해서 성능 비교 조건을 고정)
  - 노드 배치
  - Service 타입 (환경 정보의 노출 방식 기준)
- 설치 후 확인:
  - `kubectl get gatewayclass`
  - Gateway `Programmed=True`
  - Envoy Pod Ready
- 설치 절차는 `01-install/install.sh`로 재현 가능하게 남긴다.

## Phase 2: 샘플 앱 (`gw-test` 네임스페이스)
| 이름 | 용도 | 요구사항 |
|---|---|---|
| `echo` | 라우팅·헤더·클라이언트 IP 검증 | 요청 Host, Path, 헤더, 원격 IP를 JSON으로 응답. replica 2개 |
| `tomcat-sample` | sticky session, 업로드, timeout | Tomcat 9 이상 + JSP 1장. 세션 ID, Pod hostname, 요청 헤더 출력. `/sleep?s=N` 지연 응답, `/upload` 대용량 POST 수신. replica 2개 이상 |
| `perf-backend` | 성능 측정용 | 고정 응답(약 1KB, 약 10KB)을 내는 nginx 정적 서버 또는 Go echo. 백엔드가 병목이 되지 않도록 replica와 리소스를 넉넉히 준다 |

- 이미지는 사내 Harbor에서 받을 수 있는 것을 우선 사용한다.
- 앱마다 Service를 두고, readinessProbe를 반드시 설정한다.

## Phase 3: 기능 검증
테스트 케이스마다 `03-functional/TCxx-*/`에 매니페스트, curl 기반 `test.sh`, `result.md`(PASS/FAIL, 근거 출력, 비고)를 남긴다.
FAIL이 나면 원인을 `egctl config envoy-proxy`, Envoy 로그, 리소스 status condition 순서로 조사하고 내용을 기록한다.

| TC | 항목 | 검증 기준 |
|---|---|---|
| TC01 | Host·Path 라우팅 (Exact/Prefix/Regex) | 의도한 백엔드로 라우팅, 접두사가 겹치는 경로가 오매칭되지 않음 |
| TC02 | URL rewrite (prefix 교체) | 백엔드가 받는 path 확인 |
| TC03 | Redirect (http→https, 경로) | 상태 코드와 Location 헤더 |
| TC04 | 요청·응답 헤더 추가/삭제 | echo 응답으로 확인 |
| TC05 | 가중치 라우팅 (90/10) | 1000회 요청 시 분포 오차 ±5% 이내 |
| TC06 | TLS 종단 + 인증서 교체 | Secret 교체 후 무중단 반영. 교체 중 연속 요청에서 에러 0건 |
| TC07 | Sticky session (JSESSIONID) | BackendTrafficPolicy의 cookie 기반 consistent hash 또는 session persistence로 같은 Pod 고정 유지. Pod 장애 시 재분배 동작 |
| TC08 | 대용량 업로드 | 100MB POST 성공. 제한값 설정과 초과 시 413 확인 |
| TC09 | Timeout | `/sleep?s=120` 요청. 기본값 동작과 BackendTrafficPolicy·HTTPRoute timeout 설정 후 동작 비교 |
| TC10 | WebSocket | 업그레이드 성공, 장시간 연결 유지 |
| TC11 | 클라이언트 IP 전달 | X-Forwarded-For/Proto 값. 앞단 HAProxy를 쓰는 경우 PROXY protocol 수신(ClientTrafficPolicy) |
| TC12 | IP 허용/차단 | SecurityPolicy authorization으로 허용·차단 IP 각각 확인 |
| TC13 | Rate limit (local) | 임계치 초과 시 429 |
| TC14 | OIDC (Keycloak) | 미인증 시 Keycloak 리다이렉트, 로그인 후 접근. Keycloak 정보는 사람에게 받는다 |
| TC15 | 백엔드 TLS | BackendTLSPolicy로 HTTPS 백엔드 연결 |
| TC16 | 관측성 | Prometheus 메트릭 노출(기존 Prometheus/Thanos에서 수집 가능 여부), access log 포맷 커스터마이즈 |
| TC17 | 무중단 운영 | Envoy Pod 롤링 재시작 중 연속 요청 에러율, HPA·PDB 적용. **백엔드 롤아웃과 게이트웨이 롤아웃을 분리 측정**하고 둘 다 연속 요청 200만 나와야 PASS (참고: gateway-api-bench `rollout.sh`) |
| TC18 | ingress-nginx 변환 | 실제 사용 중인 Ingress의 annotation 목록을 export하고 ingress2gateway로 변환. 변환 결과가 위 TC와 동일하게 동작하는지 대조. 변환이 안 되는 annotation은 목록화 |
| TC19 | 잘못된 설정 격리 | ① 정상 Route 적용·동작 확인 → ② 잘못된 Route 적용 → ③ 다른 정상 Route 적용. ③이 반영되면 PASS. ②의 Route status가 실제 상태(Accepted/Programmed)와 일치하는지도 기록 (참고: `badconfig.sh`, 외부 보고서에서 EG·kgateway 모두 FAIL 보고) |
| TC20 | Route 수정 무중단 | 연속 요청을 보내면서 기존 HTTPRoute를 20회 수정(백엔드·헤더 등). 전 구간 200만 나와야 PASS. 실패 시 상태 코드별 건수와 발생 시점 기록 (참고: `routechange.sh`, 외부 보고서에서 EG FAIL 보고) |

참고: AJP(mod_jk)는 Gateway API 범위 밖이다. AJP를 쓰는 시스템은 HTTP 전환 필요 여부를 "비고"로 정리만 한다.

## Phase 4: 성능 테스트 (`gw-bench` 네임스페이스)
- 도구는 **k6**를 사용하고, 필요하면 fortio로 교차 확인한다. 고정 RPS 방식(`constant-arrival-rate`)으로 측정해 coordinated omission을 피한다.
- 부하 발생기는 게이트웨이 Pod와 다른 노드에 배치한다. 부하 발생기 자체의 CPU가 80%를 넘으면 그 결과는 무효로 처리한다.
- **비교 조건 고정**: 같은 노드, 같은 replica 수, 같은 CPU/메모리 limit, 같은 백엔드(`perf-backend`). 조건은 `04-perf/conditions.md`에 기록한다.

| 시나리오 | 내용 |
|---|---|
| P1 처리량 한계 | 1KB 응답, keep-alive, HTTP. RPS를 단계별로 올리며 p99 < 100ms와 에러율 < 0.1%를 유지하는 최대 RPS 측정 |
| P2 지연시간 | 고정 RPS(P1 한계의 50%·80%)에서 p50/p90/p99/p999 |
| P3 TLS | P1·P2를 HTTPS로 재측정 |
| P4 연결 처리 | keep-alive off. 신규 연결 비율이 높은 경우 |
| P5 동시 연결 | 동시 연결 1k/5k/10k 유지 시 메모리와 지연. 추가로 30초짜리 장시간 요청을 유지한 상태에서 P7의 설정 변경을 수행해 Envoy 메모리 변화 측정 (참고: `keepalive.sh`) |
| P6 Tomcat 경로 | `tomcat-sample` 대상 현실 시나리오 (참고용) |
| P7 컨트롤플레인 확장성 | HTTPRoute 100/500/1000/2000개 생성 시 컨트롤러 메모리·CPU, 신규 Route가 반영되기까지 걸리는 시간, Envoy 메모리. 추가 측정: ① 생성 후 Route·Pod를 주기적으로 변경하는 정상 상태(steady-state) 구간의 컨트롤러 CPU ② 전체 삭제 후 컨트롤러·Envoy 메모리 반환 여부 ③ 컨트롤러→Envoy 네트워크 사용량(xDS) ④ Envoy 메트릭 시계열 수 (참고: `route-load.sh`) |
| P8 Route 전파 지연 | 신규 HTTPRoute 적용 후 404→200 전환까지 걸리는 시간. 순차 방식(1개 적용 후 대기 반복)과 burst 방식(연속 적용) 각각 측정, 분포(p50/p99/max)와 배치 처리 패턴 기록 (참고: `probe.sh`) |

- 각 시나리오는 워밍업 1분, 측정 5분, 3회 반복하고 중앙값을 사용한다.
- 함께 수집할 지표: Envoy·컨트롤러 Pod CPU/메모리(Prometheus 쿼리 결과 저장), 노드 CPU, 소켓 상태(`ss -s`).
- 같은 시나리오를 `baseline-haproxy/`의 HAProxy Ingress에서도 실행한다. HAProxy는 hostNetwork(NAT 없음)라 경로 차이가 있음을 결과에 명시한다.

## 결과물 (`05-results/`)
- `functional-matrix.md`: TC별 PASS/FAIL/부분지원, 설정 방법(사용한 CRD), 비고
- `perf-report.md`: 시나리오별 비교표(HAProxy / EG / 이후 kgateway), 그래프용 CSV, 측정 조건, 이상치와 해석
- `issues.md`: 발견한 문제, 원인, 우회 방법
- 숫자는 원시 결과 파일에서 계산한다. 추정치나 기억에 의존한 수치를 쓰지 않는다.
- 결과 해석 시 Phase 0의 노드 파라미터가 표준에 미달했던 항목이 있으면 영향 가능성을 함께 적는다.

## 작업 방식
- Phase 순서대로 진행하고, Phase가 끝날 때마다 요약을 보고한 뒤 다음 Phase로 넘어간다.
- 문서 확인이 필요하면 https://gateway.envoyproxy.io 공식 문서의 **설치한 버전에 해당하는** 페이지를 기준으로 한다. CRD 필드는 `kubectl explain`으로 실제 설치된 스키마를 확인한다.
- 한국어로 보고한다.

## 참고 자료
- **howardjohn/gateway-api-bench** (https://github.com/howardjohn/gateway-api-bench, v3 보고서 2026-11 기준)
  - 테스트 버전: Envoy Gateway v1.9.3, kgateway v2.5.0, Gateway API v1.6.3 (experimental). 단일 노드 kind 환경
  - TC17·TC19·TC20, P5·P7·P8의 시나리오와 판정 기준을 여기서 가져왔다. 우리 결과와 다르면 버전·환경 차이를 함께 기록한다.
  - 주요 보고 내용(검증 대상, 그대로 믿지 말 것):
    - EG: 잘못된 Route 하나가 이후 설정 반영을 막음, Route 수정 중 503·500 발생, Envoy cluster를 Route 단위로 생성해 Route 수가 많으면 메모리 증가, steady-state 컨트롤러 CPU 1 vCPU 초과
    - kgateway: 잘못된 Route가 이후 설정 반영을 막음, Service 포트 단위로 cluster를 만들어 미사용 포트까지 메모리 사용
    - EG·kgateway 모두 기본 메트릭 시계열 수가 30만 개 이상. TC16에서 기존 Prometheus/Thanos 수집 시 부하와 필터링 방법을 반드시 확인
  - 저자는 Istio·kgateway·Agentgateway와 이해관계가 있다고 명시했다. 결론은 우리 측정값으로만 낸다.
  - **스크립트를 그대로 실행하지 않는다.** 클러스터 전역 CRD 설치, 허용 범위 밖 네임스페이스(`default`, `monitoring` 등) 사용, 인라인 heredoc apply, 외부 이미지·도구(`howardjohn/hyper-server`, `pilot-load`) 사용이 안전 규칙과 충돌한다. 시나리오와 판정 기준만 가져와 `gw-test`·`gw-bench`용 매니페스트 파일로 다시 작성한다.
  - Go 테스트 도구(`tests/probe`, `routechange`, `rollout`, `badconfig`)는 Phase 0에서 빌드·재사용 가능 여부와 필요 이미지를 확인해 보고한다.

## 이후: kgateway 단계
EG 검증이 끝나면 `kgateway-system`에 kgateway를 설치하고, `02-apps`와 `04-perf`는 그대로 재사용한다. `03-functional`은 kgateway의 정책 CRD로 다시 작성해 같은 TC 번호로 결과를 비교한다. 두 컨트롤러를 동시에 띄울 경우 GatewayClass 이름과 노출 포트가 충돌하지 않게 한다.
