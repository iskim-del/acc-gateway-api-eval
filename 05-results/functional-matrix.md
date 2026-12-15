# 기능 매트릭스 (Phase 3)

- 대상: Envoy Gateway v1.10.0, Gateway API v1.6.1 (standard 채널), K8s v1.35.5, 2026-12-15
- 판정 근거·원시 출력: `03-functional/TCxx-*/result.md`, `output*.txt`
- kgateway 열은 2단계에서 채운다

| TC | 항목 | EG 결과 | 설정 방법 (사용 CRD) | 비고 |
|---|---|---|---|---|
| TC01 | Host·Path 라우팅 | PASS | HTTPRoute matches (Exact/PathPrefix/RegularExpression), hostnames | 경로 요소 단위 prefix, regex 전체 일치, 와일드카드 다단계 |
| TC02 | URL rewrite | PASS | HTTPRoute URLRewrite | prefix 교체·제거, full path, hostname |
| TC03 | Redirect | PASS | HTTPRoute RequestRedirect | port 미지정 시 리스너 포트 기준 → NodePort 환경에서 주의 |
| TC04 | 헤더 추가/삭제 | PASS | Request/ResponseHeaderModifier | |
| TC05 | 가중치 90/10 | PASS | backendRefs weight | 1000회 정확히 900:100 (결정적 분배) |
| TC06 | TLS + 인증서 교체 | PASS | Gateway HTTPS 리스너, Secret | 교체 0.3초 반영, 연속 요청 약 7,000건 에러 0 |
| TC07 | Sticky session | PASS (방식 주의) | BackendTrafficPolicy consistentHash Cookie | 게이트웨이 발급 쿠키 20/20. JSESSIONID 해시는 첫 로그인 50% 세션 유실. sessionPersistence 는 experimental 채널이라 미사용 |
| TC08 | 대용량 업로드 | PASS | 기본값 / BackendTrafficPolicy requestBuffer | 100MB·1GB 통과. **기본 제한 없음**(nginx 1m), 10Mi 초과 413 |
| TC09 | Timeout | PASS | HTTPRoute timeouts / BackendTrafficPolicy timeout | **기본 15초 504**(nginx 60s). HTTPRoute 값이 BTP 보다 우선 |
| TC10 | WebSocket | PASS (주의) | 기본값 / BTP streamIdleTimeout | 유휴 기본 5분 종료. **리스너 변경 시 기존 연결 끊김**(ISSUE-003) |
| TC11 | 클라이언트 IP | PASS | 기본값 / ClientTrafficPolicy proxyProtocol | NodePort Local 로 IP 보존, PROXY protocol 리스너 단위 적용 |
| TC12 | IP 허용/차단 | PASS | SecurityPolicy authorization | XFF 위조 무시. 정책 검증 실패 시 Route 만 열리는 운영 위험 |
| TC13 | Rate limit (local) | PASS | BackendTrafficPolicy rateLimit.local | Envoy Pod 단위 계산 |
| TC14 | OIDC (Keycloak) | 미실행 | (SecurityPolicy oidc 예정) | Keycloak 정보 대기 |
| TC15 | 백엔드 TLS | PASS | BackendTLSPolicy v1 | 백엔드와 HTTP/2 협상 |
| TC16 | 관측성 | 부분 | Envoy/컨트롤러 메트릭, EnvoyProxy telemetry.accessLog | 메트릭·로그 포맷 OK. 운영 Prometheus 연동은 확인 대기 |
| TC17 | 무중단 운영 | 부분 | rollout, BTP retry | 백엔드 롤아웃: 재시도 없으면 503 소수(앱 원인), 재시도 시 0. **게이트웨이 롤아웃 미실행**(ISSUE-006) |
| TC18 | ingress-nginx 변환 | 미실행 | ingress2gateway | 변환 대상 Ingress 대기 |
| TC19 | 잘못된 설정 격리 | **FAIL** | — | `%` 헤더 값 NACK 로 이후 Route 반영 중단, status 는 정상 표시(ISSUE-004) |
| TC20 | Route 수정 무중단 | **FAIL** (우회 가능) | — | 백엔드 변경 시 500/503(NC). 헤더 변경·가중치 전환은 에러 0 (ISSUE-005) |

## 요약
- PASS 14, 부분 2(TC16·TC17), FAIL 2(TC19·TC20), 미실행 2(TC14·TC18)
- FAIL 2건은 외부 보고서(gateway-api-bench, EG v1.9.3)와 같은 결과로, v1.10.0 에서도 재현됨
- ingress-nginx 대비 **기본값 차이**(body size 제한 없음, timeout 15초, WebSocket 유휴 5분)는 마이그레이션 때 Route 마다 명시적으로 설정해야 한다
