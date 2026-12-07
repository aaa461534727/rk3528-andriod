#!/usr/bin/env bash
# =============================================================================
# zram_swap.sh — 给这台 12 G 内存的编译机加一块"压缩内存盘"当 swap (幂等)
#
# 干什么:
#   soong 分析 Android 13 全树需要 ~14 G 常驻内存, 本机只有 11 G 可用 ⇒ 必然要换页。
#   换到虚拟磁盘 swap 上是"每次缺页等毫秒级 I/O"(实测卡到医院), 换到 zram 是
#   "压缩存 RAM + 解压, 微秒级" —— 同样的缺页次数, 墙钟时间差 10 倍以上。
#
# 怎么用:
#   sudo bash scripts/zram_swap.sh          # 建 zram swap (12 G, zstd 压缩, 优先级 1000)
#   sudo bash scripts/zram_swap.sh 8G       # 自定义大小
#   sudo bash scripts/zram_swap.sh --off    # 关掉 zram swap 并清理
#
# 依赖: 内核 zram 模块 (Linux 自带; Ubuntu 22.04 有), zstd (可选, 没有则用 lz4)
# 在哪台机器跑: 本机 (编译机), 需要 root
# 产出: /dev/zram0 作为 swap (pri=1000), 不写任何文件
# 危险: 只动 swap, 不碰数据; 幂等, 重复跑会先关再建
# =============================================================================
set -uo pipefail
SIZE="${1:-12G}"
DEV=/dev/zram0

if [ "${1:-}" = "--off" ]; then
    swapoff "$DEV" 2>/dev/null
    echo 1 | sudo tee /sys/block/zram0/reset >/dev/null 2>&1
    echo "OK zram swap 已关闭"
    exit 0
fi

[ "$(id -u)" = 0 ] || { echo "ERR 需要 root: sudo bash $0 $SIZE"; exit 2; }

modprobe zram num_devices=1 || { echo "ERR modprobe zram 失败"; exit 3; }
[ -b "$DEV" ] || { echo "ERR 没有 $DEV"; exit 3; }

# 已在用则先关掉, 保证幂等
if grep -q "$DEV" /proc/swaps; then
    echo "-- $DEV 已在用, 先关掉重建"
    swapoff "$DEV" || { echo "ERR swapoff $DEV 失败"; exit 4; }
fi
[ -f /sys/block/zram0/reset ] && { echo 1 > /sys/block/zram0/reset 2>/dev/null || true; }

# 压缩算法: zstd 压缩比好, lz4 更快; 优先 zstd
if grep -q zstd /sys/block/zram0/comp_algorithm 2>/dev/null; then
    echo zstd > /sys/block/zram0/comp_algorithm
    ALG=zstd
else
    ALG=$(cat /sys/block/zram0/comp_algorithm 2>/dev/null | tr -d '[] ')
fi

echo "$SIZE" > /sys/block/zram0/disksize || { echo "ERR 设置 disksize 失败"; exit 5; }
mkswap "$DEV" >/dev/null || { echo "ERR mkswap 失败"; exit 6; }
swapon -p 1000 "$DEV" || { echo "ERR swapon 失败"; exit 7; }

echo "OK zram swap 就绪: $(grep "$DEV" /proc/swaps | awk '{print $3/1024/1024" GiB"}')  压缩算法=$ALG  优先级=1000"
swapon --show
