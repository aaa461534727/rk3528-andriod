#!/bin/bash
# 干什么: 常驻守护板子的 adb over TCP 连接 —— 板子是 DHCP, 重启后 IP 会变, ws-scrcpy 就"没设备"了。
#         每 20 s: ① 上次的 IP 还 device? ② 不在就直接 connect ③ 连不上就重扫网段 (find_board_adb.sh)
# 怎么用: 由用户级 systemd 单元 board-adb-watch.service 拉起 (见 scripts/board-adb-watch.service)
#         手工: bash scripts/board_adb_watch.sh
# 依赖:   adb + bash (/dev/tcp), 无需 root
# 在哪跑: 跑 ws-scrcpy 的那台机器 (本项目实测 = 家里 VM)
# 产出:   维护 `adb devices` 里始终有一条在线记录; 最近一次可用 IP 存 /tmp/board_adb_last
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LAST=/tmp/board_adb_last
PORT=5555
INTERVAL=${INTERVAL:-20}

log() { echo "[$(date +%H:%M:%S)] $*"; }

online() {  # $1 = ip
    adb devices | awk -v t="$1:$PORT" '$1==t && $2=="device"{f=1} END{exit !f}'
}

while true; do
    ip=""
    [ -f "$LAST" ] && ip=$(cat "$LAST" 2>/dev/null)

    if [ -n "$ip" ] && online "$ip"; then
        sleep "$INTERVAL"; continue
    fi

    if [ -n "$ip" ]; then
        adb connect "$ip:$PORT" >/dev/null 2>&1
        sleep 2
        online "$ip" && { log "重连 OK $ip"; sleep "$INTERVAL"; continue; }
    fi

    # 清掉 offline 的旧条目, 免得 ws-scrcpy 里出现点不开的幽灵设备
    adb devices | awk '$2=="offline"{print $1}' | while read -r t; do adb disconnect "$t" >/dev/null 2>&1; done

    addr=$("$HERE/find_board_adb.sh" 2>/dev/null) || addr=""
    if [ -n "$addr" ]; then
        ip=${addr%%:*}
        echo "$ip" > "$LAST"
        adb connect "$ip:$PORT" >/dev/null 2>&1
        sleep 2
        online "$ip" && log "发现并连上板子 $ip"
    else
        log "没扫到板子 (可能正在重启/断电)"
    fi
    sleep "$INTERVAL"
done
