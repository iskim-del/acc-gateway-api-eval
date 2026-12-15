# TC14 결과: **미실행 (정보 대기)**

OIDC(Keycloak) 검증에는 다음 정보가 필요하다 (CLAUDE.md: Keycloak 정보는 사람에게 받는다).
- Keycloak issuer URL (예: `https://keycloak.example/realms/<realm>`), 클러스터에서 접근 가능 여부
- 테스트용 client ID / client secret (confidential client), redirect URI 등록: `https://tc14.gw-test.local:31443/oauth2/callback`
- 테스트 계정 1개
- 설정 예정: SecurityPolicy `oidc` (clientSecret 은 gw-test Secret), 미인증 시 302 → Keycloak, 로그인 후 접근, 로그아웃 경로
