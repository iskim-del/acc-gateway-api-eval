# 03-functional 공통 함수. 각 TC의 test.sh에서 source 한다.
set -uo pipefail

CTX=kubernetes-admin@kubernetes
NS=gw-test
GW=${GW:-http://10.140.20.85:31080}
GWS=${GWS:-https://10.140.20.85:31443}
GW_IP=10.140.20.85
FN_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HITTER=$FN_DIR/tools/bin/hitter

if [ "$(kubectl config current-context)" != "$CTX" ]; then
  echo "kube context 불일치: $(kubectl config current-context) (기대값 $CTX). 중단." >&2
  exit 2
fi

PASS=0; FAIL=0
pass() { echo "  [PASS] $*"; PASS=$((PASS+1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }
info() { echo "  [INFO] $*"; }
step() { echo; echo "== $*"; }
# check "설명" 기대값 실제값
check() { if [ "$2" = "$3" ]; then pass "$1 (= $3)"; else fail "$1 (기대 $2, 실제 $3)"; fi; }
# check_re "설명" 정규식 실제값
check_re() { if [[ "$3" =~ $2 ]]; then pass "$1 ($3)"; else fail "$1 (기대 /$2/, 실제 $3)"; fi; }
summary() { echo; echo "RESULT: PASS=$PASS FAIL=$FAIL"; [ "$FAIL" -eq 0 ]; }

# 상태 코드만: hcode <host> <path> [curl 추가 옵션...]
hcode() { local h=$1 p=$2; shift 2; curl -s -o /dev/null -m 10 -w '%{http_code}' -H "Host: $h" "$@" "$GW$p"; }
# 본문: hbody <host> <path> [curl 추가 옵션...]
hbody() { local h=$1 p=$2; shift 2; curl -s -m 10 -H "Host: $h" "$@" "$GW$p"; }
# echo 응답 JSON에서 값 꺼내기: jget '<python 식, j가 JSON>'
jget() { python3 -c "import sys,json
try:
  j=json.load(sys.stdin); print($1)
except Exception as e: print('PARSE_ERROR')"; }

# Route가 Accepted 될 때까지 대기
wait_route() { kubectl -n "$NS" wait "httproute/$1" --timeout=60s \
  --for=jsonpath='{.status.parents[0].conditions[?(@.type=="Accepted")].status}'=True >/dev/null; }
# 지정 코드가 나올 때까지 최대 N초 대기: wait_code <host> <path> <code> [초]
wait_code() { local i; for i in $(seq "${4:-60}"); do [ "$(hcode "$1" "$2")" = "$3" ] && return 0; sleep 1; done; return 1; }
# 정책 status: pstatus <kind> <name>
pstatus() { kubectl -n "$NS" get "$1" "$2" -o jsonpath='{range .status.ancestors[*].conditions[*]}{.type}={.status}({.reason}) {end}'; }

# hitter 빌드 (없으면)
build_hitter() { [ -x "$HITTER" ] || (cd "$FN_DIR/tools/hitter" && go build -o "$HITTER" .); }
