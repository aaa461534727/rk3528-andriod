#!/bin/bash
# rk3528_android — 无屏看 Android 界面: 宿主机跑 ws-scrcpy, 浏览器访问
#
# 干什么: 让一台和板子同网段(或能路由到板子)的 Linux 机器跑 ws-scrcpy,
#         用浏览器打开 http://<这台机器IP>:8000 就能看 M28K 的 Android 桌面并点击/滑屏。
# 为什么:  板子没有屏幕; scrcpy 走 adbd 抓 H.264 + 注入 input 事件, 不需要 HDMI、不需要鼠标。
#          先例 = rk3576_android14 (同一套 ws-scrcpy 方案)。
# 怎么用:  bash scripts/run_ws_scrcpy.sh [板子IP] [端口]
#          默认 板子IP=192.168.31.15 (板子 DHCP 地址, 用 `adb shell ip -4 a s eth0` 查) / 端口=8000
# 依赖:    adb (连板子), node/npm (>=18), 一次联网装 ~/ws-scrcpy
# 在哪跑:  和板子同网段的 Linux 机器; 跨城就先解决"谁来看"——ws-scrcpy 的 H.264 流很吃带宽,
#          不要跨 tailscale 中继看 (实测只有 ~17 KB/s, 会卡成幻灯片)。
# 产出:    进程 node ~/ws-scrcpy/dist/index.js (端口 8000); 日志 /tmp/ws-scrcpy.log
set -u

BOARD_IP="${1:-192.168.31.15}"
PORT="${2:-8000}"
WSDIR="$HOME/ws-scrcpy"

echo "== 1) adb 连板子 ${BOARD_IP}:5555 =="
if ! adb connect "${BOARD_IP}:5555" 2>/dev/null | grep -qE 'connected|already'; then
    echo "  ✗ adb connect 失败: 检查板子是否在线 + 已开 adb over TCP"
    echo "    板子侧(串口/本地): setprop persist.adb.tcp.port 5555; stop adbd; start adbd"
    exit 1
fi
adb devices -l | tail -3

echo "== 2) ws-scrcpy 是否已装 =="
if [ ! -f "$WSDIR/dist/index.js" ]; then
    echo "  未装, 开始装 (git clone + npm install + npm run dist)…"
    # 注意: 某些机器 ~/.gitconfig 里有 github -> ssh.github.com 的 insteadOf 改写,
    # 会把 https clone 变成 ssh 从而失败, 这里强制用干净的 git 配置。
    GIT_CONFIG_GLOBAL=/dev/null git clone --depth 1 https://github.com/NetrisTV/ws-scrcpy.git "$WSDIR" || exit 1
    ( cd "$WSDIR" && npm install --no-audit --no-fund && npm run dist ) || exit 1
fi

echo "== 3) 启动 =="
if ss -lnt 2>/dev/null | grep -q ":${PORT} "; then
    echo "  端口 ${PORT} 已在监听, 不重复启动"
else
    ( cd "$WSDIR/dist" && nohup setsid node ./index.js > /tmp/ws-scrcpy.log 2>&1 < /dev/null & )
    sleep 8
fi
ss -lntp 2>/dev/null | grep ":${PORT} " || { echo "  启动失败, 看 /tmp/ws-scrcpy.log"; tail -5 /tmp/ws-scrcpy.log; exit 1; }

echo
echo "== 好了 =="
echo "浏览器打开 (同一台机器/同网段的电脑):"
hostname -I | tr ' ' '\n' | grep -v '^$' | sed "s|^|  http://|;s|$|:${PORT}/|"
echo "页面里点设备 → 点 WebCodecs (或 Broadway.js) 出画面; 右侧栏可返回/主页/多任务/旋转/键盘"
