#!/bin/bash
# 用途: 每 3 分钟给编译现场拍一张快照, 写进 logs/build-heartbeat.log
#       目的 = 汇报链断了/SSH 掉了/AI 走了, 现场仍可追 (AGENTS.md §14/§20)
# 跑哪台: 本机 (dengbaowen@本仓机器), 由 systemd 用户定时器 build-heartbeat.timer 调
# 依赖: 无 (只读 /proc, pgrep, du, df, nproc)
# 产出: logs/build-heartbeat.log (一行 JSON, 便于 grep/awk)
#
# 手工用法:
#   bash scripts/build_heartbeat.sh            # 只追加一行快照
#   tail -f logs/build-heartbeat.log           # 看历史曲线
#   bash scripts/build_heartbeat.sh --install   # 装/重装 systemd 用户定时器 (每 3 分钟)
#   bash scripts/build_heartbeat.sh --uninstall # 卸掉定时器
set -u

PROJ=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
SDK="${RK_SDK:-${SDK:-$HOME/rk3528_android13_ws}}"
LOG="$PROJ/logs/build-heartbeat.log"
UNIT_DIR="$HOME/.config/systemd/user"

install_timer() {
    mkdir -p "$UNIT_DIR"
    cat > "$UNIT_DIR/build-heartbeat.service" <<EOF
[Unit]
Description=rk3528 build heartbeat (snapshot to logs/build-heartbeat.log)

[Service]
Type=oneshot
WorkingDirectory=$PROJ
ExecStart=/usr/bin/env bash $PROJ/scripts/build_heartbeat.sh
EOF
    cat > "$UNIT_DIR/build-heartbeat.timer" <<EOF
[Unit]
Description=rk3528 build heartbeat every 3 min

[Timer]
OnBootSec=1min
OnUnitActiveSec=3min
AccuracySec=10s
Unit=build-heartbeat.service

[Install]
WantedBy=timers.target
EOF
    systemctl --user daemon-reload
    systemctl --user enable --now build-heartbeat.timer
    systemctl --user list-timers build-heartbeat.timer --no-pager
    exit 0
}

uninstall_timer() {
    systemctl --user disable --now build-heartbeat.timer 2>/dev/null
    rm -f "$UNIT_DIR/build-heartbeat.timer" "$UNIT_DIR/build-heartbeat.service"
    systemctl --user daemon-reload
    exit 0
}

case "${1:-}" in
    --install)   install_timer ;;
    --uninstall) uninstall_timer ;;
esac

mkdir -p "$(dirname "$LOG")"
TS=$(date -u '+%Y-%m-%dT%H:%M:%SZ')

unit_state=$(systemctl --user show -p ActiveState --value rk3528-build 2>/dev/null); unit_state=${unit_state:-unknown}
soong=$(ps -o etime=,time=,rss=,pcpu= -C soong_build 2>/dev/null | tail -1 | awk '{print "elapsed="$1" cpu="$2" rss="$3" pcpu="$4}')
[ -z "${soong:-}" ] && soong="none"
clang=$(pgrep -c -f 'prebuilts/clang/host/linux-x86/bin/clang' 2>/dev/null); clang=${clang:-0}
javac=$(pgrep -c -f 'bin/javac' 2>/dev/null); javac=${javac:-0}
ninja=$(pgrep -c -x ninja 2>/dev/null); ninja=${ninja:-0}
# out/ 体积: du 在 70~100 G / 数百万文件上要 60~120 秒, 会把调用者(含 AI 的状态查询)拖到超时,
# 所以缓存 10 分钟复用一次 (2026-11-20 踩过: 一次查询卡 120 秒)
OUTCACHE="$PROJ/logs/.out-size-cache"
outsize=""
if [ -f "$OUTCACHE" ]; then
    cache_ts=$(awk '{print $1}' "$OUTCACHE" 2>/dev/null)
    now_ts=$(date +%s)
    if [ -n "$cache_ts" ] && [ $((now_ts - cache_ts)) -lt 600 ]; then
        outsize=$(awk '{print $2}' "$OUTCACHE" 2>/dev/null)
    fi
fi
if [ -z "${outsize:-}" ]; then
    outsize=$(du -sh "$SDK/out" 2>/dev/null | awk '{print $1}')
    [ -n "${outsize:-}" ] && printf '%s %s\n' "$(date +%s)" "$outsize" > "$OUTCACHE"
fi
[ -z "${outsize:-}" ] && outsize="?"
nlog=$(wc -l < "$SDK/out/.ninja_log" 2>/dev/null || echo 0)
mem=$(free -m | awk 'NR==2{printf "used=%sM avail=%sM", $3, $7}')
swp=$(free -m | awk 'NR==3{printf "used=%sM", $3}')
zram=$(awk '{printf "orig=%.1fG real=%.2fG", $1/1073741824, $3/1073741824}' /sys/block/zram0/mm_stat 2>/dev/null)
[ -z "${zram:-}" ] && zram="none"
newest=$(ls -t "$PROJ"/build/logs/*-android13-full.log 2>/dev/null | head -1)
errs=0
# 只数"真错误": 必须锚在行首/编译器格式, 否则 `thiserror` / `liberror` 这类模块名会误报
# (2026-11-20 踩过: 宽松匹配 'error:' 让 errs=11, 实际 0 条错误)
[ -n "$newest" ] && errs=$(grep -acE '^(FAILED:|error:|ninja: build stopped|make(\[[0-9]+\])?: \*\*\*)|: (fatal )?error: ' "$newest" 2>/dev/null || true)
[ -z "${errs:-}" ] && errs=0

printf '%s unit=%s soong[%s] clang=%s javac=%s ninja=%s out=%s ninja_log=%s mem[%s] swap[%s] zram[%s] errs=%s\n' \
    "$TS" "$unit_state" "$soong" "$clang" "$javac" "$ninja" "$outsize" "$nlog" "$mem" "$swp" "$zram" "$errs" \
    >> "$LOG"
tail -1 "$LOG"
