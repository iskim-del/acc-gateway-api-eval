#!/usr/bin/env bash
# TC11 클라이언트 IP 전달. 기준: X-Forwarded-For/Proto 값, PROXY protocol 수신(ClientTrafficPolicy).
cd "$(dirname "$0")" && source ../lib.sh
H=tc11.gw-test.local
ME=10.140.20.80          # 이 스크립트를 실행하는 mst01
OTHER=${OTHER:-10.140.20.81}  # ssh 가능한 다른 호스트 (mst02)
PP=31081

step "적용"
kubectl apply -f manifest.yaml
wait_route tc11 && wait_code $H / 200
for i in $(seq 30); do s=$(pstatus clienttrafficpolicy tc11-proxy-protocol); [[ "$s" == *Accepted=True* ]] && break; sleep 1; done
info "ClientTrafficPolicy tc11-proxy-protocol: $s"
sleep 3

hv() { python3 -c "import sys,json
j=json.load(sys.stdin); h=j['headers']
print(','.join(h.get('$1',['<없음>'])))"; }

step "기본 리스너 (http 31080 / https 31443)"
R=$(hbody $H /)
check "XFF = 클라이언트 IP($ME)" $ME "$(echo "$R" | hv X-Forwarded-For)"
check "X-Forwarded-Proto = http" http "$(echo "$R" | hv X-Forwarded-Proto)"
info "X-Envoy-External-Address=$(echo "$R" | hv X-Envoy-External-Address), X-Request-Id=$(echo "$R" | hv X-Request-Id), 백엔드 remoteAddr=$(echo "$R" | jget 'j["remoteAddr"]')"
R=$(curl -s -m 10 -k --resolve $H:31443:$GW_IP https://$H:31443/)
check "https: X-Forwarded-Proto = https" https "$(echo "$R" | hv X-Forwarded-Proto)"
check "https: XFF = $ME" $ME "$(echo "$R" | hv X-Forwarded-For)"
R=$(ssh -o BatchMode=yes -o ConnectTimeout=5 $OTHER "curl -s -m 10 -H 'Host: $H' $GW/" 2>/dev/null)
check "다른 호스트($OTHER)에서 요청 시 XFF = $OTHER" $OTHER "$(echo "$R" | hv X-Forwarded-For)"

step "클라이언트가 XFF를 위조해 보낸 경우 (X-Forwarded-For: 1.2.3.4)"
R=$(hbody $H / -H 'X-Forwarded-For: 1.2.3.4')
info "백엔드가 받은 XFF: $(echo "$R" | hv X-Forwarded-For)  (기본값은 기존 값 뒤에 실제 IP를 덧붙임)"
check "X-Envoy-External-Address 는 실제 IP" $ME "$(echo "$R" | hv X-Envoy-External-Address)"

step "PROXY protocol 리스너 (http-pp, NodePort $PP)"
R=$(curl -s -m 10 --haproxy-protocol -H "Host: $H" http://$GW_IP:$PP/)
check "curl --haproxy-protocol → XFF = $ME" $ME "$(echo "$R" | hv X-Forwarded-For)"
# PROXY v1 헤더에 임의 출발지(192.0.2.10)를 넣어 보냄: Envoy가 이 값을 클라이언트 IP로 쓰는지
R=$(python3 - $GW_IP $PP $H <<'PY'
import socket, sys
ip, port, host = sys.argv[1], int(sys.argv[2]), sys.argv[3]
s = socket.create_connection((ip, port), timeout=10)
s.sendall(f"PROXY TCP4 192.0.2.10 {ip} 40000 {port}\r\nGET / HTTP/1.1\r\nHost: {host}\r\nConnection: close\r\n\r\n".encode())
b = b""
while True:
    c = s.recv(65536)
    if not c: break
    b += c
print(b.split(b"\r\n\r\n", 1)[1].decode() if b"\r\n\r\n" in b else "")
PY
)
check "PROXY 헤더의 출발지(192.0.2.10)가 XFF로 전달" 192.0.2.10 "$(echo "$R" | hv X-Forwarded-For)"
C=$(curl -s -o /dev/null -m 5 -w '%{http_code}' -H "Host: $H" http://$GW_IP:$PP/ 2>/dev/null)
check "PROXY 헤더 없는 요청은 거부 (000=연결 종료)" 000 "$C"
check "PROXY 미적용 리스너(31080)는 영향 없음" 200 "$(hcode $H /)"

summary
