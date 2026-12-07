#!/bin/bash
# 蓝牙证据采集 (AIC8800D80 / RK3528 M28K)
# 用法: 在家里 VM 上 `bash scripts/bt_evidence.sh > logs/<YYYYMMDD-HHMM>-m28k-bt-verify.log 2>&1`
# 依赖: adb (板子已 `adb connect <ip>:5555`), 板上已有 /data/local/tmp/bt_lescan 与 bt_inquiry
# 在哪跑: 家里 VM (能直连板子的网段); 产出: HAL 状态 / 串口计数 / 真实 BLE + Classic 扫描原始输出
# 注意: 会临时 stop vendor.bluetooth-1-0 独占 /dev/ttyS2, 结束后自动 start + enable 恢复
ADB="/usr/bin/adb"
getser(){ $ADB devices | awk 'NR>1 && $2=="device"{print $1; exit}'; }
$ADB root >/dev/null 2>&1 || true
sleep 2
SER=$(getser); echo "SER=$SER"
[ -n "$SER" ] || { echo "ERR no device"; exit 1; }
A="$ADB -s $SER"

echo "### dumpsys bluetooth_manager"
$A shell "dumpsys bluetooth_manager" 2>/dev/null | head -30
echo "### settings bluetooth_on / rfkill / lsmod"
$A shell "settings get global bluetooth_on; ls /sys/class/rfkill/ | tr '\n' ' '; echo; lsmod | grep -E 'aic8800|bluetooth'"
echo "### serial"
$A shell "grep -E '^2:' /proc/tty/driver/serial"
echo "### 停 HAL 做真实 BLE 扫描"
$A shell "cmd bluetooth_manager disable" >/dev/null 2>&1
$A shell "stop vendor.bluetooth-1-0" >/dev/null 2>&1
sleep 3
$A shell "/data/local/tmp/bt_lescan 15" 2>&1
echo "### 经典 Inquiry"
$A shell "/data/local/tmp/bt_inquiry 12" 2>&1
echo "### 恢复 HAL"
$A shell "start vendor.bluetooth-1-0" >/dev/null 2>&1; sleep 3
$A shell "cmd bluetooth_manager enable" >/dev/null 2>&1; sleep 12
$A shell "dumpsys bluetooth_manager" 2>/dev/null | head -8
$A shell "grep -E '^2:' /proc/tty/driver/serial"
