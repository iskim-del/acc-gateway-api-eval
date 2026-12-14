# Phase 2: 샘플 앱 배포 (`gw-test`)

## 이미지 (2026-12-15 CI 빌드, 매니페스트에는 digest로 고정)
| 앱 | 이미지 | digest | 소스 |
|---|---|---|---|
| echo | `base.registry.accordions.co.kr:5000/echo:latest` | `sha256:ff385314788c59c45639f12a3ff0ac02551c39948c73c07569c2be25ecd98f79` | `src/echo` |
| perf-backend | `base.registry.accordions.co.kr:5000/nginx:latest` | `sha256:d7472a3e3d697cf0293a697d9d9c9977833529aa045679b2c549ecd08e17a887` | `src/perf-backend` |
| tomcat-sample | `base.registry.accordions.co.kr:5000/tomcat:demo` | `sha256:55a2a5c6ec5454a3713951011e7c962cc78df5eb12db7cebd1098fc4d9e20650` | `src/tomcat-sample` |

- 이미지 config의 history(COPY·EXPOSE·USER 순서)로 `src/` Dockerfile에서 빌드된 것임을 확인했다.
- `nginx` 저장소에는 일반 nginx 태그(`stable-alpine`, `1.31.2-alpine`)도 함께 있으므로 태그만으로 구분하지 말고 digest를 기준으로 한다.
- 레지스트리는 인증 없이 pull 가능 (imagePullSecret 불필요).

## 배포
```bash
kubectl apply -f echo.yaml -f tomcat-sample.yaml -f perf-backend.yaml
kubectl apply -f smoke-route.yaml   # 선택: Gateway 경유 스모크 테스트용
```

| 앱 | replica | requests | limits | 배치 |
|---|---|---|---|---|
| echo | 2 | 50m / 32Mi | 500m / 128Mi | wrk03·wrk04 1개씩 (topologySpread) |
| tomcat-sample | 2 | 200m / 512Mi | 1 / 1Gi | wrk03·wrk04 1개씩 |
| perf-backend | 2 | 500m / 128Mi | 500m / 128Mi (request=limit) | wrk03·wrk04 1개씩 |

- 모든 앱에 `/healthz` readinessProbe·livenessProbe 설정 (tomcat은 startupProbe 추가).
- Service는 모두 ClusterIP `80 → 8080(http)`.
- 리소스는 wrk03 여유(배포 전 CPU request 2577m/4000m, Envoy 2 vCPU 포함)를 고려해 작게 잡았다. 배포 후 wrk03 CPU request 약 3327m(83%).

## 주의 (Phase 4 전에 확인)
- perf-backend는 Pod당 CPU 500m이다. nginx `worker_processes auto`가 노드 코어 수(4)만큼 워커를 띄우므로 limit에 걸리면 CFS throttling이 생긴다. P1에서 백엔드 CPU 사용률·throttling(`container_cpu_cfs_throttled_periods_total`)을 함께 보고, 병목이면 replica를 늘리거나 limit을 올린 뒤 `04-perf/conditions.md`에 기록한다.
- perf-backend 1개가 Envoy와 같은 wrk03에 있다. 성능 측정 시 노드 CPU 경합 요인으로 기록한다.

## 스모크 테스트 결과 (2026-12-15, `Host: smoke.gw-test.local`, `http://10.140.20.85:31080`)
| 확인 | 결과 |
|---|---|
| HTTPRoute `smoke` | Accepted=True, ResolvedRefs=True |
| echo `/echo/hello` | 백엔드 path `/hello`(rewrite 정상), `X-Forwarded-For: 10.140.20.80`(클라이언트 mst01 IP 보존), `X-Forwarded-Proto: http` |
| echo 분산 | 6회 요청 → 2개 Pod에 2:4 분산 |
| echo `/status/503` | 503 |
| tomcat `/` | 쿠키 재전송 시 같은 세션 ID, hits 1→2 |
| tomcat `/sleep?s=1` | 1000ms 후 응답 |
| tomcat `/upload` 10MB | 10485760바이트 수신 |
| perf `/1kb`, `/10kb` | 200, 1024B / 10240B |
