#!/usr/bin/env bash
# =============================================================================
# verify_image.sh — 出的固件到底是不是"我们这块板"的: 逐项拿证据
#
# 干什么:
#   编译成功不等于板级适配成功. 本脚本对产物做静态体检 (不需要板子):
#     ① update.img / boot.img / resource.img / 各分区镜像是否齐, 大小 + md5
#     ② resource.img 里是否真打了我们的 DTB (model/compatible 字符串)
#     ③ 内核 .config 关键项 (稳压器 PWM / R8169 / CFG80211 / LED ...)
#     ④ WiFi ko 是否真的进了 out/target/product/<board>/
#     ⑤ 板级变量 (PRODUCT_KERNEL_DTS / UBUNTU? / super 大小) 是否是我们写的
#
# 怎么用:
#   SDK=~/rk3528_android13_ws bash scripts/verify_image.sh
#   只查某一项: ... bash scripts/verify_image.sh --only kernel
#
# 依赖: bash / md5sum / grep (可选 dtc: 用来解 resource.img 里的 dtb)
# 在哪台机器跑: 出固件的那台编译机
# 产出: stdout 报告 (✅/⚠️/❌); 不改任何文件
# =============================================================================
set -uo pipefail
BOARD="$(cd "$(dirname "$0")/.." && pwd)"
SDK="${SDK:-$HOME/rk3528_android13_ws}"
BOARD_NAME="${BOARD_NAME:-rk3528_m28k}"
ONLY=""
[ "${1:-}" = "--only" ] && ONLY="${2:-}"

IMG_DIR="$SDK/rockdev/Image-$BOARD_NAME"
OUT_PRODUCT="$SDK/out/target/product/$BOARD_NAME"
KCFG="$SDK/kernel-5.10/.config"
fail=0; warn=0
ok()   { echo "  ✅ $*"; }
bad()  { echo "  ❌ $*"; fail=$((fail+1)); }
note() { echo "  ⚠️  $*"; warn=$((warn+1)); }
want() { [ -z "$ONLY" ] || [ "$ONLY" = "$1" ]; }

echo "== verify_image  SDK=$SDK  board=$BOARD_NAME"

# ---- ① 产物 + md5 ----------------------------------------------------------
if want images; then
    echo "-- ① 产物"
    [ -d "$IMG_DIR" ] || bad "镜像目录不存在: $IMG_DIR (还没跑打包?)"
    if [ -d "$IMG_DIR" ]; then
        ls -l "$IMG_DIR" | awk 'NR>1 && $5>0 {printf "     %-34s %12d\n", $9, $5}'
        for f in update.img boot.img resource.img; do
            [ -s "$IMG_DIR/$f" ] && ok "$f 存在 ($(stat -c%s "$IMG_DIR/$f") B)" || bad "$f 缺失/为空"
        done
        [ -s "$IMG_DIR/update.img" ] && echo "     md5(update.img) = $(md5sum "$IMG_DIR/update.img" | cut -d' ' -f1)"
    fi
fi

# ---- ② resource.img 里的 DTB ----------------------------------------------
if want dtb; then
    echo "-- ② resource.img 内的板级 DTB"
    R="$SDK/kernel-5.10/resource.img"
    if [ -s "$R" ]; then
        if grep -aq "MangoPi M28K" "$R"; then ok "resource.img 内含 model=\"MangoPi M28K\""; else bad "resource.img 里没有 MangoPi M28K (DTB 没打进去?)"; fi
        grep -aq "widora,mangopi-m28k" "$R" && ok "compatible=\"widora,mangopi-m28k\"" || note "compatible 字符串没找到"
        DTB="$SDK/kernel-5.10/arch/arm64/boot/dts/rockchip/rk3528-mangopi-m28k-android.dtb"
        [ -s "$DTB" ] && ok "编译出的 dtb: $(stat -c%s "$DTB") B" || bad "dtb 未产出"
    else
        bad "找不到 $R"
    fi
fi

# ---- ③ 内核配置 ------------------------------------------------------------
if want kernel; then
    echo "-- ③ 内核关键配置"
    if [ -s "$KCFG" ]; then
        for o in CONFIG_REGULATOR_PWM CONFIG_R8169 CONFIG_LEDS_GPIO CONFIG_WL_ROCKCHIP CONFIG_CFG80211 CONFIG_MAC80211 CONFIG_ARCH_ROCKCHIP; do
            if grep -qE "^$o=y" "$KCFG"; then ok "$o=y"; else bad "$o 不是 y"; fi
        done
        # 这些不是必须: 只是提示
        grep -qE "^CONFIG_IR_GPIO_CIR=y" "$KCFG" && ok "CONFIG_IR_GPIO_CIR=y" || note "CONFIG_IR_GPIO_CIR 没启用 (红外遥控用不了, 不影响启动)"
    else
        bad "内核 .config 不存在: $KCFG"
    fi
fi

# ---- ④ WiFi ko -------------------------------------------------------------
if want wifi; then
    echo "-- ④ WiFi 模块 (aic8800)"
    hits=$(find "$OUT_PRODUCT" "$SDK/external/wifi_driver" -name "aic8800*.ko" -o -name "aic8800_fdrv.ko" 2>/dev/null | head -5)
    if [ -n "$hits" ]; then echo "$hits" | sed 's/^/     /'; ok "找到 aic8800 ko"; else bad "没找到 aic8800*.ko (wifi_driver/Makefile 的 aic8800 那行没打开?)"; fi
    fw=$(find "$OUT_PRODUCT" -iname "*8800d80*" 2>/dev/null | head -3)
    [ -n "$fw" ] && { echo "$fw" | sed 's/^/     /'; ok "固件已随包"; } || note "没在 out 里找到 *8800d80* 固件"
fi

# ---- ⑤ 板级变量 ------------------------------------------------------------
if want board; then
    echo "-- ⑤ 板级变量 (源码树里的实际生效值)"
    BC="$SDK/device/rockchip/rk3528/$BOARD_NAME/BoardConfig.mk"
    if [ -s "$BC" ]; then
        grep -E "PRODUCT_KERNEL_DTS|PRODUCT_KERNEL_CONFIG|PRODUCT_UBOOT_CONFIG|BOARD_SUPER_PARTITION_SIZE" "$BC" | sed 's/^/     /'
        ok "BoardConfig.mk 在位"
    else
        bad "板级 BoardConfig.mk 缺失 (跑 scripts/install_board.sh --push)"
    fi
    grep -q "mangopi-m28k_defconfig" <(ls "$SDK/u-boot/configs") 2>/dev/null && ok "u-boot 板级 defconfig 在位" || bad "u-boot/configs/mangopi-m28k_defconfig 缺失"
    grep -qE "^CONFIG_RADXA=y" "$SDK/u-boot/.config" 2>/dev/null && ok "u-boot .config 有 CONFIG_RADXA=y" || note "u-boot .config 里没有 CONFIG_RADXA=y (会编译失败, 见 SYNC_AND_BUILD 坑 #11)"
fi

echo "== 结果: ❌ $fail  ⚠️ $warn"
[ "$fail" = 0 ] && { echo "OK 静态体检通过 (上板冒烟见 docs/SYNC_AND_BUILD.md §7)"; exit 0; }
echo "FAIL 有 $fail 项不合格, 见上"; exit 1
