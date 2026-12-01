#!/usr/bin/env bash
set -uo pipefail

MIN_INTERVAL="${MIN_INTERVAL:-300}"
MAX_INTERVAL="${MAX_INTERVAL:-1200}"

# CPU 目标负载：占整机 CPU 的百分比区间（0-100），自动按当前核数换算
CPU_LOAD_MIN_PERCENT="${CPU_LOAD_MIN_PERCENT:-10}"
CPU_LOAD_MAX_PERCENT="${CPU_LOAD_MAX_PERCENT:-40}"
CPU_MIN_SEC="${CPU_MIN_SEC:-5}"
CPU_MAX_SEC="${CPU_MAX_SEC:-30}"
CPU_CORES_PERCENT="${CPU_CORES_PERCENT:-100}"

# 内存目标占用：占系统总内存的百分比区间（0-100），自动按当前内存换算成 MB
MEM_LOAD_MIN_PERCENT="${MEM_LOAD_MIN_PERCENT:-5}"
MEM_LOAD_MAX_PERCENT="${MEM_LOAD_MAX_PERCENT:-20}"
MEM_HOLD_SEC="${MEM_HOLD_SEC:-10}"

NET_TARGETS="${NET_TARGETS:-https://www.google.com,https://www.cloudflare.com,https://www.wikipedia.org}"
NET_REQUESTS_PER_ROUND="${NET_REQUESTS_PER_ROUND:-2}"
LOG_FILE="${LOG_FILE:-/var/log/keepalive.log}"

TOTAL_CORES="$(nproc 2>/dev/null || echo 1)"
TOTAL_MEM_MB="$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo 2>/dev/null || echo 1024)"

log() {
    local msg
    msg="$(date '+%Y-%m-%d %H:%M:%S') $*"
    echo "$msg"
    echo "$msg" >> "$LOG_FILE" 2>/dev/null || true
}

rand_between() {
    local min=$1 max=$2
    echo $(( RANDOM % (max - min + 1) + min ))
}

do_cpu_burst() {
    local dur load_percent workers
    dur=$(rand_between "$CPU_MIN_SEC" "$CPU_MAX_SEC")
    load_percent=$(rand_between "$CPU_LOAD_MIN_PERCENT" "$CPU_LOAD_MAX_PERCENT")
    workers=$(( TOTAL_CORES * CPU_CORES_PERCENT / 100 ))
    [[ $workers -lt 1 ]] && workers=1
    log "CPU burst: target ~${load_percent}% load, ${workers}/${TOTAL_CORES} core(s), ${dur}s"

    if command -v stress-ng >/dev/null 2>&1; then
        stress-ng --cpu "$workers" --cpu-load "$load_percent" --timeout "${dur}s" >/dev/null 2>&1
    else
        local pids=()
        for _ in $(seq 1 "$workers"); do
            (
                end=$((SECONDS + dur))
                busy_ms=$(( load_percent ))
                idle_ms=$(( 100 - load_percent ))
                while [[ $SECONDS -lt $end ]]; do
                    local b_end=$(( $(date +%s%3N) + busy_ms ))
                    while [[ $(date +%s%3N) -lt $b_end ]]; do :; done
                    sleep "0.$(printf '%03d' "$idle_ms")" 2>/dev/null || sleep 0
                done
            ) &
            pids+=($!)
        done
        wait "${pids[@]}" 2>/dev/null
    fi
}

do_mem_touch() {
    local percent mb dur
    percent=$(rand_between "$MEM_LOAD_MIN_PERCENT" "$MEM_LOAD_MAX_PERCENT")
    mb=$(( TOTAL_MEM_MB * percent / 100 ))
    [[ $mb -lt 8 ]] && mb=8
    dur=$MEM_HOLD_SEC
    log "Memory touch: target ~${percent}% of ${TOTAL_MEM_MB}MB = ${mb}MB for ${dur}s"

    if command -v stress-ng >/dev/null 2>&1; then
        stress-ng --vm 1 --vm-bytes "${mb}M" --timeout "${dur}s" >/dev/null 2>&1
    else
        python3 - "$mb" "$dur" <<'PYEOF' 2>/dev/null || true
import sys, time
mb = int(sys.argv[1]); dur = int(sys.argv[2])
block = bytearray(mb * 1024 * 1024)
for i in range(0, len(block), 4096):
    block[i] = 1
time.sleep(dur)
PYEOF
    fi
}

do_network_activity() {
    IFS=',' read -ra targets <<< "$NET_TARGETS"
    local n=${#targets[@]}
    for _ in $(seq 1 "$NET_REQUESTS_PER_ROUND"); do
        local url="${targets[$(( RANDOM % n ))]}"
        log "Network request: $url"
        curl -s -o /dev/null -m 10 "$url" || wget -q -O /dev/null -T 10 "$url" || true
    done
}

log "keepalive started (pid $$)"
while true; do
    do_cpu_burst
    do_mem_touch
    do_network_activity
    interval=$(rand_between "$MIN_INTERVAL" "$MAX_INTERVAL")
    log "Sleeping ${interval}s until next round"
    sleep "$interval"
done
