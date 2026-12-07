#!/bin/bash
# 干什么: 在局域网里扫出板子现在的 adb 地址 (板子 DHCP, IP 会变; 2026-11-20 实测从 .15 漂到 .132)
# 怎么用: bash scripts/find_board_adb.sh [网段前缀]      # 默认 192.168.31
#         成功时 stdout 只打印一行 "IP:5555", 失败返回 1 (便于脚本里 $(...))
# 依赖:   bash (/dev/tcp) — 不需要 nmap/nc
# 在哪跑: 和板子同网段的机器 (本项目 = 家里 VM / 家里物理机)
# 产出:   只读; 不做连接, 只探 5555 端口是否开
set -u
NET="${1:-192.168.31}"
found=""

probe() {
    local ip="$1"
    timeout 1 bash -c "echo >/dev/tcp/$ip/5555" 2>/dev/null && echo "$ip"
}

# 先试历史地址 (快路径)
for ip in 192.168.31.15 192.168.31.132; do
    r=$(probe "$ip") && { echo "$r:5555"; exit 0; }
done

echo "扫 $NET.2-254:5555 ..." >&2
tmp=$(mktemp)
for i in $(seq 2 254); do
    ( r=$(probe "$NET.$i"); [ -n "$r" ] && echo "$r" >> "$tmp" ) &
done
wait
if [ -s "$tmp" ]; then
    head -1 "$tmp" | sed 's/$/:5555/'
    rm -f "$tmp"
    exit 0
fi
rm -f "$tmp"
echo "没扫到: 板子没起 / 不在 $NET 网段 / adbd 没开 5555" >&2
exit 1
