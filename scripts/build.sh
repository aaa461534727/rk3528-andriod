#!/usr/bin/env bash
# =============================================================================
# build.sh — 一条命令编出 RK3528 (MangoPi M28K) Android 13 镜像
#
# 做的事: ① 铺板级叠加层 (src → 源码树) 并复核 ② lunch rk3528_m28k-userdebug
#         ③ ./build.sh -U -K -A -u -J<n> ④ 记录产物 md5 到 build/MD5SUMS.txt
#
# 机器: 本机 (dengbaowen-ubuntu, 8 核 / 11 G + 16 G swap, 默认 -J6)
# 用法:
#   bash scripts/build.sh                 # 全量: u-boot + 内核 + Android + update.img (首次)
#   bash scripts/build.sh -K              # 先清内核再编 (改了 DTS / 驱动后必须)
#   bash scripts/build.sh -U -K -A -u -J4 # 透传参数给源码树的 build.sh
#   bash scripts/build.sh --no-board      # 不铺叠加层 (只编, 危险: 可能编的是旧板级)
# 依赖: 源码树已 repo sync 完 + scripts/sync.sh 跑过至少一次
# 危险: 会写源码树; 不动 src/。产物 (out/ rockdev/) 不进仓 (§12.8)
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
PROJ="$(pwd)"

SDK="${SDK:-$HOME/rk3528_android13_ws}"
JOBS="${JOBS:-6}"
STAMP="$(date -u +%Y%m%d-%H%M)"
LOGDIR="$PROJ/build/logs"
mkdir -p "$LOGDIR"

DO_BOARD=1
BUILD_ARGS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --no-board) DO_BOARD=0 ;;
        -h|--help)  sed -n '2,20p' "$0"; exit 0 ;;
        *)          BUILD_ARGS+=("$1") ;;
    esac
    shift
done
# 首次全量 = u-boot + 内核(含 external wifi ko) + Android + update.img
# 注意 u-boot BSP 的 build.sh 顺序固定是 U → K(内核+wifi ko) → resource.img → A → p → u
[ ${#BUILD_ARGS[@]} -eq 0 ] && BUILD_ARGS=(-U -K -A -u "-J$JOBS")

[ -d "$SDK" ] || { echo "ERR 源码树不存在: $SDK"; echo "    先跑: WS=$SDK bash scripts/sync.sh"; exit 2; }
[ -f "$SDK/build/envsetup.sh" ] || { echo "ERR $SDK 还不是 Android 源码树 (缺 build/envsetup.sh), repo sync 没完?"; exit 2; }

# ---- 1) 铺板级叠加层 + 复核 (缺一步就可能编出没板级改动的固件) --------------
if [ "$DO_BOARD" = 1 ]; then
    echo "== 1/4 铺板级叠加层 src → 源码树"
    SDK="$SDK" bash "$PROJ/scripts/install_board.sh" --push || { echo "ERR install_board --push 失败"; exit 3; }
    SDK="$SDK" bash "$PROJ/scripts/install_board.sh" --check || { echo "ERR install_board --check 不一致, 拒绝编译"; exit 3; }
else
    echo "== 1/4 跳过板级叠加层 (--no-board)"
fi

# ---- 2) 编译 (后台 + 日志, 便于按 §20 定时汇报) -----------------------------
LOG="$LOGDIR/${STAMP}-android13-build.log"
echo "== 2/4 编译: ${BUILD_ARGS[*]}"
echo "   日志: $LOG"

cd "$SDK"
# shellcheck disable=SC1091
set +u
source build/envsetup.sh >/dev/null 2>&1
lunch "rk3528_m28k-userdebug" >/dev/null 2>&1
rc_lunch=$?
set -u
if [ "$rc_lunch" != 0 ]; then
    echo "ERR lunch rk3528_m28k-userdebug 失败 —— 板级叠加层没铺好? 看: source build/envsetup.sh && lunch"
    echo "   可用目标:"; ( set +u; source build/envsetup.sh >/dev/null 2>&1; lunch 2>&1 | tail -20 )
    exit 4
fi

./build.sh "${BUILD_ARGS[@]}" > "$LOG" 2>&1
rc=$?
echo "== 3/4 build.sh 退出码: $rc"
if [ "$rc" != 0 ]; then
    echo "ERR 编译失败, 看日志尾部:"; tail -40 "$LOG"
    echo "   完整日志: $LOG"
    exit "$rc"
fi

# ---- 3) 产物 + md5 ---------------------------------------------------------
IMG="$SDK/rockdev/Image-rk3528_m28k/update.img"
echo "== 4/4 产物"
if [ -f "$IMG" ]; then
    sz=$(du -h "$IMG" | cut -f1)
    md5=$(md5sum "$IMG" | cut -d' ' -f1)
    echo "  $IMG  ($sz  md5 $md5)"
    {
        echo "# $(date -u +%Y-%m-%dT%H:%M:%SZ)  rk3528_m28k-userdebug"
        echo "$md5  rockdev/Image-rk3528_m28k/update.img  ($sz)"
    } >> "$PROJ/build/MD5SUMS.txt"
    echo "  已追加到 build/MD5SUMS.txt (固件本体不进仓)"
else
    echo "  ! 没找到 $IMG —— 编译返回 0 但没打包? 检查 build.sh 的 -u 参数"
    ls -l "$SDK/rockdev/Image-rk3528_m28k/" 2>/dev/null | head -20
    exit 5
fi
echo "OK 编译完成。烧录见 docs/SYNC_AND_BUILD.md §6; 冒烟见 §7"
