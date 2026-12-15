#!/usr/bin/env bash
# TC06 TLS 종단 + 인증서 교체.
# 기준: Secret 교체가 무중단 반영되고, 교체 중 연속 요청(신규 연결·keep-alive 모두) 에러 0건.
cd "$(dirname "$0")" && source ../lib.sh
H=tc06.gw-test.local
CA=certs/ca.crt
[ -f certs/secret-v1.yaml ] || ./gen-certs.sh
build_hitter
V1=$(openssl x509 -in certs/v1.crt -noout -serial | cut -d= -f2)
V2=$(openssl x509 -in certs/v2.crt -noout -serial | cut -d= -f2)
served() { echo | openssl s_client -connect $GW_IP:31443 -servername $H 2>/dev/null | openssl x509 -noout -serial 2>/dev/null | cut -d= -f2; }
hs() { curl -s -o /dev/null -m 10 -w '%{http_code}' --cacert $CA --resolve $H:31443:$GW_IP "$@"; }

step "적용"
kubectl apply -f certs/secret-v1.yaml -f manifest.yaml
wait_route tc06
for i in $(seq 60); do [ "$(hs https://$H:31443/)" = 200 ] && break; sleep 1; done

step "기본 동작"
check "HTTPS 200 (CA 검증 성공)" 200 "$(hs https://$H:31443/)"
R=$(curl -s -m 10 --cacert $CA --resolve $H:31443:$GW_IP https://$H:31443/)
check "백엔드가 받은 X-Forwarded-Proto" https "$(echo "$R" | jget 'j["headers"].get("X-Forwarded-Proto",["-"])[0]')"
check "제공 인증서 = v1" "$V1" "$(served)"
check "sectionName=https Route는 HTTP 리스너에서 404" 404 "$(hcode $H /)"
info "TLS 버전/암호: $(curl -s -o /dev/null -m 10 -w '%{ssl_verify_result}' --cacert $CA --resolve $H:31443:$GW_IP https://$H:31443/ -v 2>&1 | grep -E 'SSL connection using' | sed 's/^\* //')"
info "ALPN h2: $(curl -s -o /dev/null -m 10 -w '%{http_version}' --http2 --cacert $CA --resolve $H:31443:$GW_IP https://$H:31443/)"
info "TLS 1.1 거부 여부: $(curl -s -o /dev/null -m 10 -w '%{http_code}' --tlsv1.1 --tls-max 1.1 -k --resolve $H:31443:$GW_IP https://$H:31443/ 2>&1 || true) (000=핸드셰이크 실패=거부)"

rotate() { # rotate <secret 파일> <기대 serial> <라벨>
  local stop=$(mktemp -u) t0 t1 sec
  $HITTER -url https://$GW_IP:31443/ -host $H -c 4 -i 20ms -d 120s -newconn -stopfile $stop > /tmp/tc06-new.$$ 2>&1 &
  local p1=$!
  $HITTER -url https://$GW_IP:31443/ -host $H -c 4 -i 20ms -d 120s -stopfile $stop > /tmp/tc06-ka.$$ 2>&1 &
  local p2=$!
  sleep 5
  t0=$(date +%s.%N)
  kubectl apply -f "$1" >/dev/null
  for i in $(seq 120); do [ "$(served)" = "$2" ] && break; sleep 0.5; done
  t1=$(date +%s.%N)
  sec=$(python3 -c "print(round($t1-$t0,1))")
  sleep 5; touch $stop; wait $p1; local r1=$?; wait $p2; local r2=$?
  echo "-- $3 신규 연결 hitter"; cat /tmp/tc06-new.$$
  echo "-- $3 keep-alive hitter"; cat /tmp/tc06-ka.$$
  rm -f /tmp/tc06-new.$$ /tmp/tc06-ka.$$ $stop
  check "$3: 새 인증서 제공" "$2" "$(served)"
  info "$3: Secret apply → 새 인증서 제공까지 ${sec}s"
  check "$3: 신규 연결 요청 에러 0건" 0 "$r1"
  check "$3: keep-alive 요청 에러 0건" 0 "$r2"
}

step "인증서 교체 v1 → v2 (연속 요청 중)"
rotate certs/secret-v2.yaml "$V2" "v1→v2"
step "인증서 교체 v2 → v1 (원복, 연속 요청 중)"
rotate certs/secret-v1.yaml "$V1" "v2→v1"

info "Envoy Pod 재시작 여부(교체로 재시작되면 안 됨): $(kubectl -n envoy-gateway-system get pod -l gateway.envoyproxy.io/owning-gateway-name=eg -o jsonpath='{range .items[*]}{.metadata.name} restarts={.status.containerStatuses[0].restartCount} start={.status.startTime} {end}')"
summary
