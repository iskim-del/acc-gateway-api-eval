#!/usr/bin/env bash
# TC07 Sticky session. 기준: 같은 Pod 고정 유지(세션 ID 유지), Pod 장애 시 재분배.
cd "$(dirname "$0")" && source ../lib.sh
SESSIONS=${SESSIONS:-20}
REQS=${REQS:-10}
JAR=$(mktemp -d)
trap 'rm -rf $JAR' EXIT

step "적용"
kubectl apply -f manifest.yaml
wait_route tc07-gen && wait_route tc07-jsess
for p in tc07-gen tc07-jsess; do
  for i in $(seq 30); do s=$(pstatus backendtrafficpolicy $p); [[ "$s" == *Accepted=True* ]] && break; sleep 1; done
  info "BackendTrafficPolicy $p: $s"
done
wait_code tc07-gen.gw-test.local / 200; wait_code tc07-jsess.gw-test.local / 200; sleep 2

# 세션 1개: 쿠키 없이 첫 요청 → 이후 REQS회 쿠키 재전송. 출력: "첫pod 고유pod수 세션ID변경수"
session() { # session <host> <jar>
  local h=$1 jar=$2 pods=() sids=() out
  rm -f "$jar"
  for i in $(seq $((REQS+1))); do
    out=$(curl -s -m 10 -b "$jar" -c "$jar" -H "Host: $h" "$GW/")
    pods+=("$(echo "$out" | awk '/^pod:/{print $2}')")
    sids+=("$(echo "$out" | awk '/^sessionId:/{print $2}')")
  done
  echo "${pods[0]} $(printf '%s\n' "${pods[@]}" | sort -u | wc -l) $(printf '%s\n' "${sids[@]}" | sort -u | wc -l)"
}

for mode in gen jsess; do
  H=tc07-$mode.gw-test.local
  step "$mode: ${SESSIONS}개 세션 × $((REQS+1))회"
  stable=0; first_pods=""
  for s in $(seq $SESSIONS); do
    read -r p np ns <<<"$(session $H $JAR/c)"
    first_pods+="$p "
    [ "$np" = 1 ] && [ "$ns" = 1 ] && stable=$((stable+1))
    [ "$s" -le 3 ] && info "세션$s: 첫 Pod=$p 고유 Pod=$np 고유 세션ID=$ns"
  done
  info "첫 요청 분산: $(echo $first_pods | tr ' ' '\n' | sort | uniq -c | awk '{printf "%s=%s ", $2, $1}')"
  if [ $mode = gen ]; then
    check "gen: Pod·세션 ID가 끝까지 유지된 세션 수" $SESSIONS $stable
    info "발급 쿠키: $(curl -s -o /dev/null -D - -H "Host: $H" $GW/ | tr -d '\r' | grep -i '^set-cookie: GW-STICKY')"
  else
    info "jsess: Pod·세션 ID가 끝까지 유지된 세션 $stable/$SESSIONS (첫 요청 Pod와 JSESSIONID 해시 대상이 다르면 세션 1회 재생성)"
    # 두 번째 요청부터는 JSESSIONID가 고정되므로, 세션 확정 이후에는 고정되어야 함
    rm -f $JAR/j; curl -s -o /dev/null -c $JAR/j -H "Host: $H" $GW/        # 1회차
    for i in 1 2 3; do curl -s -o /dev/null -b $JAR/j -c $JAR/j -H "Host: $H" $GW/; done   # 세션 확정
    p=(); for i in $(seq 10); do p+=("$(curl -s -b $JAR/j -c $JAR/j -H "Host: $H" $GW/ | awk '/^pod:/{print $2}')"); done
    check "jsess: 세션 확정 후 10회 동일 Pod" 1 "$(printf '%s\n' "${p[@]}" | sort -u | wc -l)"
  fi
done

step "Pod 장애 시 재분배 (gen)"
H=tc07-gen.gw-test.local
rm -f $JAR/f
for i in 1 2; do curl -s -o /dev/null -b $JAR/f -c $JAR/f -H "Host: $H" $GW/; done
VICTIM=$(curl -s -b $JAR/f -c $JAR/f -H "Host: $H" $GW/ | awk '/^pod:/{print $2}')
info "세션이 붙은 Pod: $VICTIM → 삭제"
kubectl -n $NS delete pod "$VICTIM" --wait=false >/dev/null
codes=""; pods=""
for i in $(seq 40); do
  out=$(curl -s -m 10 -w '\n%{http_code}' -b $JAR/f -c $JAR/f -H "Host: $H" $GW/)
  codes+="$(echo "$out" | tail -1) "; pods+="$(echo "$out" | awk '/^pod:/{print $2}') "
  sleep 0.5
done
info "장애 직후 20초 응답 코드: $(echo $codes | tr ' ' '\n' | sort | uniq -c | awk '{printf "%s×%s ", $2, $1}')"
info "응답 Pod 순서(중복 축약): $(echo $pods | tr ' ' '\n' | uniq -c | awk '{printf "%s×%s → ", $2, $1}')"
NEWP=$(echo $pods | tr ' ' '\n' | tail -1)
[ -n "$NEWP" ] && [ "$NEWP" != "$VICTIM" ] && pass "다른 Pod로 재분배됨 ($NEWP)" || fail "재분배 확인 실패 (마지막 Pod=$NEWP)"
NON200=$(echo $codes | tr ' ' '\n' | grep -vc '^200$')
info "장애 구간 200 외 응답 $NON200건 (passive health check·retry 미설정 상태의 기본 동작)"
kubectl -n $NS rollout status deploy/tomcat-sample --timeout=180s >/dev/null
info "복구 후 Pod: $(kubectl -n $NS get pod -l app=tomcat-sample -o jsonpath='{range .items[*]}{.metadata.name}@{.spec.nodeName} {end}')"
sleep 3
P2=(); for i in $(seq 5); do P2+=("$(curl -s -b $JAR/f -c $JAR/f -H "Host: $H" $GW/ | awk '/^pod:/{print $2}')"); done
info "새 Pod 투입 후 같은 쿠키의 Pod: $(printf '%s\n' "${P2[@]}" | sort | uniq -c | awk '{printf "%s×%s ", $2, $1}') (해시 링 변경으로 이동할 수 있음)"

summary
