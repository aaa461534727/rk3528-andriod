#!/usr/bin/env bash
# =============================================================================
# install_board.sh — 把本项目 src/ 里的板级改动同步进 RK3528 Android 13 源码树
#
# src/ 是"我改过的源码"唯一可信副本 (§23); 源码树在仓外 (几十 GB), 随时可能被
# `repo sync` 覆盖, 所以每次改完 src/ 都要跑一次本脚本推过去; 反过来在源码树里
# 调试改通了, 用 --pull 拉回 src/ 再提交本仓。
#
# 同步 8 类内容:
#   1) 内核板级 DTS      src/kernel-5.10/.../rk3528-mangopi-m28k-android.dts
#   2) 内核配置片段      src/kernel-5.10/arch/arm64/configs/m28k.config
#   3) 板级 product 目录 src/device/rockchip/rk3528/rk3528_m28k/   (整目录镜像)
#      + AndroidProducts.mk (lunch 列表, 整文件覆盖)
#   4) u-boot            src/u-boot/configs/mangopi-m28k_defconfig
#                        src/u-boot/arch/arm/dts/rk3528-mangopi-m28k.dts
#   5) WiFi HAL 芯片 ID 表  src/frameworks/opt/net/wifi/libwifi_hal/rk_wifi_ctrl.cpp
#      (M28K 的 AIC8800D80 SDIO ID = c8a1:0182, 上游表里没有 => HAL 认不出就不 insmod aic8800_fdrv)
#   6) AIC WiFi 固件安装 device/rockchip/common/wifi_bt_common.mk (打开 device-aic.mk)
#   7) WiFi HAL 驱动加载顺序 src/frameworks/opt/net/wifi/libwifi_hal/wifi_hal_common.cpp
#      (AIC 的 "预加载 bsp" 被上游写成了自己 aic8800_fdrv.ko => bsp 永不加载 => fdrv 缺符号)
#   9) WiFi STA 无请求连接  src/packages/modules/Wifi/service/java/com/android/server/wifi/
#                        ClientModeImpl.java / WifiConnectivityManager.java
#                        (裸镜像无 GMS 发 generic WiFi request ⇒ 手动/自动都连不上)
#  10) AIC BT 串口传输层  src/hardware/aic/aicbt/  (H4@1.5M 8N1 无流控 + 无 patch 条目跳过下载)
#   8) 幂等补丁 (脚本内联, 不在 src/):
#      a. kernel Makefile 登记 rk3528-mangopi-m28k-android.dtb
#      b. external/wifi_driver/Makefile 打开 obj-$(CONFIG_AIC8800_WLAN_SUPPORT) += aic8800/
#         (上游默认是注释掉的 ⇒ 不打开就完全不会编出 aic8800 的 ko)
#
# 用法:
#   bash scripts/install_board.sh                # src/ → 源码树 (默认)
#   bash scripts/install_board.sh --check        # 只比对 md5, 不写 (不一致 exit 1)
#   bash scripts/install_board.sh --pull         # 源码树 → src/ (调试改通了回收)
#   SDK=/path/to/tree bash scripts/install_board.sh
# 依赖: bash / rsync / python3 / md5sum    危险: 会覆盖源码树同名文件, 不碰 .repo
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
PROJ="$(pwd)"

SDK="${SDK:-$HOME/rk3528_android13_ws}"
case "${1:-}" in
    ""|--push) MODE="push" ;;
    --check)   MODE="check" ;;
    --pull)    MODE="pull" ;;
    *) echo "用法: $0 [--check|--pull|--push]"; exit 2 ;;
esac

[ -d "$SDK" ] || { echo "ERR 源码树不存在: $SDK"; echo "    先用 scripts/sync.sh 拉源码, 或 SDK=<路径> 指定"; exit 2; }

KREL="kernel-5.10/arch/arm64/boot/dts/rockchip"
CREL="kernel-5.10/arch/arm64/configs"
DREL="device/rockchip/rk3528"

# 单文件 1:1 映射 (相对 SDK 根)
FILE_MAP=(
    "$KREL/rk3528-mangopi-m28k-android.dts"
    "$CREL/m28k.config"
    "$DREL/AndroidProducts.mk"
    "u-boot/configs/mangopi-m28k_defconfig"
    "u-boot/arch/arm/dts/rk3528-mangopi-m28k.dts"
    # 6) WiFi HAL 芯片识别表 (2026-11-20: 补 AIC8800 SDIO 0xc8a1:0x0182)
    "frameworks/opt/net/wifi/libwifi_hal/rk_wifi_ctrl.cpp"
    # 8) WiFi HAL 驱动加载顺序 (2026-11-20: AIC 预加载模块写错成 fdrv 自己, 应为 bsp)
    "frameworks/opt/net/wifi/libwifi_hal/wifi_hal_common.cpp"
    # 7) AIC WiFi 固件拷贝 (2026-11-20: 上游把 include hardware/aic/device-aic.mk 注释掉了)
    "device/rockchip/common/wifi_bt_common.mk"
    # 9) WiFi STA 无请求连接 (2026-11-21: 裸 AOSP 无系统 App 发 generic WiFi request,
    #    原来 CMD_START_CONNECT 直接 bailing + auto-join 被关 ⇒ 永不自动连已保存网络)
    "packages/modules/Wifi/service/java/com/android/server/wifi/ClientModeImpl.java"
    "packages/modules/Wifi/service/java/com/android/server/wifi/WifiConnectivityManager.java"
    # 10) AIC BT 串口传输层 (2026-11-21: 芯片实际是 H4 明文 1.5M 8N1 无流控, 不是 H5@115200;
    #     且 BT patch 已由 SDIO 侧 bsp 打完, UART 侧无匹配 patch 条目时跳过下载直接报成功)
    "hardware/aic/aicbt/code/libbt-vendor/src/bt_vendor_aic.c"
    "hardware/aic/aicbt/code/libbt-vendor/src/hardware_uart.c"
    "hardware/aic/aicbt/vendor/etc/bluetooth/aicbt.conf"
    # 11) WiFi 默认网络"保持连接" (2026-11-21: 裸 AOSP 没有系统 App 发 generic WiFi 请求,
    #     插着网线时 WiFi 一旦验证通过就被 ConnectivityService 按"没人需要"linger 掉;
    #     给 PRIMARY client 的 NetworkScore 挂 KEEP_CONNECTED_FOR_HANDOVER, 保住连接,
    #     同时保留 AOSP 默认以太网优先排序, 不干扰有线调试链路)
    "packages/modules/Wifi/service/java/com/android/server/wifi/WifiScoreReport.java"
)
# 整目录镜像映射
DIR_MAP=(
    "$DREL/rk3528_m28k"
)

# ---- 单文件 ----
push_files() {
    for rel in "${FILE_MAP[@]}"; do
        [ -f "$PROJ/src/$rel" ] || { echo "ERR src 里缺: src/$rel"; exit 2; }
        mkdir -p "$SDK/$(dirname "$rel")"
        cp -a "$PROJ/src/$rel" "$SDK/$rel"
        echo "  → file: $rel"
    done
}
check_files() {
    local bad=0
    for rel in "${FILE_MAP[@]}"; do
        if [ ! -f "$PROJ/src/$rel" ]; then echo "  MISS src: $rel"; bad=$((bad+1)); continue; fi
        if [ ! -f "$SDK/$rel" ];        then echo "  MISS sdk: $rel"; bad=$((bad+1)); continue; fi
        [ "$(md5sum "$PROJ/src/$rel" | cut -d' ' -f1)" = "$(md5sum "$SDK/$rel" | cut -d' ' -f1)" ] \
            || { echo "  DIFF file: $rel"; bad=$((bad+1)); }
    done
    echo "  files: 比对 ${#FILE_MAP[@]} 个, 不一致 $bad"
    return $((bad>0))
}
pull_files() {
    for rel in "${FILE_MAP[@]}"; do
        [ -f "$SDK/$rel" ] || { echo "  ! 源码树里没有 $rel, 跳过"; continue; }
        mkdir -p "$PROJ/src/$(dirname "$rel")"
        cp -a "$SDK/$rel" "$PROJ/src/$rel"
        echo "  ← file: $rel"
    done
}

# ---- 整目录 ----
push_dirs() {
    for rel in "${DIR_MAP[@]}"; do
        [ -d "$PROJ/src/$rel" ] || { echo "ERR src 里缺目录: src/$rel"; exit 2; }
        mkdir -p "$SDK/$rel"
        rsync -a --delete "$PROJ/src/$rel/" "$SDK/$rel/"
        echo "  → dir : $rel/ ($(find "$SDK/$rel" -type f | wc -l) 个文件)"
    done
}
check_dirs() {
    local bad=0
    for rel in "${DIR_MAP[@]}"; do
        [ -d "$PROJ/src/$rel" ] || { echo "  MISS src dir: $rel"; bad=$((bad+1)); continue; }
        [ -d "$SDK/$rel" ] || { echo "  MISS sdk dir: $rel"; bad=$((bad+1)); continue; }
        local out; out=$(diff -rq "$PROJ/src/$rel" "$SDK/$rel" 2>&1 || true)
        if [ -n "$out" ]; then echo "$out" | sed 's/^/  DIFF dir: /' | head -10; bad=$((bad+1)); fi
        # 反向: 源码树多出来的文件也算不一致
        local extra; extra=$(cd "$SDK/$rel" && find . -type f | while read -r f; do [ -f "$PROJ/src/$rel/$f" ] || echo "$f"; done)
        if [ -n "$extra" ]; then echo "$extra" | sed 's/^/  EXTRA sdk: /' | head -10; bad=$((bad+1)); fi
    done
    echo "  dirs : 比对 ${#DIR_MAP[@]} 个, 不一致 $bad"
    return $((bad>0))
}
pull_dirs() {
    for rel in "${DIR_MAP[@]}"; do
        [ -d "$SDK/$rel" ] || { echo "  ! 源码树里没有 $rel, 跳过"; continue; }
        mkdir -p "$PROJ/src/$rel"
        rsync -a --delete "$SDK/$rel/" "$PROJ/src/$rel/"
        echo "  ← dir : $rel/ ($(find "$PROJ/src/$rel" -type f | wc -l) 个文件)"
    done
}

# ---- 内联补丁 1: kernel Makefile 登记 dtb ----
patch_kernel_mk() {
    local mk="$SDK/$KREL/Makefile"
    [ -f "$mk" ] || { echo "  ! 没有 $mk, 跳过"; return 0; }
    if grep -qF 'rk3528-mangopi-m28k-android.dtb' "$mk"; then
        echo "  = kernel Makefile 已登记 rk3528-mangopi-m28k-android.dtb"
        return 0
    fi
    python3 - "$mk" <<'PY'
import sys
mk = sys.argv[1]
line = 'dtb-$(CONFIG_ARCH_ROCKCHIP) += rk3528-mangopi-m28k-android.dtb\n'
lines = open(mk).read().splitlines(True)
out, done = [], False
for l in lines:
    out.append(l)
    if not done and l.startswith('dtb-$(CONFIG_ARCH_ROCKCHIP) += rk3528-iotest-lp3-v10.dtb'):
        out.append(line); done = True
if not done:                       # 兜底: 插到第一个 rk3528 dtb 行之后
    out = []
    for l in lines:
        out.append(l)
        if not done and l.startswith('dtb-$(CONFIG_ARCH_ROCKCHIP) += rk3528-'):
            out.append(line); done = True
if not done:
    print('  ! 未找到 rk3528 dtb 段, 需手工加: ' + line.strip()); sys.exit(0)
open(mk, 'w').writelines(out)
print('  + kernel Makefile 已加: ' + line.strip())
PY
}
check_kernel_mk() {
    local mk="$SDK/$KREL/Makefile"
    if [ -f "$mk" ] && ! grep -qF 'rk3528-mangopi-m28k-android.dtb' "$mk"; then
        echo "  MISS kernel Makefile 未登记 rk3528-mangopi-m28k-android.dtb"; return 1
    fi
    echo "  kernel Makefile: dtb 已登记"
    return 0
}

# ---- 内联补丁 2: external/wifi_driver/Makefile 打开 aic8800 ----
patch_aic8800_mk() {
    local mk="$SDK/external/wifi_driver/Makefile"
    [ -f "$mk" ] || { echo "  ! 没有 $mk, 跳过"; return 0; }
    python3 - "$mk" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8', errors='replace').read()
want = 'obj-$(CONFIG_AIC8800_WLAN_SUPPORT) += aic8800/'
if '\n' + want in s:
    print('  = wifi_driver/Makefile 已打开 aic8800'); raise SystemExit(0)
if '# ' + want in s:
    s = s.replace('# ' + want, want, 1)
    open(p, 'w', encoding='utf-8').write(s)
    print('  + wifi_driver/Makefile 已取消注释: ' + want)
else:
    print('  ! wifi_driver/Makefile 结构变了, 找不到注释版 aic8800 行 => 需人工确认'); raise SystemExit(3)
PY
}
check_aic8800_mk() {
    local mk="$SDK/external/wifi_driver/Makefile"
    if [ -f "$mk" ] && grep -q '^obj-$(CONFIG_AIC8800_WLAN_SUPPORT) += aic8800/' "$mk"; then
        echo "  wifi_driver/Makefile: aic8800 已启用"; return 0
    fi
    echo "  MISS wifi_driver/Makefile 未启用 aic8800"; return 1
}

# ---- 主流程 ----
echo "== install_board  PROJ=$PROJ  SDK=$SDK  MODE=$MODE"
case "$MODE" in
push)
    push_files
    push_dirs
    patch_kernel_mk
    patch_aic8800_mk
    echo "OK  (跑 --check 复核)"
    ;;
check)
    rc=0
    check_files || rc=1
    check_dirs  || rc=1
    check_kernel_mk || rc=1
    check_aic8800_mk || rc=1
    if [ "$rc" = 0 ]; then echo "OK"; else echo "DIFF (跑 --push 或 --pull)"; exit 1; fi
    ;;
pull)
    pull_files
    pull_dirs
    echo "  ! kernel Makefile / wifi_driver Makefile 的内联补丁不回收 (由脚本维护)"
    echo "OK"
    ;;
esac
