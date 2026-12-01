#!/usr/bin/env bash
# keepalive 服务安装 / 卸载 / 查看状态脚本（交互式）
# 来源：129.203.165.87 的 /opt/keepalive/keepalive.sh 与 /etc/systemd/system/keepalive.service（2026-11-30 原样）
# 用法：sudo bash install-keepalive.sh，然后按菜单选择
# 卸载会停止服务、删除服务文件、脚本 keepalive.sh 与 /opt/keepalive 目录，并询问是否删除日志
set -euo pipefail

SERVICE_FILE=/etc/systemd/system/keepalive.service
SCRIPT_FILE=/opt/keepalive/keepalive.sh
LOG_FILE=/var/log/keepalive.log

if [ "$(id -u)" -ne 0 ]; then
    echo "请用 root 运行：sudo bash $0" >&2
    exit 1
fi

show_status() {
    if systemctl is-active --quiet keepalive.service 2>/dev/null; then
        echo "当前状态：服务正在运行"
    elif [ -f "$SERVICE_FILE" ]; then
        echo "当前状态：服务已安装但未运行"
    else
        echo "当前状态：服务未安装"
    fi
}

do_install() {
    echo "==> 写 /opt/keepalive/keepalive.sh"
    mkdir -p /opt/keepalive
    cat > /opt/keepalive/keepalive.sh <<'KEEPALIVE_SH_EOF'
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
KEEPALIVE_SH_EOF
    chmod +x /opt/keepalive/keepalive.sh

    echo "==> 写 /etc/systemd/system/keepalive.service"
    cat > /etc/systemd/system/keepalive.service <<'KEEPALIVE_SVC_EOF'
[Unit]
Description=Keepalive resource activity service
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/opt/keepalive/keepalive.sh
Restart=always
RestartSec=30
Environment=MIN_INTERVAL=300
Environment=MAX_INTERVAL=1200
Environment=CPU_LOAD_MIN_PERCENT=10
Environment=CPU_LOAD_MAX_PERCENT=40
Environment=CPU_MIN_SEC=5
Environment=CPU_MAX_SEC=30
Environment=CPU_CORES_PERCENT=100
Environment=MEM_LOAD_MIN_PERCENT=5
Environment=MEM_LOAD_MAX_PERCENT=20
Environment=MEM_HOLD_SEC=10
Environment=NET_TARGETS=https://www.google.com,https://www.cloudflare.com,https://www.wikipedia.org
Environment=NET_REQUESTS_PER_ROUND=2

[Install]
WantedBy=multi-user.target
KEEPALIVE_SVC_EOF

    echo "==> 生效并启动服务"
    systemctl daemon-reload
    systemctl enable --now keepalive.service

    sleep 2
    if systemctl is-active --quiet keepalive.service; then
        echo "安装完成，keepalive.service 正在运行"
    else
        echo "服务未启动，请看 systemctl status keepalive.service" >&2
        exit 1
    fi
}

do_uninstall() {
    if [ ! -f "$SERVICE_FILE" ] && [ ! -f "$SCRIPT_FILE" ]; then
        echo "服务未安装，无需卸载"
        return 0
    fi
    echo "==> 停止并禁用服务"
    systemctl stop keepalive.service 2>/dev/null || true
    systemctl disable keepalive.service 2>/dev/null || true
    echo "==> 删除服务文件、脚本 keepalive.sh 与 /opt/keepalive 目录"
    rm -f "$SERVICE_FILE"
    rm -f "$SCRIPT_FILE"
    rm -rf /opt/keepalive
    systemctl daemon-reload
    read -rp "是否删除日志文件 $LOG_FILE？[y/N] " ans
    case "$ans" in
        y|Y|yes|YES)
            rm -f "$LOG_FILE"
            echo "日志已删除"
            ;;
        *)
            echo "日志已保留"
            ;;
    esac
    echo "卸载完成"
}

do_view_status() {
    if [ ! -f "$SERVICE_FILE" ]; then
        echo "服务未安装（$SERVICE_FILE 不存在）"
        if [ -f "$SCRIPT_FILE" ]; then
            echo "脚本文件仍存在：$SCRIPT_FILE"
        fi
        return 0
    fi
    echo "服务文件：$SERVICE_FILE"
    echo "脚本文件：$SCRIPT_FILE"
    echo
    systemctl status keepalive.service --no-pager || true
}

# ---- 主菜单 ----
show_status
echo
echo "请选择操作："
echo "  1) 安装服务"
echo "  2) 卸载服务"
echo "  3) 查看服务状态"
echo "  0) 退出"
read -rp "输入数字 [0-3]: " choice
case "$choice" in
    1) do_install ;;
    2) do_uninstall ;;
    3) do_view_status ;;
    0) echo "已退出" ;;
    *) echo "无效选择，退出" >&2; exit 1 ;;
esac
