# TC10 결과: **PASS (운영 주의: ISSUE-003)**

- 대상: Envoy Gateway v1.10.0 (Gateway API v1.6.1 standard), 실행일 2026-12-15
- 설정: 기본값(WebSocket 업그레이드 기본 허용), BackendTrafficPolicy timeout.http.streamIdleTimeout 1h
- 재현: `./test.sh` (원시 출력: `output*.txt`)

## 근거
- HTTP 101 업그레이드, 메시지 100개 에코 / WSS(https 리스너) 10개 에코
- 활성 연결: 300초 동안 10초 간격 메시지 30/30 성공
- 유휴 연결(기본값): **301초에 종료** (Envoy 기본 stream idle timeout 5분)
- 유휴 연결(streamIdleTimeout 1h): 420초 유휴 뒤에도 유지·에코 성공

## 비고
- 1차 실행(output 미보존)은 실행 중 Gateway 리스너(http-pp)를 추가해서 WebSocket 3개가 동시에 끊겼다 → 2차 실행(`output.txt`)은 변경 없이 PASS
- 원인 분리 실험(`listener-change.sh`, 결과 `listener-change-output.txt`, `listener-change-only-apply-output.txt`): Route 추가는 영향 없음, **리스너 설정 변경 시 42~52초 뒤 WebSocket 모두 종료**(drain 60초), HTTP keep-alive 요청은 에러 0 → `05-results/issues.md` ISSUE-003
- 마이그레이션 주의: ingress-nginx 의 `proxy-read-timeout`/`proxy-send-timeout` 으로 WebSocket 유휴 시간을 늘리던 서비스는 streamIdleTimeout 으로 옮겨야 한다. 기본 5분이면 끊긴다
