#!/usr/bin/env bash
# TC16 관측성. 기준: Prometheus 메트릭 노출(기존 Prometheus/Thanos 수집 가능 여부), access log 포맷 커스터마이즈.
cd "$(dirname "$0")" && source ../lib.sh
EGNS=envoy-gateway-system
RUN=$(date +%s)   # 로그 검색용 고유 경로
ENVOY_POD=$(kubectl -n $EGNS get pod -l gateway.envoyproxy.io/owning-gateway-name=eg -o jsonpath='{.items[0].metadata.name}')
TMP=$(mktemp -d); trap 'kill $(jobs -p) 2>/dev/null; rm -rf $TMP' EXIT

step "메트릭 노출"
kubectl -n $EGNS port-forward pod/$ENVOY_POD 29001:19001 >/dev/null 2>&1 &
kubectl -n $EGNS port-forward deploy/envoy-gateway 29002:19001 >/dev/null 2>&1 &
sleep 3
curl -s -m 20 localhost:29001/stats/prometheus > $TMP/envoy.prom
curl -s -m 20 localhost:29002/metrics > $TMP/ctrl.prom
ES=$(grep -vc '^#' $TMP/envoy.prom); EN=$(grep -v '^#' $TMP/envoy.prom | sed 's/[{ ].*//' | sort -u | wc -l)
CS=$(grep -vc '^#' $TMP/ctrl.prom);  CN=$(grep -v '^#' $TMP/ctrl.prom | sed 's/[{ ].*//' | sort -u | wc -l)
[ "$ES" -gt 0 ] && pass "Envoy /stats/prometheus 노출 (시계열 $ES개, 메트릭 이름 $EN개)" || fail "Envoy 메트릭 없음"
[ "$CS" -gt 0 ] && pass "컨트롤러 /metrics 노출 (시계열 $CS개, 메트릭 이름 $CN개)" || fail "컨트롤러 메트릭 없음"
info "현재 HTTPRoute $(kubectl -n $NS get httproute --no-headers | wc -l)개, Envoy cluster $(grep -c '^envoy_cluster_upstream_cx_total{' $TMP/envoy.prom)개 기준"
info "Envoy 시계열 상위 접두어: $(grep -v '^#' $TMP/envoy.prom | sed 's/[{ ].*//' | sed -E 's/^(envoy_[a-z]+_[a-z]+).*/\1/' | sort | uniq -c | sort -rn | head -6 | awk '{printf "%s=%s ", $2, $1}')"
info "Envoy 메트릭 포트: $(kubectl -n $EGNS get pod $ENVOY_POD -o jsonpath='{range .spec.containers[*].ports[*]}{.name}:{.containerPort} {end}')"
info "운영 Prometheus(acc-system) podMonitorSelector=$(kubectl -n acc-system get prometheus -o jsonpath='{.items[0].spec.podMonitorSelector}') namespaceSelector=$(kubectl -n acc-system get prometheus -o jsonpath='{.items[0].spec.podMonitorNamespaceSelector}') → PodMonitor 만 만들면 수집됨 (적용은 사람 확인 후: podmonitor.yaml.disabled)"

step "access log 기본 포맷"
L=""
for i in $(seq 30); do
  curl -s -o /dev/null -H 'Host: tc11.gw-test.local' "$GW/tc16-default-$RUN?x=1"
  L=$(kubectl -n $EGNS logs $ENVOY_POD -c envoy --since=60s | grep "tc16-default-$RUN" | tail -1)
  [ -n "$L" ] && break; sleep 1
done
info "기본: $(echo "$L" | cut -c1-600)"
[ -n "$L" ] && pass "기본 access log(JSON) stdout 출력" || fail "기본 access log 없음"

step "access log 커스텀 포맷 (EnvoyProxy telemetry.accessLog)"
T0=$(kubectl -n $EGNS get pod $ENVOY_POD -o jsonpath='{.metadata.uid}')
kubectl -n $EGNS patch envoyproxy eg-proxy --type merge --patch-file accesslog-custom.patch.yaml
ok=""
for i in $(seq 60); do
  curl -s -o /dev/null -H 'Host: tc11.gw-test.local' -H 'User-Agent: tc16-probe' "$GW/tc16-custom-$RUN"
  L=$(kubectl -n $EGNS logs -l gateway.envoyproxy.io/owning-gateway-name=eg -c envoy --since=20s 2>/dev/null | grep 'gw-eval-custom' | grep "tc16-custom-$RUN" | tail -1)
  [ -n "$L" ] && { ok=$i; break; }; sleep 1
done
[ -n "$ok" ] && pass "커스텀 포맷 반영 (${ok}s)" || fail "커스텀 포맷 60s 내 반영 안 됨"
info "커스텀: $L"
echo "$L" | python3 -c 'import sys,json; j=json.loads(sys.stdin.read()); print("  [INFO] 필드:", ",".join(sorted(j)))' 2>/dev/null
check "client_ip 필드 = 클라이언트 IP" 10.140.20.80 "$(echo "$L" | python3 -c 'import sys,json; print(json.loads(sys.stdin.read()).get("client_ip"))' 2>/dev/null)"
T1=$(kubectl -n $EGNS get pod -l gateway.envoyproxy.io/owning-gateway-name=eg -o jsonpath='{.items[0].metadata.uid}')
[ "$T0" = "$T1" ] && info "Envoy Pod 재시작 없이 반영" || info "Envoy Pod 가 교체됨 (EnvoyProxy telemetry 변경 시 롤아웃 발생)"

step "원복 (기본 access log)"
kubectl -n $EGNS patch envoyproxy eg-proxy --type merge --patch-file accesslog-reset.patch.yaml
summary
