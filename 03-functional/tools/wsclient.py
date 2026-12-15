#!/usr/bin/env python3
"""최소 WebSocket 클라이언트 (표준 라이브러리만). TC10용.

  wsclient.py <ip> <port> <host> [--tls] [--path /ws] [--count N] [--hold 초 --every 초] [--idle 초]

  --count N   : 메시지 N개 에코 확인
  --hold S    : S초 동안 --every 초마다 메시지를 보내며 연결 유지 확인 (활성 연결)
  --idle S    : 메시지 없이 최대 S초 대기. 서버가 끊으면 끊긴 시점을 출력, 안 끊기면 마지막에 에코 확인 (유휴 연결)
결과는 마지막 줄에 'RESULT key=value ...' 로 출력한다.
"""
import argparse, base64, os, socket, ssl, struct, sys, time

ap = argparse.ArgumentParser()
ap.add_argument("ip"); ap.add_argument("port", type=int); ap.add_argument("host")
ap.add_argument("--tls", action="store_true"); ap.add_argument("--path", default="/ws")
ap.add_argument("--count", type=int, default=0)
ap.add_argument("--hold", type=int, default=0); ap.add_argument("--every", type=int, default=10)
ap.add_argument("--idle", type=int, default=0)
a = ap.parse_args()

def frame(op, payload):
    mask = os.urandom(4)
    n = len(payload)
    hdr = bytes([0x80 | op])
    if n < 126: hdr += bytes([0x80 | n])
    elif n < 65536: hdr += bytes([0x80 | 126]) + struct.pack(">H", n)
    else: hdr += bytes([0x80 | 127]) + struct.pack(">Q", n)
    return hdr + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(payload))

def recvn(s, n):
    b = b""
    while len(b) < n:
        c = s.recv(n - len(b))
        if not c: raise ConnectionError("closed by peer")
        b += c
    return b

def read_frame(s):
    h = recvn(s, 2); op = h[0] & 0x0F; n = h[1] & 0x7F
    if n == 126: n = struct.unpack(">H", recvn(s, 2))[0]
    elif n == 127: n = struct.unpack(">Q", recvn(s, 8))[0]
    return op, recvn(s, n)

def echo(s, msg):
    s.sendall(frame(0x1, msg.encode()))
    op, p = read_frame(s)
    return op == 0x1 and p.decode() == msg

t0 = time.time()
raw = socket.create_connection((a.ip, a.port), timeout=10)
s = ssl._create_unverified_context().wrap_socket(raw, server_hostname=a.host) if a.tls else raw
key = base64.b64encode(os.urandom(16)).decode()
s.sendall((f"GET {a.path} HTTP/1.1\r\nHost: {a.host}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
           f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n").encode())
resp = b""
while b"\r\n\r\n" not in resp:
    c = s.recv(1)
    if not c: break
    resp += c
status = resp.split(b" ", 2)[1].decode() if resp else "none"
pod = next((l.split(b": ", 1)[1].decode() for l in resp.split(b"\r\n") if l.lower().startswith(b"x-pod:")), "-")
print(f"upgrade status={status} pod={pod}")
if status != "101":
    print(f"RESULT upgrade={status} ok=0"); sys.exit(1)

res = {"upgrade": status, "pod": pod}
try:
    if a.count:
        ok = sum(echo(s, f"msg-{i}") for i in range(a.count))
        res["echo_ok"] = f"{ok}/{a.count}"
    if a.hold:
        sent = ok = 0; start = time.time()
        while time.time() - start < a.hold:
            sent += 1; ok += echo(s, f"hold-{sent}")
            time.sleep(a.every)
        res["hold_ok"] = f"{ok}/{sent}"; res["hold_sec"] = round(time.time() - start)
    if a.idle:
        s.settimeout(a.idle); start = time.time()
        try:
            data = s.recv(1)
            res["idle_closed_after"] = round(time.time() - start, 1)
            res["idle_close"] = "fin" if not data else "frame"
        except socket.timeout:
            s.settimeout(10)
            res["idle_survived"] = a.idle
            res["after_idle_echo"] = echo(s, "after-idle")
except Exception as e:
    res["error"] = f"{type(e).__name__}:{e}"; res["error_at"] = round(time.time() - t0, 1)
print("RESULT " + " ".join(f"{k}={v}" for k, v in res.items()))
