# 샘플 앱 소스 (Phase 2)

CI/CD에서 빌드할 이미지 3종. 각 디렉터리가 하나의 빌드 컨텍스트이며, Dockerfile은 컨텍스트 루트에 있다.

| 앱 | 컨텍스트 | 베이스 이미지 | 포트 | 용도 |
|---|---|---|---|---|
| echo | `echo/` | golang:1.24-alpine → gcr.io/distroless/static-debian12:nonroot | 8080 (HTTPS 8443 옵션) | TC01~05, 10, 11, 15, 17, 19, 20 |
| tomcat-sample | `tomcat-sample/` | tomcat:9.0-jdk17-temurin | 8080 | TC07, 08, 09, P6 |
| perf-backend | `perf-backend/` | nginxinc/nginx-unprivileged:1.28-alpine | 8080 | P1~P5 |

## 빌드 예시
```bash
REG=base.registry.accordions.co.kr:5000/gw-eval   # 실제 경로로 교체
TAG=0.1.0
for app in echo tomcat-sample perf-backend; do
  docker build -t $REG/$app:$TAG $app && docker push $REG/$app:$TAG
done
```

## 엔드포인트
### echo
| 경로 | 동작 |
|---|---|
| `/*` | 요청 정보를 JSON으로 응답 (pod, host, method, path, query, proto, tls, remoteAddr, headers, bodyBytes). 응답 헤더 `X-Pod` |
| `/status/{code}` | 지정 상태 코드로 응답 |
| `/delay?ms=N` | N ms 후 에코 응답 |
| `/ws` | WebSocket 에코 (text/binary 그대로 반환, ping→pong) |
| `/healthz` | readinessProbe |

환경 변수: `PORT`(8080), `TLS_PORT`(8443), `TLS_CERT`·`TLS_KEY`(둘 다 지정하면 HTTPS도 서빙, TC15 BackendTLSPolicy용)

### tomcat-sample
| 경로 | 동작 |
|---|---|
| `/` | pod hostname, 세션 ID(JSESSIONID), 세션 내 요청 횟수, 요청 헤더 출력 |
| `/sleep?s=N` | N초 후 응답 (최대 600) |
| `/upload` | POST/PUT 본문을 저장하지 않고 읽어서 수신 바이트 수 응답 |
| `/healthz` | readinessProbe |

### perf-backend
| 경로 | 응답 |
|---|---|
| `/1kb`, `/` | 1024바이트 고정 |
| `/10kb` | 10240바이트 고정 |
| `/healthz` | readinessProbe |

## 로컬 검증 결과 (2026-12-15, podman)
- echo: JSON 에코, `/status/503`→503, `/delay?ms=500`→0.50s, WebSocket 101 업그레이드 후 프레임 에코 확인
- tomcat-sample: 쿠키 재전송 시 같은 세션 ID·hits 증가, `/sleep?s=2`→2001ms, 100MB POST 수신 104857600바이트
- perf-backend: `/1kb` 1024B, `/10kb` 10240B (IPv4·IPv6)
