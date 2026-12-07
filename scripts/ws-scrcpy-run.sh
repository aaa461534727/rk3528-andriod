#!/bin/bash
# rk3528_android — ws-scrcpy 启动包装 (给 systemd 用, 先把板子的 adb 连上再起服务)
#
# 干什么: ① adb connect <板子>:5555 ② exec node ~/ws-scrcpy/dist/index.js
# 为什么: ws-scrcpy 只枚举 `adb devices` 里的设备; adb over TCP 的板子重启后不会自动出现在列表里,
#         必须有人先 connect。放进 systemd 的 ExecStart 就不会出现"页面打开但没设备"。
# 用法:   scripts/ws-scrcpy-run.sh [板子IP|auto]   (systemd 里传 auto, 默认 auto)
# 依赖:   adb / node (nvm 目录见 service 的 Environment=PATH)
# 在哪跑: 装了 ws-scrcpy 的机器 (本项目实测 = 家里 VM)
#
# 2026-11-20 更新: 板子走 DHCP, 重启后 IP 会变 (实测 .15 → .132) => 默认改成 auto,
# 先试历史地址, 再扫全网段 (调 scripts/find_board_adb.sh), 免得"页面打开但没设备"。
set -u

BOARD_ARG="${1:-auto}"
WSDIR="$HOME/ws-scrcpy"
HERE="$(cd "$(dirname "$0")" && pwd)"

resolve_ip() {
    if [ "$BOARD_ARG" != "auto" ]; then echo "$BOARD_ARG"; return 0; fi
    local addr
    if [ -x "$HERE/find_board_adb.sh" ]; then
        addr=$("$HERE/find_board_adb.sh" 2>/dev/null) || true
    elif [ -x /tmp/find_board_adb.sh ]; then
        addr=$("$HERE/../find_board_adb.sh" 2>/dev/null) || true
    fi
    [ -n "${addr:-}" ] && { echo "${addr%%:*}"; return 0; }
    echo "192.168.31.15"
}

BOARD_IP="$(resolve_ip)"
echo "board = ${BOARD_IP}:5555"

for i in 1 2 3 4 5; do
    if adb connect "${BOARD_IP}:5555" 2>/dev/null | grep -qE 'connected|already'; then
        break
    fi
    sleep 3
done
adb devices | grep -q "${BOARD_IP}:5555" || echo "warn: 板子 ${BOARD_IP}:5555 还没连上, ws-scrcpy 起来后页面里可能没有设备" >&2

exec node "$WSDIR/dist/index.js"
