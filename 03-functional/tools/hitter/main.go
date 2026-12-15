// hitter: 무중단 검증(TC06·TC17·TC20)용 연속 요청 도구. 표준 라이브러리만 사용.
//
//	hitter -url http://10.140.20.85:31080/ -host tc20.gw-test.local -c 4 -d 60s
//
// 응답 코드별 건수, 전송 에러, 200이 아닌 응답이 난 시점(시작 기준 초)을 출력한다.
// -stopfile 이 생기면 -d 전에 종료한다(스크립트에서 작업이 끝나는 시점에 멈추기 위함).
// 종료 코드: 모든 응답이 -expect 코드이면 0, 아니면 1.
package main

import (
	"crypto/tls"
	"flag"
	"fmt"
	"io"
	"net/http"
	"os"
	"sort"
	"strings"
	"sync"
	"time"
)

func main() {
	url := flag.String("url", "", "요청 URL")
	host := flag.String("host", "", "Host 헤더")
	conc := flag.Int("c", 4, "동시 워커 수")
	dur := flag.Duration("d", 60*time.Second, "최대 실행 시간")
	interval := flag.Duration("i", 10*time.Millisecond, "워커별 요청 간격")
	timeout := flag.Duration("t", 5*time.Second, "요청 타임아웃")
	newConn := flag.Bool("newconn", false, "요청마다 새 연결 (keep-alive 끔)")
	expect := flag.Int("expect", 200, "정상으로 볼 상태 코드")
	header := flag.String("hdr", "", "응답 헤더 이름: 값별 건수를 함께 집계 (예: x-pod)")
	stopFile := flag.String("stopfile", "", "이 파일이 생기면 종료")
	flag.Parse()
	if *url == "" {
		fmt.Fprintln(os.Stderr, "-url 필요")
		os.Exit(2)
	}

	tr := &http.Transport{
		TLSClientConfig:     &tls.Config{InsecureSkipVerify: true},
		DisableKeepAlives:   *newConn,
		MaxIdleConnsPerHost: *conc,
	}
	if *host != "" && strings.HasPrefix(*url, "https") {
		tr.TLSClientConfig.ServerName = *host
	}
	client := &http.Client{Transport: tr, Timeout: *timeout,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}

	var mu sync.Mutex
	codes := map[string]int{}
	hdrVals := map[string]int{}
	var bad []string
	start := time.Now()
	deadline := start.Add(*dur)
	stop := func() bool {
		if time.Now().After(deadline) {
			return true
		}
		if *stopFile != "" {
			if _, err := os.Stat(*stopFile); err == nil {
				return true
			}
		}
		return false
	}

	var wg sync.WaitGroup
	for w := 0; w < *conc; w++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for !stop() {
				req, _ := http.NewRequest("GET", *url, nil)
				if *host != "" {
					req.Host = *host
				}
				resp, err := client.Do(req)
				key, hv := "", ""
				if err != nil {
					key = "ERR"
					msg := err.Error()
					if i := strings.LastIndex(msg, ": "); i >= 0 {
						msg = msg[i+2:]
					}
					key = "ERR(" + msg + ")"
				} else {
					io.Copy(io.Discard, resp.Body)
					resp.Body.Close()
					key = fmt.Sprint(resp.StatusCode)
					if *header != "" {
						hv = resp.Header.Get(*header)
					}
				}
				mu.Lock()
				codes[key]++
				if hv != "" {
					hdrVals[hv]++
				}
				if key != fmt.Sprint(*expect) && len(bad) < 200 {
					bad = append(bad, fmt.Sprintf("%.2fs %s", time.Since(start).Seconds(), key))
				}
				mu.Unlock()
				time.Sleep(*interval)
			}
		}()
	}
	wg.Wait()

	total, okN := 0, codes[fmt.Sprint(*expect)]
	keys := make([]string, 0, len(codes))
	for k, v := range codes {
		total += v
		keys = append(keys, k)
	}
	sort.Strings(keys)
	fmt.Printf("hitter: %s host=%s c=%d elapsed=%.1fs total=%d ok(%d)=%d\n", *url, *host, *conc, time.Since(start).Seconds(), total, *expect, okN)
	for _, k := range keys {
		fmt.Printf("  code %-30s %d\n", k, codes[k])
	}
	if len(hdrVals) > 0 {
		for k, v := range hdrVals {
			fmt.Printf("  %s=%s %d\n", *header, k, v)
		}
	}
	if len(bad) > 0 {
		fmt.Printf("  non-%d 발생 시점(최대 200건): %s\n", *expect, strings.Join(bad, ", "))
		os.Exit(1)
	}
}
