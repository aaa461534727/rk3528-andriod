#!/bin/bash
# 干什么: 把 AIC8800 WiFi 的两处 vendor 侧修正推上已在跑的板子 (不用重编整包就能验证冷启动)
#         ① /vendor/etc/firmware/aicsdio/*  ← 硬件树里 hardware/aic/firmware/aicsdio/aic8800D80/
#         ② /vendor/lib[64]/librkwifi-ctrl.so ← HAL 芯片表补了 c8a1:0182 的新版
# 怎么用: bash scripts/push_vendor_wifi.sh [adb 序列号]
#         默认序列号取 $ADB_SERIAL, 否则用 127.0.0.1:15556 (办公室→家里 ssh 隧道)
# 依赖:   adb (板子 userdebug + `adb root`), 编译树里有 out/target/product/rk3528_m28k/
# 在哪跑: 编译机 (要能 adb 到板子)
# 产出:   板子 /vendor 里两处文件更新; 会打印 remount 方式与 md5 核对结果
#
# 前提: /vendor 是动态分区 (dm-linear, ro)。Android 13 userdebug 上 `adb remount` 会走
#       overlayfs 覆盖 (需 `adb disable-verity` + 重启一次), 覆盖层存在 /data 里, 重启不丢,
#       所以拿来做"冷启动验证"是有效的; 永久正确做法仍是重编 vendor 镜像 (build.sh -A)。
set -u
PROJ="$(cd "$(dirname "$0")/.." && pwd)"
SDK="${SDK:-$HOME/rk3528_android13_ws}"
SER="${1:-${ADB_SERIAL:-127.0.0.1:15556}}"
A="adb -s $SER"
FW_SRC="$SDK/hardware/aic/firmware/aicsdio/aic8800D80"
SO64="$SDK/out/target/product/rk3528_m28k/vendor/lib64/librkwifi-ctrl.so"
SO32="$SDK/out/target/product/rk3528_m28k/vendor/lib/librkwifi-ctrl.so"

[ -d "$FW_SRC" ] || { echo "ERR 缺固件目录: $FW_SRC"; exit 2; }
[ -f "$SO64" ]   || { echo "ERR 缺 HAL .so: $SO64 (先 m librkwifi-ctrl)"; exit 2; }

echo "== 0. 设备 =="
$A wait-for-device || exit 3
$A root >/dev/null 2>&1; sleep 2
$A shell id | head -1

echo "== 1. 关 verity + remount (首次会要求重启) =="
$A disable-verity 2>&1 | tail -2
if ! $A shell 'mount | grep -q " /vendor .*\(rw\|overlay\)"'; then
    $A remount 2>&1 | tail -3
fi
$A shell 'mount | grep " /vendor "' | tail -1

echo "== 2. push HAL .so =="
$A push "$SO64" /vendor/lib64/librkwifi-ctrl.so || exit 4
$A push "$SO32" /vendor/lib/librkwifi-ctrl.so   || exit 4
$A shell 'chmod 644 /vendor/lib64/librkwifi-ctrl.so /vendor/lib/librkwifi-ctrl.so; md5sum /vendor/lib64/librkwifi-ctrl.so'

echo "== 3. push AIC 固件 (13 个) =="
$A shell 'mkdir -p /vendor/etc/firmware/aicsdio' || exit 5
$A push "$FW_SRC"/. /vendor/etc/firmware/aicsdio/ || exit 5
$A shell 'ls /vendor/etc/firmware/aicsdio | wc -l; ls /vendor/etc/firmware/aicsdio | head -4'

echo "== 4. 复核 =="
$A shell 'md5sum /vendor/lib64/librkwifi-ctrl.so; strings /vendor/lib64/librkwifi-ctrl.so | grep -c c8a1:0182'
echo "下一步: $A reboot; 起来后验 'ls /dev/lirc0' / 'cat /sys/class/rc/rc0/protocols' / 'ip link | grep wlan0'"
echo "OK"
