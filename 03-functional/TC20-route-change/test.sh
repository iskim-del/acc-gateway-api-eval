#!/usr/bin/env bash
# TC20 Route 수정 무중단. 연속 요청을 보내면서 HTTPRoute 를 ITER(기본 20)회 수정(A↔B: 백엔드 포트·필터).
# 기준: 전 구간 200만 나와야 PASS. 실패 시 상태 코드별 건수와 발생 시점 기록.
cd "$(dirname "$0")" && source ../lib.sh
ITER=${ITER:-20}; GAP=${GAP:-2}
# 교대로 적용할 두 파일과 각 파일의 x-variant 값. 기본: A↔B(백엔드 포트 변경). 비교: B=route-a2.yaml VB=a2 (헤더만 변경)
A=${A:-route-a.yaml}; VA=${VA:-a}; B=${B:-route-b.yaml}; VB=${VB:-b}
H=tc20.gw-test.local
build_hitter
TMP=$(mktemp -d); trap 'rm -rf $TMP' EXIT

step "적용"
kubectl apply -f base.yaml -f $A
wait_route tc20 && wait_code $H / 200
variant() { curl -s -o /dev/null -D - -m 3 -H "Host: $H" "$GW/" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-variant"{print $2}'; }
sleep 2

step "연속 요청 중 Route ${ITER}회 수정 (간격 ${GAP}s, $A ↔ $B)"
$HITTER -url "$GW/" -host $H -c ${C:-4} -i ${INTERVAL:-5ms} -d 600s -stopfile $TMP/stop -hdr x-variant > $TMP/hit 2>&1 &
HP=$!
sleep 3
T0=$(date +%s.%N)
lat=()
for i in $(seq $ITER); do
  if [ $((i % 2)) = 1 ]; then f=$B; v=$VB; else f=$A; v=$VA; fi
  t=$(date +%s.%N)
  echo "  $(python3 -c "print(f'{$t-$T0+3:6.2f}s')") 수정 $i → $v"
  kubectl apply -f $f >/dev/null
  # 반영 시간 측정 (최대 GAP*5초)
  for j in $(seq $((GAP*50))); do [ "$(variant)" = $v ] && break; sleep 0.1; done
  lat+=("$(python3 -c "print(round($(date +%s.%N)-$t,2))")")
  sleep $GAP
done
sleep 3; touch $TMP/stop; wait $HP; RC=$?
cat $TMP/hit
info "수정별 반영 시간(s): ${lat[*]}"
check "연속 요청 전 구간 200만 (hitter 종료 코드)" 0 $RC

summary
