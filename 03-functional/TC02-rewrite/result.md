# TC02 결과: **PASS**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: HTTPRoute URLRewrite (ReplacePrefixMatch, ReplaceFullPath, hostname)
- 재현: `./test.sh` (원시 출력: `output.txt`)

## 근거
- `/old/a/b` → `/new/a/b`, 쿼리 유지, `/older` 는 미매칭(404)
- 접두사 제거(`/strip` → `/`): `/strip`·`/strip/` → `/`, `/strip/a/` → `/a/` (중복 슬래시 없음)
- ReplaceFullPath: `/full/x/y` → `/fixed`
- hostname rewrite: 백엔드 Host = `backend.internal`, 원래 Host 는 `X-Forwarded-Host` 로 전달
