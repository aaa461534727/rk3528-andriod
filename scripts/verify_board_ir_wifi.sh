#!/bin/bash
# 干什么: 上板一次性验收"红外解码器"和"WiFi(AIC8800D80)"两条链路, 输出可直接抄进 PROGRESS 的证据
# 怎么用: bash scripts/verify_board_ir_wifi.sh [adb 序列号]
#         默认取 $ADB_SERIAL, 否则 127.0.0.1:15556 (办公室→家里 ssh 隧道)
# 依赖:   adb (板子 userdebug, 脚本里会 adb root)
# 在哪跑: 编译机 / 任何能 adb 到板子的机器
# 产出:   终端输出 (建议 tee 到 logs/<YYYYMMDD-HHMM>-m28k-ir-wifi.log 后登记 docs/CAPTURES.md)
#
# 判据 (2026-11-20 定, 见 docs/SYNC_AND_BUILD.md 坑 #20/#21):
#   红外: /proc/bus/input/devices 有 gpio_ir_recv; /sys/class/rc/rc0/protocols 非空;
#         /dev/lirc0 存在 (CONFIG_LIRC=y 的产物)
#   WiFi: ip link 有 wlan0; dmesg 无 "-110" / "file failed to open";
#         /vendor/etc/firmware/aicsdio/ 至少有 fw_patch_table_8800d80_u02.bin;
#         cmd wifi start-scan + list-scan-results 能扫到 AP
set -u
SER="${1:-${ADB_SERIAL:-127.0.0.1:15556}}"
A="adb -s $SER"
SEP() { echo; echo "===== $* ====="; }

$A wait-for-device || { echo "ERR 设备不在线: $SER"; exit 2; }
$A root >/dev/null 2>&1; sleep 2

SEP "0. 设备 / 内核 / DTB"
$A shell 'getprop ro.product.device; uname -a;
  echo "--- DTB 节点 ---";
  for n in wireless-wlan ir-receiver; do
    [ -d /proc/device-tree/$n ] && echo "/proc/device-tree/$n 存在 -> $(tr -d "\0" < /proc/device-tree/$n/compatible 2>/dev/null)" || echo "/proc/device-tree/$n 缺失";
  done;
  echo "--- 显示 ---"; ls /dev/dri 2>/dev/null | tr "\n" " "; echo;
  echo "--- 启动完成 ---"; getprop sys.boot_completed'

SEP "1. 红外 (RC 核心 + 解码器)"
$A shell 'grep -A2 -i "gpio_ir_recv" /proc/bus/input/devices | head -4;
  echo "--- /sys/class/rc/rc0 ---"; ls /sys/class/rc/ 2>/dev/null;
  echo "protocols: $(cat /sys/class/rc/rc0/protocols 2>/dev/null)";
  echo "--- /dev/lirc* ---"; ls -l /dev/lirc* 2>/dev/null || echo "无 /dev/lirc* (LIRC 没开或没起)";
  echo "--- 驱动绑定 ---"; ls /sys/bus/platform/drivers/gpio-ir-receiver/ 2>/dev/null'

SEP "2. WiFi 模块 / 固件"
$A shell 'ls /vendor/lib/modules/ | grep -i aic || echo "无 aic ko";
  echo "--- 固件目录 ---";
  ls /vendor/etc/firmware/aicsdio/ 2>/dev/null | head -6 || echo "缺 /vendor/etc/firmware/aicsdio (device-aic.mk 没生效)";
  echo "个数: $(ls /vendor/etc/firmware/aicsdio/ 2>/dev/null | wc -l)";
  echo "--- HAL 是否认得 c8a1:0182 ---";
  strings /vendor/lib64/librkwifi-ctrl.so 2>/dev/null | grep -c c8a1:0182'

SEP "3. WiFi 接口 / 状态"
$A shell 'ip -o link | grep -i wlan || echo "无 wlan 接口";
  echo "--- dmesg 关键行 ---";
  dmesg | grep -iE "aicbsp|aicwf|rfkill-wlan|sdio card" | grep -vE "AICWFDBG" | tail -12'

SEP "4. WiFi 扫描 (需要 wifi enabled)"
$A shell 'svc wifi enable; sleep 4; cmd wifi status 2>&1 | head -4;
  cmd wifi start-scan >/dev/null 2>&1; sleep 8;
  cmd wifi list-scan-results 2>&1 | head -8'

SEP "5. 网络连通 (以太网仍在)"
$A shell 'ip -o -4 a s | grep -v " lo " | head -3; ping -c1 -W3 223.5.5.5 2>&1 | tail -2'

echo
echo "OK  — 把以上输出 tee 到 logs/ 并登记 docs/CAPTURES.md"
