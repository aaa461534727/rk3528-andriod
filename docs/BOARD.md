# Android/rk3528_android/docs/BOARD.md — 板卡与硬件资源核对表

> **用途**: 上板前 30 秒核对"我连的是哪块板、用什么口、什么账号、烧的什么固件"。
> 与 README 信息卡的分工: 信息卡写"一句话/状态"; 本文件写**硬件细节 + 复现命令**。
> 换板 / 换固件 / 换 IP / 换串口 **必须同步本文件** (否则下个 AI 会连错板)。

---

## 1. 板卡清单

| # | 板 | 型号 / SoC | 内存/存储 | 用途 | 状态 |
|---|---|---|---|---|---|
| 1 | MangoPi M28K | RK3528 (4×Cortex-A53) | DDR 待确认 / eMMC 29,820 MB (~32 GB) | 本项目唯一目标板 | ⏳ 未接本机 |

> **⚠️ DDR 容量尚未确认** —— 影响 `parameter.txt` 的分区大小与可用内存。
> 板子接上后 `cat /proc/meminfo` 或 u-boot 启动日志确认, 然后回填此处。

## 2. 访问方式

| 项 | 值 | 说明 |
|---|---|---|
| **有线 IP** | — | 首次启动由 DHCP 分配; 定下来后再填 |
| **串口** | `/dev/ttyUSB*` @ **1500000** 8N1 | 🔴 **不是 115200**! u-boot defconfig `CONFIG_BAUDRATE=1500000` |
| **串口识别** | 当前 `/dev/ttyUSB0` 是**海奇 hc16xx Buildroot 板**（root/root, `MemTotal 69616 kB`）, **不是** M28K | 接 M28K 前先 `lsusb` 看 `2207:350c` / `2207:352b` |
| **USB 烧录 VID:PID** | `2207:350c` (Maskrom) / Loader 模式另见 dmesg | 见 `docs/FLASH.md` |
| **ADB** | `adb devices` → M28K 序列号 | Android 起来后可用 |
| **登录后第一件事** | `cat /proc/device-tree/model; getprop ro.build.version.release` | 确认板 + 版本 |

## 3. 固件与烧录

| 项 | 内容 |
|---|---|
| **当前固件** | ⏳ 尚无 —— 本项目要产出的就是第一个 Android 13 镜像 |
| **历史固件** | Armbian (见 `rk3528-armbian` 项目) —— 烧 Android 会覆盖它 |
| **烧录制法 A** | 板子在 loader/fastboot → `upgrade_tool uf update.img`（`update.img` = RKFW/RKAF 容器） |
| **烧录制法 B** | Maskrom → `rkdeveloptool db rk3528_spl_loader_v1.07.104.bin` → `ef` → `wl 0 <镜像>` → `rd` |
| **回滚** | 重刷 Armbian（`rk3528-armbian` 里有镜像 + 流程） |

> ⚠️ `rkdeveloptool` 只吃 **LDR 格式 loader**（`rk3528_spl_loader_v1.07.104.bin`），不吃 u-boot 出的 `idbloader.img`（RKNS 容器）。
> Android 的 `update.img` **不要**用 `rkdeveloptool wl 0`（它是容器不是 GPT 整盘镜像）。

## 4. 硬件资源 / 引脚 (来自 OpenWrt DTS `rk3528-mangopi-m28k.dts`，已上板长期验证)

| 资源 | 值 / 说明 | DTS 节点 |
|---|---|---|
| **eMMC** | 8-bit, HS400 | `&sdhci` (mmc0) |
| **TF 卡** | 4-bit, UHS-SDR104 | `&sdmmc` (mmc1) |
| **WiFi** | AIC8800 (WiFi6), **SDIO0**, 复位 GPIO1_A6, 唤醒 GPIO1_A7 | `&sdio0` + `sdio_wifi@1` + `sdio_pwrseq` |
| **BT** | 同一颗 AIC8800, **UART2** (m1 mux) + BT 使能脚 | `&uart2` |
| **千兆网 #1** | GMAC1 RGMII + **RTL8211F** (reset GPIO4_C2) | `&gmac1` + `&mdio1` |
| **千兆网 #2** | **PCIe 2x1 + RTL8111** | `&pcie2x1` |
| **HDMI** | HDMI TX + HDMI PHY | `&hdmi` / `&hdmiphy` / `&hdmi_in_vp0` |
| **USB** | **只有 USB2**（OTG 口做 host） | `&usbdrd30` (`dr_mode="host"`) |
| **电源** | vdd_arm = **PWM1**, vdd_logic = **PWM2** (`pwm-regulator`) | `vdd_arm` / `vdd_logic` |
| **红外** | GPIO4_C6 (`gpio-ir-receiver`) | `ir-receiver` |
| **LED** | GPIO4_B5 / C0 / B7 (`gpio-leds`) | `leds` |
| **显示** | HDMI 输出；**无 CVBS/TVE**（DTS 里已 `disabled`） | `&route_hdmi` okay / `&tve` disabled |

## 5. 常用板上命令

```bash
# 确认板 + 版本
cat /proc/device-tree/model
getprop ro.build.version.release
getprop sys.boot_completed

# 看网络走哪个口 (双网卡必查)
ip link show eth0; ip link show eth1; ip link show wlan0
ip route get 8.8.8.8

# WiFi 是否起来 (AIC8800)
dmesg | grep -iE "aic8800|aicbsp|aicwf" | tail -20

# USB 口 (确认只挂了 USB2)
lsusb -t
```

## 维护规则

- 板子换 IP / 换固件 / 换串口 → **当天**改本文件 + README 信息卡「服务器 / 板子」
- 固件只记 **md5 + 大小 + 取回路径**, 镜像本身不进仓 (`AGENTS.md` §12.8)
