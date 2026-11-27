#!/usr/bin/env bash
# Congestion-control comparison on the cc-lab testbed, in two bottleneck modes:
#   fifo : deep FIFO buffer, no ECN marking  -> loss-based CC bloats the queue
#   ecn  : rate limit + CoDel ECN marking     -> DCTCP keeps the queue tiny
# Metric: per-flow TCP RTT reported by iperf3 itself (mean/max), which is robust
# (unlike a concurrent ICMP ping, whose non-ECN packets CoDel drops under load).
#
# Run AFTER setup.sh, as root:  sudo ./measure.sh
# Env: MODE=both|fifo|ecn  RATE=10mbit  BASE=40ms  LIMIT=10000  TARGET=5ms  DUR=15
set -uo pipefail

LAB=cc-lab; H1=clab-${LAB}-h1; H2=clab-${LAB}-h2; IF=eth1; SRV=10.0.0.2
MODE=${MODE:-both}
RATE=${RATE:-10mbit}; BASE=${BASE:-40ms}; LIMIT=${LIMIT:-10000}; TARGET=${TARGET:-5ms}
DUR=${DUR:-15}; ALGOS=${ALGOS:-"cubic bbr dctcp"}
HALF=$(( ${BASE%ms} / 2 ))

modprobe tcp_bbr   2>/dev/null || true
modprobe tcp_dctcp 2>/dev/null || true
for H in "$H1" "$H2"; do docker exec "$H" sysctl -qw net.ipv4.tcp_ecn=1 2>/dev/null || true; done

set_bottleneck() {
  local m="$1"
  for H in "$H1" "$H2"; do docker exec "$H" tc qdisc del dev "$IF" root 2>/dev/null || true; done
  if [ "$m" = ecn ]; then
    docker exec "$H1" tc qdisc add dev "$IF" root handle 1: htb default 10
    docker exec "$H1" tc class add dev "$IF" parent 1: classid 1:10 htb rate "$RATE" ceil "$RATE"
    docker exec "$H1" tc qdisc add dev "$IF" parent 1:10 handle 20: codel limit 1000 target "$TARGET" interval 100ms ecn
    docker exec "$H2" tc qdisc add dev "$IF" root netem delay "$BASE" limit 10000
    echo "MODE=ecn  | h1: htb $RATE + codel ecn (target $TARGET)   h2: delay $BASE"
  else
    for H in "$H1" "$H2"; do docker exec "$H" tc qdisc add dev "$IF" root netem rate "$RATE" delay "${HALF}ms" limit "$LIMIT"; done
    echo "MODE=fifo | deep FIFO: netem rate $RATE, delay ${HALF}ms each way, limit $LIMIT pkts (no ECN)"
  fi
}

measure() {
  docker exec "$H2" pkill -f 'iperf3 -s' 2>/dev/null || true; sleep 1
  docker exec -d "$H2" iperf3 -s; sleep 1
  printf "%-8s %12s %14s %14s\n" "CC" "Thr(Mbps)" "RTT_avg(ms)" "RTT_max(ms)"
  printf "%-8s %12s %14s %14s\n" "--------" "---------" "-----------" "-----------"
  for cc in $ALGOS; do
    docker exec "$H1" iperf3 -c "$SRV" -C "$cc" -t "$DUR" -J 2>/dev/null | python3 -c "
import sys,json
cc='$cc'
try:
    d=json.load(sys.stdin)
    if 'error' in d: print('%-8s   FAILED: %s'%(cc,d['error'])); sys.exit()
    thr=d['end']['sum_received']['bits_per_second']/1e6
    s=d['end']['streams'][0]['sender']
    print('%-8s %12.2f %14.1f %14.1f'%(cc, thr, s['mean_rtt']/1000.0, s['max_rtt']/1000.0))
except Exception as ex:
    print('%-8s   PARSE-FAIL: %s'%(cc,ex))
"
    sleep 2
  done
  docker exec "$H2" pkill -f 'iperf3 -s' 2>/dev/null || true
}

echo "Idle RTT:"; docker exec "$H1" ping -c3 -q "$SRV" 2>/dev/null | tail -1; echo

for m in $( [ "$MODE" = both ] && echo "fifo ecn" || echo "$MODE" ); do
  set_bottleneck "$m"
  measure
  echo
done
echo "Done."
