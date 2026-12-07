# RK3528 (MangoPi M28K) 烧录手册 — 换任何机器照这个来

> ⚠️ **本文档来自同一块板的 Armbian 项目**（GPT 整盘镜像 + `rkdeveloptool wl` 路线）。
> **Android 13 的 `update.img` 是 RKFW/RKAF 容器，不是 GPT 整盘镜像**，烧法不同：
> - 板子有 u-boot/fastboot 或 loader → `upgrade_tool uf update.img`（见 `SYNC_AND_BUILD.md` §6.1）
> - 板子处于 Maskrom（变砖/第一次） → 先用本文档的 `db` 下 LDR loader 进 loader 模式，**再用 `upgrade_tool uf`**
> - ⚠️ **不要** `rkdeveloptool wl 0 update.img`（容器不是整盘镜像，写进去不能启动）
>
> 本文档的 `ef`（擦 eMMC）与 `db`（下 LDR loader）对 Android 同样适用，是救援/回滚的底座。

> 实测环境: dengbaowen-ubuntu-2 (VMware Ubuntu) + M28K eMMC, 2026-10-31 全流程跑通并逐字节校验。
> 结论先行: **rkdeveloptool 1.32 + rkbin LDR loader (`rk3528_spl_loader_v1.07.104.bin`)**, 三步 `db → ef → wl`, 不要用 u-boot 的 `idbloader.img`, 不要用 `upgrade_tool`。

---

## 0. 物料清单 (缺一不可)

| 物料 | 位置 | 校验 |
|---|---|---|
| **loader (LDR 格式)** | `sdk/rk3528_armbian/framework/cache/sources/rkbin-tools/rk35/rk3528_spl_loader_v1.07.104.bin` | 453,056 B, 文件头魔数 `4c 44 52 20` = `"LDR "` |
| **整盘镜像** | `sdk/rk3528_armbian/artifacts/images/Armbian-unofficial_26.11.0-trunk_Mangopi-m28k_trixie_vendor_6.1.172_minimal.img` | 3,091,202,048 B, md5 `49dc6efe5a886bb19769d0a93f3314d5` |
| **烧录工具** | `/usr/local/sbin/rkdeveloptool` (见 §1 编译安装) | `rkdeveloptool -V` → ver 1.32 或更新 |

> 板子侧: eMMC = SAMSUNG 29,820 MB / 61,071,360 扇区, USB `2207:350c` (Maskrom/Rockusb)。
> 镜像只占前 6,037,504 扇区, 其余空间空闲 (系统首启会自动扩容 rootfs)。

---

## 1. 装 rkdeveloptool

### 1.1 优先试包管理器 (新版 Ubuntu 常有)

```bash
sudo apt update && sudo apt install -y rkdeveloptool
rkdeveloptool -V
```

### 1.2 找不到包 → 源码编译 (本次用的就是这条)

```bash
sudo apt update
sudo apt install -y libudev-dev libusb-1.0-0-dev dh-autoreconf pkg-config libusb-1.0 build-essential git wget

git clone https://github.com/rockchip-linux/rkdeveloptool
cd rkdeveloptool
autoreconf -i
./configure
make -j$(nproc)
sudo cp rkdeveloptool /usr/local/sbin/
rkdeveloptool -V          # 期望 ver 1.32+
```

> 参考: Armbian 官方文档 + Radxa 文档里 Debian/Ubuntu 的通用安装指南 (方法二)。
> 编译出来的二进制**建议留一份**到 `sdk/rk3528_armbian/artifacts/flash/rkdeveloptool`, 换机器直接拷, 免重编。

---

## 2. 让板子进 Maskrom

1. 板子断电, **按住 MASKROM 键**(或短接 maskrom 点)再上电, 保持 2~3 秒后松开
2. 检查:

```bash
lsusb | grep 2207                 # 期望 2207:350c
sudo rkdeveloptool ld             # 期望 DevNo=1 ... Maskrom
```

**虚拟机必看 (VMware/VirtualBox)**: USB 设备必须手动接到 VM —— 菜单「虚拟机 → 可移动设备 → Rockchip USB 设备 → 连接」, 否则宿主机会抢走, 表现为 `lsusb` 里根本没有 2207。
若 `ld`/后续命令报 `Creating Comm Object failed`, 先查有没有残留进程占着 usbfs:

```bash
pgrep -a rkdeveloptool; pgrep -a upgrade_tool    # 有就 kill 掉再重试
```

---

## 3. 三步烧录 (顺序不能变)

```bash
cd ~/project-framework/rk3528-armbian/sdk/rk3528_armbian/artifacts
LOADER=../framework/cache/sources/rkbin-tools/rk35/rk3528_spl_loader_v1.07.104.bin
IMG=images/Armbian-unofficial_26.11.0-trunk_Mangopi-m28k_trixie_vendor_6.1.172_minimal.img

# ① 下 loader —— 期望 "Downloading bootloader succeeded."
sudo rkdeveloptool db $LOADER

# ②  整片擦 —— 期望 "Erase Flash total 61071360, current 61071360" + "Erasing flash complete."
sudo rkdeveloptool ef

# ③ 整盘写 (从 LBA 0) —— 期望 "Write LBA from file (100%)"
sudo rkdeveloptool wl 0 $IMG

# ④ 复位启动
sudo rkdeveloptool rd
```

耗时参考 (USB 2.0, 实测): `db` <1 s · `ef` 4 s (eMMC discard, 不是物理全擦) · `wl` 2 min 20 s (~22 MB/s) · `rd` 立即生效。

### 3.1 loader 下成功后的正常现象

设备会**重新枚举**成 `2207:350c`, 字符串变成 `Product=USB-MSC  Manufacturer=RockChip` —— 这是 Rockusb over BOT, **不会**出现 `/dev/sdX`, 属正常。
用只读命令确认 loader 活着 (不改数据):

```bash
sudo rkdeveloptool rci    # Chip Info: 38 32 35 33
sudo rkdeveloptool rid    # Flash ID: 45 4D 4D 43 20
sudo rkdeveloptool rfi    # SAMSUNG / 29820 MB / 61071360 Sectors
sudo rkdeveloptool rcb    # Read LBA / Write LBA = enabled
```

---

## 4. 写完必须校验 (别信"100%"就完事)

整盘回读并与源镜像比 md5 —— 这是唯一能证明"写进去的和构建产物一模一样"的方法:

```bash
SEC=$(( $(stat -c%s $IMG) / 512 ))     # 6037504
sudo rkdeveloptool rl 0 $SEC /tmp/rb.img
md5sum /tmp/rb.img $IMG                # 两个 md5 必须相同
sudo rm -f /tmp/rb.img
```

实测结果 (2026-10-31): 回读 md5 `49dc6efe5a886bb19769d0a93f3314d5` = 源镜像, 头 1 MiB `028c2bdbe9907636fe279996bcd6d6e9` 也一致, LBA1 处 `EFI PART` 正常。

---

## 5. 三条死路 (踩过, 别重试)

| 做法 | 现象 | 原因 |
|---|---|---|
| `rkdeveloptool db idbloader.img` | `Opening loader failed` | u-boot 出的 `idbloader.img` 是 **RKNS 容器**, rkdeveloptool 只吃 **LDR** 格式 (本仓 `artifacts/flash/idbloader.img` 就是这种, 只能给别的工具用) |
| `upgrade_tool db <RKNS>` / `upgrade_tool db <LDR>` | `invalid tag` / `Download boot failed, check ddr` | upgrade_tool v2.17 只认 LDR, 且 db 阶段有缺陷; 曾误判为 "DDR v1.07 vs v1.09 版本不匹配", **该判断已作废** —— 换 rkdeveloptool 后同一个 v1.07 loader 一次成功 |
| Windows RKDevTool「升级固件」页喂 3.09 GB `.img` | 报「构建镜像失败」 | 该页只认 Rockchip `update.img`(RKFW); 我们的镜像是 **GPT 整盘** (`0x55aa` + `0xEE` 保护分区, GPT 头在 LBA1)。要嘛用「下载镜像」页 (先下载 Boot=`idbloader.img`... 不推荐), 要嘛老实用 Linux + rkdeveloptool |

自制 loader (`artifacts/flash/spl_loader_ddr109.bin`, 用 v1.09 DDR 重排 UsbHead) 也走不通 (`wrong hash of loader`), **已作废, 别再试**。

---

## 6. 上板第一次起来之后 (镜像内已就绪的部分)

- 串口: **1500000 8N1**, 默认登录 `root / root`
- 有线: 两口中插 **丝印 eth1** 那个 (`enp1s0`), 内核会起 DHCP; 另一口 `end0/end1` 是 SoC GMAC, 本次未用
- SSH: `ssh root@<板IP>` (镜像已开 `PermitRootLogin yes` + `PasswordAuthentication yes`), 密码 `root`
- **`ifconfig` 缺失**: 这是 Armbian minimal, 不带 net-tools, 也没装 NetworkManager —— 不是故障, 用 `ip -br a` / `ip r` / `iw dev`。
  临时修: `apt install -y net-tools` (2026-10-31 已在板上装好, 板子有外网, 243 kB/1s);
  永久修: 已把 `net-tools iproute2 wireless-tools usbutils` 加进 `userpatches/customize-image.sh` 的装包列表, **下次出的镜像自带 ifconfig**
- AIC8800 驱动**不在镜像里**, 要单独装: 见 §7

---

## 7. AIC8800 WiFi/BT 装驱动 (本次实测)

```bash
# 本机 → 板子
scp sdk/rk3528_armbian/artifacts/build/aic8800-m28k-6.1.172-vendor-rk35xx-20261030-0640.tar.gz root@<板IP>:/root/
ssh root@<板IP>
cd /root && mkdir -p aic && tar xzf aic8800*.tar.gz -C aic && cd aic && sh install.sh
```

### 7.1 ⚠ 预编译 .ko 可能 vermagic 不符

本次板上直接 `modprobe` 报 `disagrees about version of symbol module_layout` (vermagic 字符串相同也没用 —— CRC 取决于内核构建配置)。
解法: **在板上现场重编** (板上有 `linux-headers-6.1.172-vendor-rk35xx` + gcc/make, 4×A53 约 2 分钟):

```bash
# 本机把源码传上去
tar czf /tmp/aic-src.tgz -C sdk/rk3528_armbian/src/aic8800-sdio aic8800/sdio
scp /tmp/aic-src.tgz root@<板IP>:/root/
# 板上
cd /root && tar xzf aic-src.tgz && cd aic8800/sdio/aic8800
make -C /lib/modules/$(uname -r)/build M=$PWD modules -j4
cp aic8800_bsp/aic8800_bsp.ko aic8800_fdrv/aic8800_fdrv.ko aic8800_btlpm/aic8800_btlpm.ko /lib/modules/$(uname -r)/updates/
depmod -a
```

### 7.2 ⚠⚠ 上电时序: bsp 必须赶在 SDIO 枚举"之前"注册

默认 `modules-load.d` 在 mmc 之后才加载 bsp, 结果是:

```
aicbsp_dummy_sdmmc: probe of mmc2:390b:1 failed with error -110   ← 超时
Bluetooth: hci0: request_module failed: 256
```

`aic8800_bsp` 靠注册 `aicbsp_dummy_sdmmc` 抓 SDIO func2 来完成"上电", 且**只等 2 秒**; 卡早就枚举完了就抢不到。
**手法**: 解绑 mmc2 → 后台 `modprobe aic8800_bsp` → 等 `/sys/bus/sdio/drivers/aicbsp_dummy_sdmmc` 出现 → 立刻重绑 mmc2 触发枚举 → 再载 fdrv/btlpm。
本次已做成开机服务 (`/usr/local/sbin/aic8800-boot.sh` + `aic8800-powercycle.service`, 已 enable), 重启后 `wlan0/wlan1` 自动出现。

> 坑中坑: 解绑后 `/sys/bus/platform/drivers/dwmmc_rockchip/ffc10000.mmc` 软链会消失, 判断设备还在不在要用 `/sys/bus/platform/devices/ffc10000.mmc` —— 用错路径会导致"解绑了但永远绑不回来", 表现就是重启后连 mmc2 都没有。

### 7.3 本次实测结果

| 项 | 状态 |
|---|---|
| SDIO 卡枚举 | ✅ `mmc2:390b:1/2` (SDR104, 198 MHz) |
| WiFi 驱动 | ✅ `aic8800_bsp` + `aic8800_fdrv`, `wlan0` MAC f4:20:15:67:83:55 / `wlan1` :54 |
| WiFi 扫描 | ✅ `iw dev wlan0 scan` 出真实 SSID (Sun_2.4g / FCYK5200 / CMCC-1602 ...) |
| 蓝牙固件 | ✅ `fmacfwbt_8800d80_u02.bin` 加载, BT patch `Nov 18 2024` |
| 蓝牙 HCI | ✅ **通了** (见 7.4): hci0 `F4:20:15:67:83:56`, ACL MTU 1021:9 / SCO 255:4, `Powered: yes`, 扫描出真设备 |

### 7.4 蓝牙必须改 `CONFIG_SDIO_BT=n` (本次真因)

默认打包的 `CONFIG_SDIO_BT=y` 会把 BT 挪到 SDIO 通道 (`aic_btsdio` 自己注册一个 hci, 且 hdev 名字是空的, bluez 看不到), 而板子的 BT 是**接在 uart2 上**的 (dtb `cvte,aic8800-bt`, 内核 `hci_aic` serdev)。此时 UART 侧 HCI 命令全是 `0x0c14 tx timeout`。

```bash
# 板端源码树里改两处
sed -i 's/^CONFIG_SDIO_BT *= *y/CONFIG_SDIO_BT = n/' \
    aic8800_bsp/Makefile aic8800_fdrv/Makefile
make -C /lib/modules/$(uname -r)/build M=$PWD modules -j4
cp aic8800_bsp/aic8800_bsp.ko aic8800_fdrv/aic8800_fdrv.ko \
   aic8800_btlpm/aic8800_btlpm.ko /lib/modules/$(uname -r)/updates/
depmod -a && reboot
```

重启后还要 **`rfkill unblock bluetooth`** —— `aic8800_btlpm` 的 `rfkill_bluetooth_init` 默认 `start_block=1`, 不解除就报
`Can't init device hci0: Operation not possible due to RF-kill (132)`。已写进 `/usr/local/sbin/aic8800-boot.sh`。

验证:

```bash
hciconfig hci0            # UP RUNNING + 真实 BD 地址
bluetoothctl show         # Powered: yes
bluetoothctl --timeout 15 scan on   # 应出现周围设备
```

> 内核链路: `hci_aic.aic_setup()` 先等 CTS 10s → `request_module("aic8800_fdrv_sdio")` (靠 `/etc/modprobe.d/aic8800.conf` 的 alias 指到 aic8800_fdrv) 让 SDIO 侧把 BT 固件下到芯片 → 之后 HCI 才在 UART 上跑。所以 bsp/fdrv 必须先于蓝牙初始化就绪。
>
> 另一条坑: **不要 rmmod aic8800_bsp** —— 本内核卸它会踩 `driver_sysfs_remove` 的 UAF oops。开机只走一条加载路径 (`modules-load.d/aic8800.conf` 已改名为 `.disabled`, 由 `aic8800-powercycle.service` 独家负责)。

---

## 8. 换机器速查 (TL;DR)

```bash
# 1) 工具
sudo apt install -y libudev-dev libusb-1.0-0-dev dh-autoreconf pkg-config libusb-1.0 build-essential git
git clone https://github.com/rockchip-linux/rkdeveloptool && cd rkdeveloptool   && autoreconf -i && ./configure && make -j$(nproc) && sudo cp rkdeveloptool /usr/local/sbin/
# 2) 物料 (从 sdk 仓取)
#    rk3528_spl_loader_v1.07.104.bin  +  Armbian-*_minimal.img
# 3) 板子按住 MASKROM 上电 → 虚拟机里把 Rockchip USB 接到本机
sudo rkdeveloptool ld          # DevNo=1 ... Maskrom
sudo rkdeveloptool db rk3528_spl_loader_v1.07.104.bin
sudo rkdeveloptool ef
sudo rkdeveloptool wl 0 <image>.img
sudo rkdeveloptool rd
```

## 9. 现状: 板上是"新内核 + overlayfs 覆盖层", 不是整包刷过的新镜像 (2026-11-21)

`update.img` 已经打出来了 (1,503,074,890 B, md5 `1e0b6de9fdf16a279c45a302ac7ed4a8`), 但**还没整包刷到板子上**; 板上能跑的 WiFi 是这样来的:

| 部件 | 现在在哪 | 重启后还在? | 恢复出厂后还在? |
|---|---|---|---|
| 新内核 + DTB (红外 13 解码器 / 删掉重复 pinctrl / display okay / console=ttyS0) | **真 boot 分区** (`adb push` + `dd if=/dev/block/by-name/boot`) | ✅ | ✅ |
| `aicsdio` 13 个固件 + 新 `librkwifi-ctrl.so` (c8a1:0182) + 新 `libwifi-hal.so` (bsp 预加载) | **overlayfs 覆盖层** (`/mnt/scratch` = `/data` 的 f2fs, upper 在 `overlay/vendor/upper`) | ✅ | ❌ 一起清掉 |

所以: **日常用完全够** (重启不掉), 只有"恢复出厂设置"才会退回没 WiFi 的状态。

要彻底固化 (镜像自带, 恢复出厂也带着), 就整包刷一次:

```bash
# 家里那台 (USB 接板子) ：
cd ~/rk3528-flash
md5sum update-new.img            # 必须是 1e0b6de9fdf16a279c45a302ac7ed4a8
# 板子进 loader/maskrom 后：
upgrade_tool uf update-new.img    # 期望 Download Firmware Success / Upgrade firmware ok.
```

**进 loader 的两条路**:
1. **`adb reboot loader`** —— u-boot 收到后进 rockusb。⚠ 内核 DTS 里 OTG 是 `dr_mode="host"`, 但 u-boot 用的是自己的 dts (没改 host), 所以**一般能进**; 万一进去后 `lsusb` 看不到设备, 只能**断电重启**回正常系统 (loader 标志不持久)。
2. **MASKROM 按键 + 上电** (最稳) —— 见 §2。

> 为什么这次没直接刷: 刷完到"能开机"中间有 3~5 分钟板子是死的, 而当时没人在板子旁边按按键/断电 ⇒ 风险大于收益 (板上已经能跑)。等你方便时刷一次即可。
