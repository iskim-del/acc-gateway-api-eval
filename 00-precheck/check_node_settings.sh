#!/bin/bash
# 노드 파라미터 점검 (읽기 전용, 변경하지 않음)
# 사용: ./check_node_settings.sh            (로컬 노드)
#       ssh <node> 'bash -s' < check_node_settings.sh
fail=0
chk() { # name actual min
  local r=PASS; [ -z "$2" ] && r=UNKNOWN || { [ "$2" -ge "$3" ] 2>/dev/null || r=FAIL; }
  [ "$r" != PASS ] && fail=$((fail+1))
  printf '%-34s %-12s >= %-10s %s\n' "$1" "${2:-n/a}" "$3" "$r"
}
echo "== $(hostname)  $(date '+%F %T %Z')  kernel $(uname -r)"
echo "-- sysctl"
chk net.core.somaxconn            "$(sysctl -n net.core.somaxconn)"            8192
chk net.core.netdev_max_backlog   "$(sysctl -n net.core.netdev_max_backlog)"   30000
chk net.ipv4.tcp_max_syn_backlog  "$(sysctl -n net.ipv4.tcp_max_syn_backlog)"  1024
chk net.core.rmem_max             "$(sysctl -n net.core.rmem_max)"             16777216
chk net.core.wmem_max             "$(sysctl -n net.core.wmem_max)"             16777216
echo "-- nofile"
chk "ulimit -n (login shell)"     "$(ulimit -n)"                               32767
cn=$(systemctl show containerd -p LimitNOFILE --value 2>/dev/null); [ "$cn" = infinity ] && cn=1048576
chk "containerd LimitNOFILE"      "$cn"                                         32767
chk fs.file-max                   "$(sysctl -n fs.file-max)"                    32767
echo "-- 참고(기준 없음)"
for k in net.ipv4.ip_local_port_range net.ipv4.tcp_tw_reuse net.ipv4.tcp_fin_timeout net.netfilter.nf_conntrack_max net.ipv4.conf.all.rp_filter net.ipv4.conf.default.rp_filter; do
  printf '%-34s %s\n' "$k" "$(sysctl -n $k 2>/dev/null | tr '\t' ' ')"; done
echo "-- rp_filter (lxc*, cilium_*: 0 이어야 함)"
for f in /proc/sys/net/ipv4/conf/lxc*/rp_filter /proc/sys/net/ipv4/conf/cilium_*/rp_filter; do
  [ -e "$f" ] || continue; i=$(basename $(dirname $f)); v=$(cat $f)
  # 실효값은 max(all, iface)
  a=$(cat /proc/sys/net/ipv4/conf/all/rp_filter); e=$(( v>a ? v : a ))
  r=PASS; [ "$e" -ne 0 ] && { r=FAIL; fail=$((fail+1)); }
  printf '%-34s iface=%s effective=%s %s\n' "$i" "$v" "$e" "$r"
done
echo "-- CPU/메모리/CPU governor"
echo "cpus=$(nproc) mem=$(free -g | awk '/Mem/{print $2}')GiB governor=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo n/a) virt=$(systemd-detect-virt)"
echo "== 결과: 미달/불명 ${fail}건"
