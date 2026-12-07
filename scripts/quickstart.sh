#!/usr/bin/env bash
# =============================================================================
# quickstart.sh — 换机器从零复现 M28K Android 13 固件（唯一入口）
#
# 一条命令串起: 环境预检 → repo sync (~110G) → 补 Git LFS → 铺板级 src/
#               → lunch + build.sh -U -K -A -u → 登记 update.img md5
#
# 用法:
#   bash scripts/quickstart.sh                  # 同步 + 编译（首次，数小时）
#   WS=/data/rk3528 JOBS=6 bash scripts/quickstart.sh   # 指定源码树位置 / 并行度
#   bash scripts/quickstart.sh --sync-only      # 只同步 + 铺板级，不编译
#   bash scripts/quickstart.sh --build-only     # 源码树已就绪，只编译
#   bash scripts/quickstart.sh --help
#
# 依赖: git / repo / git-lfs / rsync / python3 / md5sum / openjdk-11 / aarch64 交叉 gcc
#       磁盘 ≥ 250G 可用；内存建议 ≥ 12G（不足时先跑 sudo bash scripts/zram_swap.sh 12G）
# 危险: 会往源码树写板级文件与 out/、rockdev/；不碰 .repo，不改本仓 src/
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
PROJ="$(pwd)"
WS="${WS:-$HOME/rk3528_android13_ws}"
JOBS="${JOBS:-6}"

DO_SYNC=1
DO_BUILD=1
for a in "$@"; do
    case "$a" in
        --sync-only)  DO_BUILD=0 ;;
        --build-only) DO_SYNC=0 ;;
        -h|--help)    sed -n '2,17p' "$0"; exit 0 ;;
        *) echo "未知参数: $a (见 --help)"; exit 2 ;;
    esac
done

echo "== rk3528 quickstart  PROJ=$PROJ"
echo "   WS=$WS  JOBS=$JOBS  同步=$DO_SYNC  编译=$DO_BUILD"

# ---- 0) 预检 ---------------------------------------------------------------
missing=0
for c in git repo git-lfs rsync python3 md5sum bc zip unzip; do
    command -v "$c" >/dev/null || { echo "  MISS 命令: $c"; missing=1; }
done
[ "$missing" = 0 ] || {
    echo "ERR 缺依赖。Ubuntu 22.04 一次装齐:"
    echo "  sudo apt-get update && sudo apt-get install -y git curl rsync python3 bc build-essential zip unzip \\"
    echo "    libssl-dev libncurses5-dev libxml2-utils lz4 zlib1g-dev gcc-multilib g++-multilib \\"
    echo "    device-tree-compiler gcc-aarch64-linux-gnu g++-aarch64-linux-gnu openjdk-11-jdk git-lfs"
    echo "  mkdir -p ~/bin && curl -s https://storage.googleapis.com/git-repo-downloads/repo > ~/bin/repo && chmod +x ~/bin/repo"
    echo "  export PATH=~/bin:\$PATH"
    exit 2
}
free_g=$(df -BG "$HOME" | awk 'NR==2{gsub(/G/,"",$4);print $4}')
if [ "${free_g:-0}" -lt 250 ]; then
    echo "ERR 可用磁盘 ${free_g}G < 250G（源码 ~110G + out/ ~100G），先腾盘"
    exit 2
fi
mem_g=$(free -g | awk '/^Mem:/{print $2}')
[ "${mem_g:-0}" -ge 12 ] || echo "WARN 物理内存 ${mem_g}G < 12G，soong 可能换页卡死；建议 sudo bash scripts/zram_swap.sh 12G"

# ---- 1) 同步源码 + 铺板级 --------------------------------------------------
if [ "$DO_SYNC" = 1 ]; then
    echo "== 1/2 同步源码 -> $WS"
    WS="$WS" JOBS="$JOBS" bash "$PROJ/scripts/sync.sh" || { echo "ERR sync.sh 失败（重跑本命令续传，别删 .repo）"; exit 3; }
else
    echo "== 1/2 跳过同步（--build-only）"
    [ -f "$WS/build/envsetup.sh" ] || { echo "ERR 源码树不就绪: $WS"; exit 2; }
fi

# ---- 2) 编译 ---------------------------------------------------------------
if [ "$DO_BUILD" = 1 ]; then
    echo "== 2/2 编译 update.img"
    SDK="$WS" JOBS="$JOBS" bash "$PROJ/scripts/build.sh" || { echo "ERR build.sh 失败，看 build/logs/ 最新日志"; exit 4; }
else
    echo "== 2/2 跳过编译（--sync-only）"
fi

echo "OK 完成。产物: $WS/rockdev/Image-rk3528_m28k/update.img"
echo "   烧录/冒烟: docs/FLASH.md · docs/SYNC_AND_BUILD.md §6~§7"
