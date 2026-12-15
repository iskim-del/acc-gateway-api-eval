#!/usr/bin/env bash
# TC12 IP 허용/차단. 기준: SecurityPolicy authorization 으로 허용·차단 IP 각각 확인.
# 클라이언트: mst01(10.140.20.80, 로컬), mst02(10.140.20.81, ssh), wrk01(10.140.20.83, ssh)
cd "$(dirname "$0")" && source ../lib.sh
MST02=10.140.20.81; WRK01=10.140.20.83

step "적용"
kubectl apply -f manifest.yaml
for r in tc12-allow tc12-deny tc12-cidr; do
  wait_route $r
  for i in $(seq 30); do s=$(pstatus securitypolicy $r 2>/dev/null); [[ "$s" == *Accepted=True* ]] && break; sleep 1; done
  [[ "$s" == *Accepted=True* ]] || fail "SecurityPolicy $r 미적용"
  info "SecurityPolicy $r: $s"
done
wait_code tc12-allow.gw-test.local / 200; wait_code tc12-deny.gw-test.local / 403; sleep 2

# from <host|local> <route> <path> [추가 헤더]
from() {
  local src=$1 h=$2.gw-test.local p=$3 extra=${4:-}
  if [ "$src" = local ]; then
    curl -s -o /dev/null -m 10 -w '%{http_code}' -H "Host: $h" ${extra:+-H "$extra"} "$GW$p"
  else
    ssh -o BatchMode=yes -o ConnectTimeout=5 $src "curl -s -o /dev/null -m 10 -w '%{http_code}' -H 'Host: $h' ${extra:+-H '$extra'} $GW$p" 2>/dev/null
  fi
}

step "허용 목록 (기본 Deny, mst01 허용)"
check "mst01 → 200" 200 "$(from local tc12-allow /)"
check "mst02 → 403" 403 "$(from $MST02 tc12-allow /)"
check "mst02 /public (경로 규칙) → 200" 200 "$(from $MST02 tc12-allow /public/x)"
check "mst02 가 XFF: 10.140.20.80 위조 → 403 (XFF 신뢰 안 함)" 403 "$(from $MST02 tc12-allow / 'X-Forwarded-For: 10.140.20.80')"
info "차단 응답: $(ssh -o BatchMode=yes $MST02 "curl -s -m 5 -w ' (%{http_code})' -H 'Host: tc12-allow.gw-test.local' $GW/" 2>/dev/null)"

step "차단 목록 (기본 Allow, mst01 차단)"
check "mst01 → 403" 403 "$(from local tc12-deny /)"
check "mst02 → 200" 200 "$(from $MST02 tc12-deny /)"

step "CIDR 범위 (10.140.20.80/31)"
check "mst01(.80) → 200" 200 "$(from local tc12-cidr /)"
check "mst02(.81) → 200" 200 "$(from $MST02 tc12-cidr /)"
check "wrk01(.83) → 403" 403 "$(from $WRK01 tc12-cidr /)"

step "정책 없는 Route 영향 없음"
check "mst02 → tc11(정책 없음) 200" 200 "$(from $MST02 tc11 /)"

summary
