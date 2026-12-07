#!/usr/bin/env bash
# =============================================================================
# auto_build.sh — 等 repo sync 结束 → 铺板级叠加层 → 全量编译, 全程落日志
#
# 为什么存在: repo sync 要几小时, 编译要 3~5 小时, 人不可能一直盯着终端;
#             用 systemd --user 单元 rk3528-build 托管, 断了也能看日志续跑。
#
# 机器: 本机 dengbaowen-ubuntu (8 核 / 11 G + 16 G swap)
# 用法: 由 systemd 拉起, 不要手工常驻:
#   systemd-run --user --unit=rk3528-build --collect \
#       --setenv=SDK=$SDK bash scripts/auto_build.sh
# 依赖: scripts/sync.sh 已启动的 rk3528-sync 单元 (或同步已完成)
# 产出: logs/auto-build-<时间>.log + build/logs/<时间>-android13-build.log
#       + build/MD5SUMS.txt (update.img 的 md5)
# 危险: 会写源码树 (out/ rockdev/) 与仓内 build/ logs/; 不动 src/
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
PROJ="$(pwd)"
SDK="${SDK:-$HOME/rk3528_android13_ws}"
SYNC_UNIT="${SYNC_UNIT:-rk3528-sync}"
MAX_WAIT_H="${MAX_WAIT_H:-12}"
STAMP="$(date -u +%Y%m%d-%H%M)"
LOG="$PROJ/logs/auto-build-$STAMP.log"
mkdir -p "$PROJ/logs"
exec > >(tee -a "$LOG") 2>&1

echo "== auto_build  $(date -u +%FT%TZ)"
echo "   PROJ=$PROJ  SDK=$SDK  日志=$LOG"

# ---- 1) 等 repo sync 结束 ---------------------------------------------------
deadline=$(( $(date +%s) + MAX_WAIT_H*3600 ))
while systemctl --user is-active --quiet "$SYNC_UNIT"; do
    if [ "$(date +%s)" -gt "$deadline" ]; then
        echo "ERR 等 $SYNC_UNIT 超过 ${MAX_WAIT_H}h, 放弃"; exit 2
    fi
    echo "[$(date -u +%H:%M:%SZ)] 等 $SYNC_UNIT 结束... .repo=$(du -sh "$SDK/.repo" 2>/dev/null | cut -f1) 盘=$(df -h "$SDK" | tail -1 | awk '{print $3"/"$2}')"
    sleep 120
done
echo "[$(date -u +%H:%M:%SZ)] $SYNC_UNIT 已结束"

# ---- 1.5) 等源码树挂载就绪 (开机自启时 sdb 可能晚于本单元挂上) -------------
for i in $(seq 1 90); do
    [ -f "$SDK/build/envsetup.sh" ] && break
    echo "[$(date -u +%H:%M:%SZ)] 等源码树就绪: $SDK ..."
    sleep 10
done
[ -f "$SDK/build/envsetup.sh" ] || { echo "ERR 源码树一直没就绪: $SDK (sdb 没挂上?)"; exit 2; }

# ---- 2) 核对 sync 结果 ------------------------------------------------------
SYNC_LOG=$(ls -t "$PROJ/logs"/repo-sync-*.log 2>/dev/null | head -1)
if [ -n "${SYNC_LOG:-}" ]; then
    if grep -q "SYNC_EXIT=0" "$SYNC_LOG"; then
        echo "   sync 日志判据: SYNC_EXIT=0 ✅ ($SYNC_LOG)"
    else
        echo "ERR sync 日志里没有 SYNC_EXIT=0, 先看 $SYNC_LOG 尾部:"; tail -20 "$SYNC_LOG"
        exit 3
    fi
fi
for f in build/envsetup.sh build.sh device/rockchip/common/BoardConfig.mk kernel-5.10/Makefile u-boot/make.sh; do
    [ -e "$SDK/$f" ] || { echo "ERR 源码树缺 $f —— sync 不完整"; exit 3; }
done
echo "   源码树关键文件齐全 ✅"

# ---- 3) 铺板级叠加层 --------------------------------------------------------
SDK="$SDK" bash "$PROJ/scripts/install_board.sh" --push || { echo "ERR install_board --push"; exit 4; }
SDK="$SDK" bash "$PROJ/scripts/install_board.sh" --check || { echo "ERR install_board --check 不一致"; exit 4; }

# ---- 4) 编译 ---------------------------------------------------------------
JOBS="${JOBS:-6}"
echo "== 开始编译 -U -K -A -u -J$JOBS  $(date -u +%FT%TZ)"
cd "$SDK"
set +u
source build/envsetup.sh >/dev/null 2>&1
lunch "rk3528_m28k-userdebug" >/dev/null 2>&1
rc_lunch=$?
set -u
if [ "$rc_lunch" != 0 ]; then
    echo "ERR lunch rk3528_m28k-userdebug 失败; 当前可用 lunch 目标:"
    set +u; lunch 2>&1 | tail -30; set -u
    exit 5
fi
BLOG="$PROJ/build/logs/$STAMP-android13-full.log"
mkdir -p "$PROJ/build/logs"
./build.sh -U -K -A -u "-J$JOBS" > "$BLOG" 2>&1
rc=$?
echo "== build.sh 退出码 $rc  $(date -u +%FT%TZ)  日志=$BLOG"
if [ "$rc" != 0 ]; then
    echo "ERR 编译失败, 日志尾部:"; tail -60 "$BLOG"; exit "$rc"
fi

# ---- 5) 产物 + md5 ---------------------------------------------------------
IMG="$SDK/rockdev/Image-rk3528_m28k/update.img"
if [ -f "$IMG" ]; then
    sz=$(du -h "$IMG" | cut -f1); md5=$(md5sum "$IMG" | cut -d' ' -f1)
    echo "✅ 产物 $IMG  ($sz  md5 $md5)"
    { echo "# $(date -u +%FT%TZ)  rk3528_m28k-userdebug  -U -K -A -u"; \
      echo "$md5  rockdev/Image-rk3528_m28k/update.img  ($sz)"; } >> "$PROJ/build/MD5SUMS.txt"
else
    echo "ERR 没找到 $IMG"; ls -l "$SDK/rockdev/" 2>/dev/null | head; exit 6
fi
echo "== auto_build 完成 $(date -u +%FT%TZ)"
