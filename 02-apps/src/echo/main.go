// echo: Gateway API 검증용 HTTP 에코 서버 (표준 라이브러리만 사용).
//
//	GET  /...            요청 정보를 JSON으로 응답 (host, path, method, headers, remoteAddr, pod)
//	GET  /status/{code}  지정 상태 코드로 응답 (재시도·에러 TC용)
//	GET  /delay?ms=N     N밀리초 후 응답 (timeout TC용)
//	GET  /ws             WebSocket 에코 (TC10)
//	GET  /healthz        readinessProbe용
//
// 환경 변수: PORT(기본 8080), TLS_PORT(기본 8443), TLS_CERT/TLS_KEY(둘 다 있으면 HTTPS도 서빙, TC15)
package main

import (
	"bufio"
	"crypto/sha1"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"
)

var pod, _ = os.Hostname()

type echoResp struct {
	Pod        string              `json:"pod"`
	Host       string              `json:"host"`
	Method     string              `json:"method"`
	Path       string              `json:"path"`
	Query      string              `json:"query,omitempty"`
	Proto      string              `json:"proto"`
	TLS        bool                `json:"tls"`
	RemoteAddr string              `json:"remoteAddr"`
	Headers    map[string][]string `json:"headers"`
	BodyBytes  int64               `json:"bodyBytes"`
}

func echo(w http.ResponseWriter, r *http.Request) {
	n, _ := io.Copy(io.Discard, r.Body)
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("X-Pod", pod)
	enc := json.NewEncoder(w)
	enc.SetIndent("", "  ")
	_ = enc.Encode(echoResp{
		Pod: pod, Host: r.Host, Method: r.Method, Path: r.URL.Path, Query: r.URL.RawQuery,
		Proto: r.Proto, TLS: r.TLS != nil, RemoteAddr: r.RemoteAddr, Headers: r.Header, BodyBytes: n,
	})
}

func status(w http.ResponseWriter, r *http.Request) {
	code, err := strconv.Atoi(strings.TrimPrefix(r.URL.Path, "/status/"))
	if err != nil || code < 100 || code > 599 {
		http.Error(w, "bad status code", http.StatusBadRequest)
		return
	}
	w.Header().Set("X-Pod", pod)
	w.WriteHeader(code)
}

func delay(w http.ResponseWriter, r *http.Request) {
	ms, _ := strconv.Atoi(r.URL.Query().Get("ms"))
	select {
	case <-time.After(time.Duration(ms) * time.Millisecond):
		echo(w, r)
	case <-r.Context().Done():
	}
}

// ws: 최소 구현 RFC 6455 에코. 텍스트/바이너리 프레임을 그대로 돌려주고 ping에는 pong으로 응답한다.
func ws(w http.ResponseWriter, r *http.Request) {
	if !strings.EqualFold(r.Header.Get("Upgrade"), "websocket") {
		http.Error(w, "websocket upgrade required", http.StatusBadRequest)
		return
	}
	h := sha1.Sum([]byte(r.Header.Get("Sec-WebSocket-Key") + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"))
	conn, rw, err := http.NewResponseController(w).Hijack()
	if err != nil {
		return
	}
	defer conn.Close()
	rw.WriteString("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
		"Sec-WebSocket-Accept: " + base64.StdEncoding.EncodeToString(h[:]) + "\r\nX-Pod: " + pod + "\r\n\r\n")
	rw.Flush()
	for {
		op, payload, err := readFrame(rw.Reader)
		if err != nil {
			return
		}
		switch op {
		case 0x8: // close
			writeFrame(conn, 0x8, payload)
			return
		case 0x9: // ping
			op = 0xA
		case 0xA: // pong
			continue
		}
		if writeFrame(conn, op, payload) != nil {
			return
		}
	}
}

func readFrame(br *bufio.Reader) (byte, []byte, error) {
	var hdr [2]byte
	if _, err := io.ReadFull(br, hdr[:]); err != nil {
		return 0, nil, err
	}
	op, masked, n := hdr[0]&0x0F, hdr[1]&0x80 != 0, uint64(hdr[1]&0x7F)
	switch n {
	case 126:
		var b [2]byte
		if _, err := io.ReadFull(br, b[:]); err != nil {
			return 0, nil, err
		}
		n = uint64(binary.BigEndian.Uint16(b[:]))
	case 127:
		var b [8]byte
		if _, err := io.ReadFull(br, b[:]); err != nil {
			return 0, nil, err
		}
		n = binary.BigEndian.Uint64(b[:])
	}
	if n > 1<<20 {
		return 0, nil, io.ErrUnexpectedEOF
	}
	var mask [4]byte
	if masked {
		if _, err := io.ReadFull(br, mask[:]); err != nil {
			return 0, nil, err
		}
	}
	p := make([]byte, n)
	if _, err := io.ReadFull(br, p); err != nil {
		return 0, nil, err
	}
	if masked {
		for i := range p {
			p[i] ^= mask[i%4]
		}
	}
	return op, p, nil
}

func writeFrame(c net.Conn, op byte, p []byte) error {
	hdr := []byte{0x80 | op}
	switch n := len(p); {
	case n < 126:
		hdr = append(hdr, byte(n))
	case n < 1<<16:
		hdr = append(hdr, 126, byte(n>>8), byte(n))
	default:
		hdr = append(hdr, 127)
		hdr = binary.BigEndian.AppendUint64(hdr, uint64(n))
	}
	_, err := c.Write(append(hdr, p...))
	return err
}

func env(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}

func main() {
	mux := http.NewServeMux()
	mux.HandleFunc("/healthz", func(w http.ResponseWriter, _ *http.Request) { io.WriteString(w, "ok\n") })
	mux.HandleFunc("/status/", status)
	mux.HandleFunc("/delay", delay)
	mux.HandleFunc("/ws", ws)
	mux.HandleFunc("/", echo)

	if cert, key := os.Getenv("TLS_CERT"), os.Getenv("TLS_KEY"); cert != "" && key != "" {
		go func() {
			addr := ":" + env("TLS_PORT", "8443")
			log.Printf("echo HTTPS listening on %s (pod=%s)", addr, pod)
			log.Fatal(http.ListenAndServeTLS(addr, cert, key, mux))
		}()
	}
	addr := ":" + env("PORT", "8080")
	log.Printf("echo HTTP listening on %s (pod=%s)", addr, pod)
	log.Fatal(http.ListenAndServe(addr, mux))
}
