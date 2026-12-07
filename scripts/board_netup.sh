#!/bin/bash
# rk3528_android — 板子网络一键起来 (本文档要求的 LAN + adb over TCP)
#
# 干什么: 给 eth0 配静态 IP + 加路由表规则 + 起 adbd 的 TCP 5555
# 为什么:  本 BSP 的 frameworks/opt/net/ethernet 是空的 ⇒ Android 里没有 EthernetService,
#          网口没人管: 没 DHCP、没 IP、没路由 (见 docs/SYNC_AND_BUILD.md §8 坑表)
# 怎么用:  在**能 adb 连到板子**的机器上跑:
#            adb -s 127.0.0.1:15555 shell su 0 sh /data/local/tmp/board_netup.sh
#          或直接: bash board_netup.sh   (脚本内部调用 adb, 需先 adb connect)
# 依赖:    adb (板子已 adb root 或可 su 0)
# 在哪跑:  任意装有 adb 的机器 (办公室机连板子走 tailscale 隧道, 见 SYNC_AND_BUILD §7)
# 产出:    echo 结果到 stdout; 板子侧 IP=IP_ADDR, adb 端口 5555
set -u

ADB=${ADB:-"adb -s 127.0.0.1:15555"}
IP_ADDR=${IP_ADDR:-192.168.31.250}
PREFIX=${PREFIX:-24}
GW=${GW:-192.168.31.1}
IFACE=${IFACE:-eth0}

echo "=== 1) 配静态 IP + 路由 (Android 的 ip rule 不查 main 表, 必须两处都加) ==="
$ADB shell su 0 sh -c "
  ip link set $IFACE up
  ip addr add $IP_ADDR/$PREFIX dev $IFACE 2>/dev/null
  ip rule add pref 15000 from all lookup main 2>/dev/null
  ip route add ${IP_ADDR%.*}.0/$PREFIX dev $IFACE src $IP_ADDR table local_network 2>/dev/null
  echo -n 'ip: '; ip -4 a s $IFACE | grep inet | tr -s ' '
  echo -n 'ping gw: '; ping -c1 -W1 $GW | grep -E 'bytes from|loss'
"

echo "=== 2) 起 adb over TCP 5555 ==="
$ADB shell su 0 sh -c 'setprop service.adb.tcp.port 5555; stop adbd; start adbd'
sleep 3
$ADB shell su 0 sh -c "netstat -ltn | grep 5555" || echo "!! 5555 没起来"

echo "=== 3) 自检 ==="
echo "adb 设备: $($ADB devices | tail -2 | head -1)"
echo "现在可以从别的机器: adb connect $IP_ADDR:5555"
