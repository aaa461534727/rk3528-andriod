# SYNC_AND_BUILD — RK3528 (MangoPi M28K) 从零同步源码并编出 Android 13 镜像

> 本文是**唯一操作手册**。按这里从头走一遍，能得到一套可编译的 RK3528 Android 13 源码树，
> 并编出 `update.img` 烧进 M28K 的 eMMC。
> 命令都在 **Ubuntu 22.04 普通用户**下执行（**不要 root 编译**）。
> 实测耗时（本机 8 vCPU / 11 G 内存 + 16 G swap）：`repo sync` 首轮 **数小时**（取决于到 gitlab 的带宽）、
> 全量编译 **约 3~5 小时**（`-J6`）。

---

## 0. 先看清三样东西不是一回事

```
本仓 rk3528_android (几 MB, GitHub)      源码树 (~110 GB, 本机磁盘)         产出
├── src/            ─── install_board.sh ──►  1234 个 git 仓 (repo sync 拉)     update.img
├── scripts/                                     + 我们的板级覆盖                (~2 GB)
└── docs/                                        (DTS / device / u-boot / config)
```

- **源码本体不进仓**：`repo sync` 按 Rockchip 公开镜像的 manifest 拉，几小时下完 100+ GB。
- **我们自己的改动只有 `src/`**：`repo sync` 不会带上它，必须靠 `install_board.sh` 铺进去。
  **忘了这一步 = 编出来的固件没有 M28K 的板级 DTS / 没有 `rk3528_m28k` lunch 目标。**

---

## 1. 版本结论：RK3528 公开可用的最高版本 = **Android 13**

| 项目 | 值 | 依据 |
|---|---|---|
| Android | **13**（`android-13.0-mid-rkr*`） | Rockchip/Radxa 公开镜像组 `rockchip_radxa_android13`（GitLab） |
| 内核 | **5.10.157** | `kernel-5.10/Makefile` |
| manifest | `radxa.xml`，**1170 个 project，全 `master`** | 实测 `repo init` + `git ls-remote` 逐个对得上 |
| 参考板级目标 | `rk3528_box`、`rk3528_rock_2a` | `device/rockchip/rk3528/AndroidProducts.mk` |

**为什么不是 Android 14**：把 GitLab 上 `rockchip_android14_*` 系全部组（`rockchip_android14_main`、
`rockchip_android14_rk3576`、`rockchip_android14_radxa_rkr6`）搜 `3528` —— **0 命中**；
`rockchip_android_r` / `rockchip_android_s` / `rockchip_andrid11` / `rockchip_radxa_android11_rkr12` 也都是 0。
即 **Rockchip 没有公开 RK3528 的 Android 14 BSP**，13 就是天花板。

> 旁证：RK3528 BSP 内核只有 5.10（RK3576/RK3588 的 Android 14 用的是 6.1），
> 而 Android 14 GKI 要求 5.10 以上 + 一堆 14 的 HAL 接口，硬凑代价远大于收益。

---

## 2. 环境准备（一次性）

```bash
sudo apt-get update
sudo apt-get install -y git curl rsync python3 bc build-essential zip unzip \
    libssl-dev libncurses5 libncurses5-dev libxml2-utils lz4 zlib1g-dev \
    gcc-multilib g++-multilib device-tree-compiler \
    gcc-aarch64-linux-gnu g++-aarch64-linux-gnu libc6-dev-arm64-cross openjdk-11-jdk

# repo（apt 版本常常太老，用官方脚本）
mkdir -p ~/bin
curl -s https://storage.googleapis.com/git-repo-downloads/repo > ~/bin/repo
chmod a+x ~/bin/repo
export PATH=~/bin:$PATH          # 建议写进 ~/.bashrc

git config --global user.name  "你的名字"
git config --global user.email "你的邮箱"

# 硬指标
df -h    # 目标盘 ≥ 250 GB（源码 ~110G + out/ ~100G）
free -g  # 8G 能编（-J4）；16G 舒服（-J6）；不够就加 swap（本机 16G swap）
nproc    # 核数决定 -J
```

> 本机实测：8 核 / 11 G 物理内存 + 16 G swap，`-J6` 能过。

> **JDK 说明（2026-11-19 实测）**：BSP 的 `build.sh` 里硬写 `export JAVA_HOME=/usr/lib/jvm/java-8-openjdk-amd64`，
> 但 **soong 会用自己的 `prebuilts/jdk/jdk11` 覆盖 JAVA_HOME**（`build/soong/ui/build/config.go:387`），
> 系统 JDK 只影响 `build.sh` 里少数直接调 `java` 的地方 ⇒ Ubuntu 22.04 装 `openjdk-11-jdk` 即可，不必强求 JDK 8。
> （本机 `java-8-openjdk-amd64` 是指向 17 的软链，实测不影响 13 的构建链，因为 soong 会重置。）
>
> **交叉 gcc 说明**：`-K` 用 `CROSS_COMPILE=aarch64-linux-gnu- LLVM=1 LLVM_IAS=1`，实际编译器是 prebuilts 里的 clang，
> 但 u-boot / 部分内核脚本仍会找 `aarch64-linux-gnu-gcc` ⇒ 必须装 `gcc-aarch64-linux-gnu`（本机已装 11.4.0）。

---

## 3. 同步源码

```bash
git clone https://github.com/aaa461534727/rk3528-andriod.git ~/rk3528-andriod   # 本仓: 板级 src/ + 脚本 + 文档
WS=~/rk3528_android13_ws JOBS=8 bash ~/rk3528-andriod/scripts/sync.sh     # 拉 ~110G + 铺 src
```

`sync.sh` 内部等价于：

```bash
mkdir -p $WS && cd $WS
repo init -u https://gitlab.com/rockchip_radxa_android13/manifests -b default -m radxa.xml
repo sync -j8 --no-clone-bundle
SDK=$WS bash ~/rk3528-andriod/scripts/install_board.sh --push    # src/ → 源码树
```

### 3.1 源码已经在本地了

```bash
WS=/已有/源码树 bash ~/rk3528-andriod/scripts/sync.sh --no-sync   # 只重读 manifest + 重铺 src
```

### 3.2 只要纯原厂树（不带板级改动）

```bash
WS=... bash ~/rk3528-andriod/scripts/sync.sh --skip-board
# 这棵树里 lunch 只有 rk3528_box / rk3528_rock_2a，没有 rk3528_m28k
```

### 3.3 sync 中断了

**直接重跑同一条命令**，repo 会续传。**不要删 `.repo`**（删了等于从零开始）。

---

## 4. 板级叠加层到底改了什么（`install_board.sh`）

M28K 的硬件描述来源：该板 OpenWrt SDK（`pangu-owrt`，路径见 `README.md` 信息卡）里的
`target/linux/rockchip/files-5.10/arch/arm64/boot/dts/rockchip/rk3528-mangopi-m28k.dts` —— 这棵树在这块板上
跑了很久，硬件节点是**验证过的**。我们只做 Android 化改造，不重新发明。

| # | `src/` 路径 | 落到源码树 | 说明 |
|---|---|---|---|
| 1 | `kernel-5.10/arch/arm64/boot/dts/rockchip/rk3528-mangopi-m28k-android.dts` | 同名路径 | 板级 DTS。由 M28K 的 OpenWrt dts + `rk3528-android.dtsi` 合成：补 Android 的 `fiq-debugger` / `drm-logo` 保留内存 / vop 配置，去掉 OpenWrt 的 `chosen bootargs`，关掉 TVE（M28K 只有 HDMI） |
| 2 | `kernel-5.10/arch/arm64/configs/m28k.config` | 同名路径 | 板级内核片段：`REGULATOR_PWM`（vdd_arm/vdd_logic 走 PWM）、`R8169`（PCIe 上的 RTL8111）、`IR_GPIO_CIR`、`LEDS_GPIO` |
| 3 | `device/rockchip/rk3528/rk3528_m28k/` | 整目录镜像 | 板级 product：`BoardConfig.mk`（`PRODUCT_KERNEL_DTS` / `PRODUCT_KERNEL_CONFIG` / `PRODUCT_UBOOT_CONFIG`）、`rk3528_m28k.mk`、`config.cfg`、overlay、`recovery.fstab` … |
| 4 | `device/rockchip/rk3528/AndroidProducts.mk` | 整文件覆盖 | 加 `rk3528_m28k` 的 `PRODUCT_MAKEFILES` + `COMMON_LUNCH_CHOICES` —— **这是 `lunch rk3528_m28k-userdebug` 的来源** |
| 5 | `u-boot/configs/mangopi-m28k_defconfig` | 同名路径 | 由 BSP 的 `rk3528_defconfig` 派生，只改 `DEFAULT_DEVICE_TREE="rk3528-mangopi-m28k"` |
| 6 | `u-boot/arch/arm/dts/rk3528-mangopi-m28k.dts` | 同名路径 | 最小 u-boot dts（`CONFIG_USING_KERNEL_DTB_V2=y` ⇒ 正式阶段用内核 DTB，这里只管 SPL 的 DDR/eMMC） |
| 7 | （脚本内联补丁，不在 `src/`） | `kernel-5.10/.../Makefile` | 幂等追加 `dtb-$(CONFIG_ARCH_ROCKCHIP) += rk3528-mangopi-m28k-android.dtb` |
| 8 | （脚本内联补丁，不在 `src/`） | `external/wifi_driver/Makefile` | 上游把 `obj-$(CONFIG_AIC8800_WLAN_SUPPORT) += aic8800/` **注释掉了**，必须打开，否则板上那块 AIC8800 根本不会编出 ko |

三种模式：

```bash
SDK=$WS bash scripts/install_board.sh --push    # src → 源码树（默认）
SDK=$WS bash scripts/install_board.sh --check   # 只比 md5，不一致 exit 1
SDK=$WS bash scripts/install_board.sh --pull    # 源码树 → src（调通了回收）
```

**铁律**：在源码树里调通的改动，**必须** `--pull` 回 `src/` 并提交本仓，否则换机器 / 下次 `repo sync` 就丢了。

---

## 5. 编译

```bash
cd $WS
source build/envsetup.sh
lunch rk3528_m28k-userdebug

# 全量（首次）：u-boot + 内核(含 external wifi ko) + Android + update.img
./build.sh -U -K -A -u -J6
#   产物: $WS/rockdev/Image-rk3528_m28k/update.img  (约 1.5~2 GB)

# 改了内核 / DTS（必须先清内核再编，否则 dtb 不重生成）
./build.sh -K -A -u -J6

# 只编内核 + wifi ko
./build.sh -K -J6

# 只重新打包 update.img（Android 已编过）
./build.sh -u
```

`build.sh` 参数速查：`-U` uboot · `-K` kernel（5.10 自动用 clang）· `-A` android · `-p` 打包进 IMAGE · `-u` update.img · `-J<n>` 并行度 · `-v user|userdebug`。

> **无人值守一条龙**（推荐，尤其 sync 还没跑完时）：
> ```bash
> systemd-run --user --unit=rk3528-build --collect \
>     --setenv=SDK=$WS --setenv=JOBS=6 \
>     bash ~/rk3528-andriod/scripts/auto_build.sh
> journalctl --user -u rk3528-build -f        # 或 tail -f logs/auto-build-*.log
> ```
> 它会先等 `rk3528-sync` 单元退出，再自动铺板级、复核、`lunch`、全量编译、记 md5。

> **注意 `build.sh` 的执行顺序是固定的**：`U → K(内核 + external/wifi_driver 的 ko) → 打包 resource.img → A → p → u`，
> 与你命令行里选项的先后无关。所以首次会自然按正确顺序走完。

### 5.1 单模块（改一个 app / so）

```bash
source build/envsetup.sh && lunch rk3528_m28k-userdebug
m <module_name> -j6
```

### 5.2 只编 WiFi 驱动（开发 aic8800 时最快）

```bash
cd $WS/external/wifi_driver
# aic8800 是 Kbuild 外部模块：进内核源码按 M= 编，或直接跟着 ./build.sh -K 一起出
```

---

## 6. 烧录（两种路，按板子当前状态选）

### 6.1 A：板子已经在跑 Android / u-boot 有 fastboot → 用 `upgrade_tool`

```bash
adb reboot loader                       # 或断电 + 按住 RECOVERY 上电进 loader
sleep 8
sudo upgrade_tool                       # 能看到 "DevNo=1 ... Loader" 即可
sudo upgrade_tool uf $WS/rockdev/Image-rk3528_m28k/update.img
```

成功判据：出现 `Upgrade firmware ok.`。

> ⚠️ `uf` 整包会**按 `parameter.txt` 重建 GPT 并擦 userdata**。

### 6.2 B：板子处于 Maskrom（第一次刷 / 变砖）→ 用 `rkdeveloptool`

这是本项目在 M28K 上**已验证**的路子（详见 `docs/FLASH.md`，来自同板 Armbian 项目）：

```bash
sudo rkdeveloptool db  <rk3528_spl_loader_v1.07.104.bin>   # 下 LDR loader
sudo rkdeveloptool ef                                      # 擦 eMMC 用户区
sudo rkdeveloptool wl  0 <镜像>                             # 从 LBA 0 整盘写
sudo rkdeveloptool rd                                      # 复位
```

> ⚠️ `rkdeveloptool` 只吃 **LDR 格式** loader，不吃 u-boot 出的 `idbloader.img`（RKNS 容器）。
> Android 的 `update.img` 是 **RKFW/RKAF 容器**，走 `upgrade_tool uf` 或 Windows RKDevTool「升级固件」页；
> 不是 GPT 整盘镜像，**不要**用 `rkdeveloptool wl 0`。

### 6.3 C：编译机与板子不在同一张网（远程 / 跨城）→ 镜像怎么搬

**先说结论：不要走 VPN 隧道。** 2026-11-20 实测（办公室 Ubuntu ⇄ 家里 Ubuntu，tailscale）：

| 走法 | 实测速度 | 1.4 GB 需要 |
|---|---|---|
| tailscale 中继（DERP）单流 HTTP | **17 KB/s** | ~23 h ❌ |
| tailscale 4 路并发 | 合计 **11 KB/s**（更差） | ❌ |
| 办公室 tailscale IP 上自建 `http.server` + 家里 curl | **55 KB/s**（单流）/ **57 KB/s**（8 路合计） | ~7 h ❌ |
| samba / sshfs / NFS 挂载后 `cp` | 同一条隧道，**同样 ~17~55 KB/s** | ❌ |

**根因**：两端 `MappingVariesByDestIP: true`（都是对称 NAT，且都套在 VMware NAT 后）＋ 无 IPv6
⇒ tailscale 只能走中继，**中继是整体限速**，换协议 / 加并发都没用（并发反而更低）。
两边公网带宽其实很好（办公室 51↓/47↑ Mbps，家里 26↓ Mbps），只是**没有一条能互通的快路**。

**能用的路：把镜像放到"双方都快的第三方"再让家里拉。** 实测可用 = `filebin.net`：

| 环节 | 实测 |
|---|---|
| 办公室上传 1.4 GB | **11.4 MB/s**（131 s） |
| 家里 24 分片并发下载 | **~11 MB/s**（约 2 min） |
| 传完 md5 | `e2989b9aa64659cae1ba8b73b31db86f` **一致** ✅ |

```bash
# ① 编译机上传（新 bin 名，避免撞旧文件）
curl -sS -X POST -H 'filename: update.img' -T update.img \
     https://filebin.net/<BIN>/update.img

# ② 板子那台机器：分片并发拉（脚本已入仓 scripts/fetch_image_parts.sh）
URL='https://filebin.net/<BIN>/update.img' N=24 PAR=24 bash scripts/fetch_image_parts.sh

# ③ 必须验 md5，不一致不许烧
md5sum update.img     # 必须 == build/MD5SUMS.txt 里的值
```

**坑（踩过，写死在这）**：

1. **filebin 单个文件有"请求次数上限"**，超了返回 `403 The file has been requested too many times.`
   （办公室侧访问也一样 403 ⇒ 是**按文件**算的，不是按 IP）。
   64 路并发 × 无限重试会在 25% 处把额度打光，文件直接废，只能**重新上传换新 bin**。
   对策：**分片数 = 请求数**，N 控制在 **24~32**（一次跑完），不要用 96 分片 + 反复重试。
2. **限流时返回的 429 页面是 HTML**，如果脚本"无脑 `curl >> 分片`"，会把错误页写进分片 ——
   最后**文件大小完全正确、md5 全错**（2026-11-20 真实发生：1,499,941,450 字节一分不差，md5 `e54d5e3e...` ≠ `e2989b9a...`；96 个分片逐块比对**全部被污染**）。
   必须只接受 `HTTP 206/200` **且** 实际字节数 ≤ 该段期望长度，否则丢弃重试。
3. **续传可跨 bin 继续**：分片按"文件偏移"切，与 URL 无关 ⇒ 换新 bin 后直接重跑脚本，已下好的段不用重下。
   唯一前提是**内容相同**（同一个 md5 的镜像）。
4. 家里机器**磁盘只剩 29 G**，1.4 GB 镜像 + 5.3 GB 解包需要提前看 `df -h`。

**烧录侧注意（远程时最容易翻车的一步）**：

- 家里电脑一重启 / 板子 USB 一动，板子就可能**从 Maskrom 掉出去**，要重新插拔 USB 让它回 Maskrom。
- `upgrade_tool ul <loader>` 失败过一次后，USB 会卡成
  `usb 3-2: can't set config #1, error -32` + `device descriptor read/64, error -110`，
  此时 `rkdeveloptool db` 报 `Creating Comm Object failed!`、`upgrade_tool ul` 报 `Test Device Fail`，
  **USBDEVFS_RESET / 端口 unbind-bind 都救不回来**，只能**物理断电重插**。
  ⇒ 见到这两个错误码，别浪费时间去软件复位。

---

### 6.4 D：板子已经能起来 → 只改 boot 分区用 `adb` + `dd`（最快，免 MASKROM、免断电）

改 DTS / 内核参数只需要重刷 `boot.img`（DTB 和 `resource.img` 都打在 boot.img 里，见坑 #18）。
板子只要能 adb（哪怕系统在崩循环，只要 `adbd` 活着）就能用这条路：

> 🔴 **要刷的是 `rockdev/Image-rk3528_m28k/boot.img`，不是 `kernel-5.10/boot.img`**
> （2026-11-20 踩过：`build.sh -K` 会先后产出两份，`kernel-5.10/boot.img` = 34,445,312 B 是**中间件**，
> 只有内核+DTB；`rockdev` 那份 = 36,034,560 B 才是 BSP 打完 ramdisk/resource 的**可烧镜像**。
> 判据：`strings rockdev/.../boot.img | grep wlan-platdata` 有命中、且时间戳晚于 `resource.img`。）

```bash
adb connect 192.168.31.15:5555          # 板子的 DHCP 地址；家里电脑直接连，别绕 tailscale 隧道
adb root                                 # userdebug 才有；返回 "restarting adbd as root"
adb push rockdev/Image-rk3528_m28k/boot.img /data/local/tmp/boot.img
adb shell 'md5sum /data/local/tmp/boot.img'                      # 先对一次 md5
adb shell 'dd if=/data/local/tmp/boot.img of=/dev/block/by-name/boot bs=1M; sync'
adb shell 'dd if=/dev/block/by-name/boot bs=1024 count=35062 2>/dev/null | md5sum'
# ↑ 必须等于 boot.img 的 md5（35903488 B = 35062 KiB，多读会把空白也算进去）
adb reboot
```

**三个坑（2026-11-20 实测）**：

1. **别用 `su 0 sh -c 'dd ...'`**：会打印 `0+0 records out / 0 bytes copied`（su 域写块设备失败，且 stderr 被 `tail` 吞掉），看起来像成功。**必须用 `adb root` 后的 shell 直接写。**
2. **`adb push` 走 tailscale 隧道只有 ~0.1 MB/s**（34 MB 花 571 s）；家里电脑本身有 `adb`，直接 `adb connect 192.168.31.15:5555` 是 1.5 ms 的真局域网，快几十倍。
3. `boot` 分区容量 40 MB（`parameter.txt` 里 `0x00014000@0x0000c800`），镜像 34.24 MB，放得下；**别写错分区**（`boot` = `/dev/block/by-name/boot` = `mmcblk0p7`）。

---

## 7. 开机后冒烟检查（证明固件是活的）

```bash
adb wait-for-device
adb shell getprop sys.boot_completed            # 必须 1
adb shell getprop ro.build.version.release      # 13
adb shell getprop ro.product.model              # MangoPi M28K
adb shell getprop init.svc.zygote               # running
adb shell getprop init.svc.surfaceflinger       # running（restarting = 显示链路没起来，见坑 #18）
adb shell ls /dev/dri                           # card0 renderD128  （没有 = DRM 没注册）
adb shell cat /sys/class/drm/card0-HDMI-A-1/status   # connected / disconnected（没插屏就是 disconnected）
adb shell wm size                               # 1920x1080
adb shell dumpsys window | grep mCurrentFocus   # com.rockchips.android.leanbacklauncher/.MainActivity
adb shell ip -4 a s eth0                        # 有 192.168.31.x（DHCP）
adb shell dumpsys connectivity | grep -i ethernet  # EthernetNetworkFactory + CONNECTED + VALIDATED
adb shell ping -c1 -W2 223.5.5.5 | tail -2      # 0% packet loss = 能上外网
adb shell ip link show wlan0                    # 存在（AIC8800；2026-11-21 已修，见坑 #20/#24/#25）
adb shell ls /dev/lirc*                         # /dev/lirc0（红外；2026-11-20 已修，见坑 #21）
```

**最硬的"界面真的画出来了"证据 = 截屏 + 解码看颜色块**（不是看有没有报错）：

```bash
adb exec-out screencap -p > captures/$(date +%Y%m%d-%H%M)-m28k-android13-launcher.png
# 2026-11-20 实测: 1920x1080 RGBA, 采样 3240 点有 43 种颜色块、平均亮度 76
# 纯黑屏 / 卡死只会 1 种颜色块 ⇒ 这条能一眼区分"看着像起来了"和"真的渲染了"
```

HDMI：接显示器应能看到 Android TV 启动器（BSP 的 `route_hdmi` 已 okay）；本次验收时**没接屏**，
`status=disconnected`，靠截屏 + `mCurrentFocus` 证明渲染链路是通的。

**没有 HDMI 显示器怎么看/怎么点** → 见 [`REMOTE_DISPLAY.md`](REMOTE_DISPLAY.md)（ws-scrcpy 浏览器方案，
家里 VM 已常驻服务；同网段电脑也可直接 `adb connect <板IP>:5555 && scrcpy`）。

---

## 8. 坑（按踩到的顺序，边踩边补）

| # | 现象 | 根因 | 修法 |
|---|---|---|---|
| 1 | `repo init -m Android13.xml` 之后 `repo sync` 报 `couldn't find remote ref refs/tags/android-13.0-mid-rkr6` | `Android13.xml` 引用的是 Rockchip 内部 tag，公开镜像里**没有 tag**，只有 `master` | 改用 `-m radxa.xml`（1170 project 全 `master`） |
| 2 | `lunch` 列表里没有 `rk3528_m28k` | 板级叠加层没铺 / `AndroidProducts.mk` 没更新 | 先 `install_board.sh --push`，再 `source build/envsetup.sh && lunch` |
| 3 | 编译报没有 `rk3528-mangopi-m28k-android.dtb` 目标 | 只放了 dts 没往内核 `Makefile` 登记 | 跑 `install_board.sh`（它幂等补 Makefile） |
| 4 | `rock2a.config` 找不到 | Radxa 的 `rk3528_rock_2a/BoardConfig.mk` 引用了 `rock2a.config`，但**这个文件在公开镜像里不存在**（dev repo 比 kernel repo 新） | 我们的 `rk3528_m28k` 改用自带的 `m28k.config`，不依赖它 |
| 4b | 改了板级 `PRODUCT_KERNEL_CONFIG` 但不生效？ | Android 构建里 **board config 在 product config 之后 include**（`build/make/core/envsetup.mk:354` product_config → `:371` board_config）⇒ 板级 `:=` 会覆盖 `device/rockchip/common/modules/kernel_config.mk` 里的 `:=`；`build.sh` 的 `get_build_var` 两侧都看得到 | 本项目的 `m28k.config` 就靠这个机制生效；验证命令：`source build/envsetup.sh && get_build_var PRODUCT_KERNEL_CONFIG` 应含 `m28k.config` |
| 5 | 编译中途 OOM / 机器卡死 | `-J` 开太大 | 16G 用 `-J6`；8G 用 `-J4`；或加 swap |
| 6 | `repo sync` 中途报错 | 网络抖动（gitlab.com 在境外） | 直接重跑同一条命令；不要删 `.repo` |
| 7 | WiFi 没起来 / 没有 `wlan0` | 上游 `external/wifi_driver/Makefile` 把 aic8800 那行**注释掉了** | `install_board.sh` 会自动取消注释；`--check` 会报 `MISS wifi_driver/Makefile 未启用 aic8800` |
| 8 | 固件里没有 AIC8800 的 firmware | `vendor/rockchip/common/wifi/firmware/` 里的 `*8800d80*` 会整个目录拷进 `/vendor/etc/firmware` | 不用动；缺文件才是问题 |
| 9 | 串口全是乱码 | 这块板控制台是 **1500000** 8N1，不是 115200 | `-b 1500000`（u-boot defconfig 里 `CONFIG_BAUDRATE=1500000`） |
| 10 | 编译产物占满盘 | `out/` 约 100 G | `make installclean`；不要提交任何 `out/` 内容 |
| 11 | **U-Boot 编译报** `arch/arm/mach-rockchip/boot_mode.c:36:3: error: label 'out' used but not defined` / `no return statement` / `data definition has no type`，末尾 `Build uboot failed!` | 上游 u-boot 里 `#ifdef CONFIG_RADXA` 的块**在符号未定义时括号不平衡**（`boot_mode.c` 多一个 `}`，`else if` 链断裂）。该符号只有 3 个文件用（`boot_mode.c` / `boot_mode.h` / `android_bootloader.c`），定义在 `arch/arm/mach-rockchip/Kconfig:400` 且仅 `ROCKCHIP_RK3528` 下可见 ⇒ **BSP 的 `rk3528_defconfig` 本来就带 `CONFIG_RADXA=y`**，派生板级 defconfig 时**绝不能删** | 板级 defconfig 里保留/加回 `CONFIG_RADXA=y`（本仓 `src/u-boot/configs/mangopi-m28k_defconfig` 第 15 行）；验证：`u-boot/.config` 里能看到 `CONFIG_RADXA=y` |
| 12 | `repo sync` 报 `error: 58550 bytes of body are still expected` | gitlab.com 拉大对象时断流（境外网络） | 重跑同一条 `repo sync` 即可续传，**不要删 `.repo`**（`scripts/sync.sh` 已内置 5 次重试） |
| 13 | 内核一开始就报 `clang.real: exec error: exec format error`（`scripts/basic/fixdep` 失败），或 `javac`/`java` 起不来 | **`repo sync` 不处理 Git LFS**：`prebuilts/clang/.../clang-14`、`prebuilts/jdk/*/lib/modules`、`prebuilts/rust/.../librustc_driver-*.so` 这些走 LFS 的宿主工具只落了 **134 字节的指针文本**（`version https://git-lfs.github.com/spec/v1`） | 跑 `WS=<源码树> bash scripts/lfs_pull.sh`（`sync.sh` 现在会自动调用）。验证：`ls -l prebuilts/clang/host/linux-x86/clang-r450784d/bin/clang-14` 应是 **136 MB**，`prebuilts/jdk/jdk11/linux-x86/bin/java -version` 能出版本号。全树共 175 个指针，本板只需 8 个（darwin/windows/emulator/robolectric 的不用拉） |

| 14 | `soong_build` 分析阶段跑 1 小时只推进 6 分钟 CPU（`rchar +0`、`read_bytes` 全是 swap-in、`wchan=futex_wait_queue`） | **本机 12 G 内存 < soong 分析 Android 13 全树需要的 ~14 G 常驻**，必然换页；而 16 G swapfile 又和源码树同在 `/dev/sdb`（实测顺序读 **28.5 MB/s**，`/dev/sda` 是 176 MB/s）⇒ 每次缺页都在慢盘上随机读，实质冻结 | ① swap 全放 sda：`/swapfile2`(8G, pri=100) + `/swapfile3`(8G, pri=90)，`/etc/fstab` 里停用 sdb 上的 `.swapfile` ② 加 **zram 12 G**（`sudo bash scripts/zram_swap.sh 12G`，开机由 `zram-swap.service` 自动建，pri=1000，压缩算法 zstd）⇒ 缺页变成"解压内存页"而不是"等虚拟磁盘" ③ 根治：VM 内存给到 **32 G** ④ 事故后若 `AnonPages` 出现无主大块（`ps` RSS 合计远小于它），只能重启回收

| 15 | 编译报某个 .c 里有**乱码/语法错**（例 `cmd/source.c:199: stray '\327'`、`U_BOOT_CwD(`），但 `git status` 说没改、`git checkout -f` 也不管用 | ① 该文件在"内存耗尽/强杀/重启"事故中被写坏 ② `git checkout -f -- <file>` 会因 **stat 缓存**认为文件没变而**跳过写入**，等于没修 | 修法（必须两步）: `rm -f <file> && git checkout -- <file>`，然后用 `git cat-file -p HEAD:<path> \| md5sum` 与磁盘 `md5sum <file>` 对比确认；对象库本身一般没问题（`git cat-file` 取出来是对的） |

| 16 | 编译途中**全部 SSH 会话同时断**，日志显示 `user@1000.service: Main process exited, code=killed, status=9/KILL`，紧接着 soong/ninja 全被 systemd 收尸；但内核 **0 条 OOM**、`systemd-oomd` 未安装、也没有任何 `sudo` 动作 | **uid 级 SIGKILL**，不是内存：同 uid 的某个进程向 `systemd --user` 发 9 号信号，用户管理器一死，session/sshd 全部连坐。典型来源是 `::kill(-1, SIGKILL)`（对未启动成功的 `QProcess` 调 `kill()`，进程号 `-1` 被内核当广播）或按整条命令行宽匹配的清理写法 | ① 编译链做成 systemd 用户单元 + `linger`，被杀后自动重拉（本次 14 秒后自己恢复）② 跑任何会清理进程的程序前先审计源码里的 `pkill`/`killall`/`.kill(`；`kill()` 前必须 `processId() > 0` |
| 17 | 明明写了 §27 的拦截 hook，还是被宽匹配杀进程打断 | **拦截层拦不住所有路径**：CodeBuddy 的 `PreToolUse` hook 只拦它自己的工具调用，拦不到 OpenCode/其它 CLI、拦不到脚本内部写死的清理命令、拦不到 `python -c os.system()` 这类间接调用 | 三层一起上：① `.opencode/plugins/ssh-guard/index.js`（OpenCode 侧 `shell.create.before` 改写命令 + `tool.execute.before` 拦代码文件）② `.codebuddy/hooks/deny_ssh_danger.py` ③ **内核 auditd**（`/etc/audit/rules.d/60-ssh-guard.rules` 记录 `kill(a1=9)` 与 `rt_sigqueueinfo`）—— 前两层是预防，auditd 是**事后定责的唯一手段**；`bash verify.sh` 的 `7m` 段断言三者都在位 |
| 18 | 烧完重启后**串口只出到 1.38 s 就彻底没输出**（连 u-boot 横幅之后的内核日志都断在 `ff9f0000.serial: ttyS0 at MMIO`），像板子死了 | Rockchip 默认 cmdline 是 `console=ttyFIQ0`（FIQ debugger 接管控制台），前 1.4 s 有输出是因为 `earlycon=uart8250,mmio32,0xff9f0000` 直接挂 UART；8250 驱动一注册，控制台就切给 `ttyFIQ0`。**这块板这个 UART 的内核注册名是 `ttyS0`**（不是常见的 ttyS2），所以 `ttyFIQ0` 根本不在这个口上 | 板级 dts 的 `&chosen` 覆盖 `bootargs` 为 `console=ttyS0,1500000 loglevel=7 ...`，并把 `device/rockchip/common/modules/make_boot.mk` 里 `BOARD_KERNEL_CMDLINE` / `ROCKCHIP_ANDROID_BOOT_CMDLINE` 的 `ttyFIQ0` 一并改掉；**两个文件已入仓 `src/`**。验证：dtb 反编译后 `console=ttyS0,1500000` 命中 2 次、`ttyFIQ0` 0 次 |
| 19 | 串口能进系统了，但**永远没有画面**：`/dev/dri` 不存在、`/sys/class/drm` 只有 `version`、HWC 报 `Failed to open drm rockchip devices Unknown error -2` → `Failed to initialize any displays`，`init.svc.surfaceflinger=restarting`，zygote/system_server 跟着无限重启 | **`display_subsystem` 在 DTB 里是 `disabled`**。`rk3528.dtsi:361` 定义它默认 disabled，`rk3528-android.dtsi:68` 只补了 `memory-region` / `route`，**没写 `status = "okay"`**；板级 dts 只打开了 `hdmi`/`hdmiphy`/`vop`。组件都 ready 但 component master 不 probe ⇒ 不注册 DRM ⇒ 没有 `/dev/dri` ⇒ HWC 必崩 | 板级 dts 追加 `&display_subsystem { status = "okay"; };`（已入仓 `src/`）。验证：串口出现 `rockchip-drm display-subsystem: bound ff840000.vop` / `dwhdmi-rockchip ff8d0000.hdmi: Detected HDMI TX controller v2.11a` / `[drm] Initialized rockchip 3.0.0 ... minor 0`，`/dev/dri` 出现 `card0` + `renderD128`，`sys.boot_completed=1` |
| 20 | `wlan0` 根本不存在；手工 `insmod /vendor/lib/modules/aic8800_bsp.ko` 报 `aicbsp_dummy_sdmmc: probe of mmc2:390b:1/2 failed with error -110`（或过了这关又报 `firmware path = /vendor/etc/firmware/aicsdio/fw_patch_table_8800d80_u02.bin ... file failed to open` → `aicbt_patch_table_alloc fail`） | **两层原因，缺一不可**：① 上游 `device/rockchip/common/wifi_bt_common.mk` 把 `include hardware/aic/device-aic.mk` **注释掉了** ⇒ `hardware/aic/firmware/aicsdio/*` 的 13 个固件**没被拷进 vendor 镜像**，`/vendor/etc/firmware/aicsdio/` 目录都不存在，芯片固件 upload 必失败；② HAL 的芯片 ID 表（`frameworks/opt/net/wifi/libwifi_hal/rk_wifi_ctrl.cpp` 的 `supported_wifi_devices`）只有 `5449:0145` / `a69c:8d81` / `a69c:8d80`，而 **M28K 的 AIC8800D80 SDIO 功能2 是 `c8a1:0182`**（`aicbsp_sdio_probe:2 vid:0xC8A1 did:0x0182`）⇒ HAL 认不出就不 insmod，wlan0 永不出现。另外 `-110` 还有**时机**因素：开机很久以后再 insmod，SDIO 功能会 CMD52 超时；`echo <mmc-host> > .../dwmmc_rockchip/{unbind,bind}` 重新枚举后立刻 insmod 就正常 | 修法（两处都已入仓 `src/`，`install_board.sh --check` 一致）: ① `src/device/rockchip/common/wifi_bt_common.mk` 打开 `include hardware/aic/device-aic.mk`（只拷固件 + wpa_supplicant overlay）；② `src/frameworks/opt/net/wifi/libwifi_hal/rk_wifi_ctrl.cpp` 表里加 `{"AIC8800","c8a1:0182"}`。**验证捷径（不用先重编 vendor）**：把 `hardware/aic/firmware/aicsdio/aic8800D80/*` 推到 `/data/local/tmp/aicsdio`，重新枚举 SDIO 后 `insmod aic8800_bsp.ko aic_fw_path=/data/local/tmp/aicsdio` → `insmod aic8800_fdrv.ko` → `ip link` 出现 `wlan0`，`svc wifi enable` + `cmd wifi start-scan` 能扫到 AP |
| 21 | 红外没反应，`/dev/lirc*` 不存在；`/proc/bus/input/devices` 里 **有** `N: Name="gpio_ir_recv"` `H: Handlers=event1`，`/sys/class/rc/rc0` 也在，但 `protocols` 是**空的** | 驱动其实**早就绑上了**，缺的是**解码器**：`CONFIG_RC_CORE=y` / `CONFIG_RC_DEVICES=y` / `CONFIG_IR_GPIO_CIR=y` 只让驱动拿到原始脉宽；`CONFIG_RC_DECODERS`、`IR_NEC_DECODER`、`IR_RC5_DECODER`、`IR_RC6_DECODER`、`IR_JVC_DECODER`、`IR_SONY_DECODER`、`IR_SANYO_DECODER`、`IR_SHARP_DECODER`、`IR_MCE_KBD_DECODER`、`IR_XMP_DECODER`、`IR_IMON_DECODER`、`IR_RCMM_DECODER`、`CONFIG_LIRC` 全没开 ⇒ 收得到波形也解不出键 | 修法: `src/kernel-5.10/arch/arm64/configs/m28k.config` 里补上面这些 `=y`（已入仓）→ 重编内核刷 boot → 应出现 `/dev/lirc0`，`cat /sys/class/rc/rc0/protocols` 有 `nec rc-5 rc-6 ...`，`mode2`（lirc）能看原始脉宽 |
| 22 | `dumpsys ethernet` 报 `Can't find service: ethernet`，`frameworks/opt/net/ethernet` 目录是空的，于是误判"这套 BSP 不支持以太网" | **Android 13 把以太网并进了 `ConnectivityService`**（`EthernetNetworkFactory` / `EthernetTracker` 在 `packages/modules/Connectivity`），**没有独立的 `ethernet` 系统服务**，那个空目录是上游重构后留下的壳。系统正常启动后 eth0 自己 DHCP、VALIDATED | 不用修。判断以太网好没好，看 `dumpsys connectivity \| grep -i ethernet`（应有 `EthernetNetworkFactory` + `NetworkInfo{... CONNECTED ...}` + `Capabilities: ... INTERNET ... VALIDATED`）和 `ip -4 a s eth0`，**不要**看 `dumpsys ethernet` |
| 23 | 为了调试手动给 eth0 加静态 IP，删掉之后 **adb 立刻 `device offline`** | 当时 adb 是通过 `ssh -L 15555:<静态IP>:5555` 隧道连的，IP 一删隧道目标就没了；不是板子掉了 | 重连 DHCP 地址即可（`adb connect 127.0.0.1:15556` 重新映射到新 IP）。**教训**：调试完把临时静态 IP 删干净（`ip addr del` / `ip rule del`），别留在板子上 |
| 24 | `wlan0` 还是没有；`dmesg` 里反复出现 `aic8800_fdrv: Unknown symbol aicbsp_set_subsys (err -2)` / `aicbsp_get_feature` / `aicwf_prealloc_txq_alloc` / `get_fw_path`，`lsmod` 里**只有 `aic8800_fdrv`、没有 `aic8800_bsp`** | **上游 `frameworks/opt/net/wifi/libwifi_hal/wifi_hal_common.cpp` 的 AIC "预加载依赖模块" 写成了 `aic8800_fdrv.ko`（自己）**，本意是 `aic8800_bsp.ko`。于是 `wifi_load_driver()` 里 `strstr(wifi_ko_path, AIC8800_DRIVER_MODULE_NAME)` 命中后 insmod 的还是 fdrv，`aic8800_bsp` 永远没人加载 ⇒ fdrv 展开时找不到 bsp 导出的符号。对照 BCM(`dhd_static_buf.ko`) / MVL(`mlan.ko`) 两条同结构分支，AIC 这里显然该是 bsp（bsp 负责 SDIO 上电 + 下载固件，fdrv 负责网络接口） | 改 `src/frameworks/opt/net/wifi/libwifi_hal/wifi_hal_common.cpp` 第 39 行 `AIC8800_DRIVER_MODULE_PATH` 为 `WIFI_MODULE_PATH"aic8800_bsp.ko"`（已入仓 `src/`，`install_board.sh` 会自动铺）。验证：`strings out/.../vendor/lib64/libwifi-hal.so \| grep aic8800_` 只剩 `/vendor/lib/modules/aic8800_bsp.ko` 一条；上板后 `lsmod` 应同时有 `aic8800_bsp`（被 fdrv 依赖，`Used by 1`）|
| 25 | bsp 起来了、fdrv 也 insmod 了，但 `dmesg` 报 `aicwf_sdio mmc2:390b:1: Error applying setting, reverse things back` + `aicwf_sdio: probe of mmc2:390b:1 failed with error -22`，`wlan0` 仍不出现 | 板级 DTS 的 `&sdio0 { sdio_wifi@1 { ... } }` 子节点又写了一遍 `pinctrl-names/pinctrl-0 = <&wifi_host_wake>`。mmc core 会把该子节点挂到 sdio func 设备上（`sdio_set_of_node() → mmc_of_find_child_device()`），于是 driver core 的 `pinctrl_bind_pins()` 在 func probe 前**对同一根 GPIO1_A7 二次申请** ⇒ `pinctrl_select_state` 失败 -22 ⇒ probe 直接失败。这根 pin 本来就该由 `wireless-wlan`（rfkill-wlan 驱动）负责 | 板级 dts 里 `sdio_wifi@1` **删掉 `pinctrl-names` / `pinctrl-0`**，只留 `reg` + `interrupt-parent/interrupts/interrupt-names`（host-wake 中断仍生效，实测 `WIFI,host_wake_irq = 39`）。改完必须重编内核 + 刷 boot（DTB 在 boot.img 里）。验证：`dmesg \| grep -E "Error applying\|probe of mmc2"` 无输出，`ip -o link` 出现 `wlan0`（MAC `f4:20:15:67:83:55`），`cmd wifi start-scan` + `list-scan-results` 能扫到 AP |
| 26 | 蓝牙 UART `tx` 一直涨、`rx` 恒 0（芯片从不回包），怎么发 HCI 都没反应 | 芯片 BT 串口参数由 **SDIO 侧 `aic8800_bsp.ko` 的 `aicbt_patch_table_load()`** 写入：实测 `bt uart_baud:1500000` / `bt uart_flowctrl:1`，即 **H4 明文 @1500000 8N1**；而上游 libbt 的 `userial_H4_cfg` 写死 **115200**，`aicbt.conf` 默认还是 `BtDeviceNode=/dev/ttyS1:H5`（H5 是 3 线软流控）⇒ 波特率 + 协议都不对 | 改 `src/hardware/aic/aicbt/code/libbt-vendor/src/bt_vendor_aic.c`：`userial_H4_cfg` 波特率 `115200 → USERIAL_BAUD_1_5M`；`src/hardware/aic/aicbt/vendor/etc/bluetooth/aicbt.conf`：`BtDeviceNode=/dev/ttyS2:H4`。验证：`/proc/tty/driver/serial` 第 2 口 `rx` 从 0 变持续增长；logcat 出现 `lmp_subversion = 0xb hci_version = 0xd hci_revision = 0xb` + `Firmware configured in 0.002s`，`aicbt_transtype 33`(0x21=UART\|H4) |
| 27 | 蓝牙进程反复 `SIGABRT`：logcat `check_match_state ... chip_type:0x1f` → `get_patch_entry return(patch_name:none_fw config_name:none_config)` → `get patch entry error` → `vendor lib fwcfg aborted!!!` → `assertion 'status == HidlStatus::SUCCESS' failed` | `hardware_uart.c` 内置 patch 表里**没有 AIC8800D80 条目**（只剩 sentinel 哨兵项），而本板 BT 固件/patch 已经由 **SDIO 侧 bsp 打完**，UART 侧本来就不需要再下一次 ⇒ 上游把"查不到条目"当致命错误，HAL 拿到 fwcfg=1 就 abort | 改 `src/hardware/aic/aicbt/code/libbt-vendor/src/hardware_uart.c`：无匹配条目时打印 `no matched patch entry, BT fw already loaded by SDIO bsp, skip UART fw download` 并直接 `fwcfg_cb(BT_VND_OP_RESULT_SUCCESS)`（已入仓）。验证：`dumpsys bluetooth_manager` = `enabled: true / state: ON / address: F4:20:15:67:83:56 / name: MangoPi M28K` |
| 28 | 蓝牙 ON 了却崩在 `assertion 'instance != started_modules_.end()' failed - Request for module not started up, maybe not in Start(ModuleList)?` | 排查期把 DeviceConfig `bluetooth/INIT_btaa_hci` 置成 `false`，导致 GD 栈**没有注册** `ActivityAttribution` 模块，而 Java 侧照旧回调 `NotifyActivityAttributionInfo` ⇒ `ModuleRegistry::GetInstance` 断言崩 | `adb shell device_config delete bluetooth INIT_btaa_hci`（恢复默认 true）→ 重启 `vendor.bluetooth-1-0` → `cmd bluetooth_manager enable`。**教训**：`INIT_*` 只决定模块是否进 `Start(ModuleList)`，关掉对应模块就别再调用它的接口 |
| 29 | 用 `cp -a <备份> <原文件>` 回滚源码后再 `m <模块>`，**产物 md5 一点没变**，刷上板行为还是旧逻辑，白折腾一轮 | `cp -a` 保留备份文件的**旧 mtime**（例 11-19），比上次编出的 jar 还早 ⇒ ninja 按 mtime 判定"没变"，**不重编**（`m` 输出的任务列表里根本看不到该模块的 javac/dexpreopt 任务） | 回滚后必须 `touch <改过的源文件>` 再编；**判定是否真重编**：① `ls -l --time-style=full-iso` 看产物时间是否刷新 ② `md5sum` 与上一版对比 ③ 编译输出里出现该模块的 `service-xxx` 任务行。本次实证：回滚前 `33652019…`，`touch`+重编后 `5177cfc5…`（正好等于板上原始 AOSP jar，交叉验证回滚干净） |
| 30 | `cmd wifi connect-network ...` 返回 `Connection initiated`，日志确实 `Associated` + `CTRL-EVENT-CONNECTED` + DHCP 拿到 IP，**5 秒后 Wi-Fi 又被断开**（`ConnectivityService: handleLingerComplete for [NN WIFI]` → `[NN WIFI] disconnected, was satisfying 8` → `DEAUTH_LEAVING`） | 三道**独立**的坎，裸 AOSP + 无 GMS 环境全中: ① **没有任何系统 App 发 generic WiFi `NetworkRequest`**（73 个包、无 GMS）⇒ `ClientModeImpl` 收到 `CMD_START_CONNECT` 时 `hasConnectionRequests()==false` 直接 `bailing`；② `WifiConnectivityManager` 的 auto-join 因 `mAutoJoinEnabled=false` + `mTrustedConnectionAllowed=false` 常关；③ 即使连上了，`ConnectivityService.unneeded()` 认为"没有任何请求需要这个网络"⇒ linger 5 s 后销毁 | 三处都要改（都已入仓 `src/`）: ① `ClientModeImpl` 的 `CMD_START_CONNECT` 无请求时打印 `allowing connection` 并继续；② `WifiConnectivityManager` 的 `mAutoJoinEnabled` / `mTrustedConnectionAllowed` 初始化为 `true`；③ `WifiScoreReport.getScoreBuilder()` 对 `ROLE_CLIENT_PRIMARY` 一律 `KEEP_CONNECTED_FOR_HANDOVER`。**反例（别走）**：把 `NetworkRanker.PREFERRED_TRANSPORTS_ORDER` 改成 WIFI 优先 —— 能保住 WiFi，但会反过来把以太网拆掉（eth0 掉 IP），调试链路变脆；`KEEP_CONNECTED` 只作用于 `unneeded()`，不动排序，才是正解 |

---

## 9. M28K 硬件 ↔ DTS 对照（换板时按这张表改）

| 硬件 | M28K 接法 | DTS 节点 |
|---|---|---|
| eMMC | 8-bit, HS400 | `&sdhci`（`mmc0`） |
| TF 卡 | 4-bit, UHS-SDR104 | `&sdmmc`（`mmc1`），`vcc3v3_sd` / `vccio_sd` |
| WiFi AIC8800 | **SDIO0**，复位 GPIO1_A6，唤醒 GPIO1_A7 | `&sdio0` + `sdio_wifi@1` + `sdio_pwrseq` |
| BT（同一颗 AIC8800） | UART2（m1 mux）+ BT 使能脚 | `&uart2`、`bt_enable_h` |
| 千兆网 #1 | GMAC1 RGMII + RTL8211F | `&gmac1` + `&mdio1` |
| 千兆网 #2 | PCIe2x1 + RTL8111 | `&pcie2x1` + `rtl8111` |
| HDMI | HDMI TX + HDMI PHY | `&hdmi` / `&hdmiphy` / `&hdmi_in_vp0` |
| USB | **只有 USB2**（OTG 口做 host） | `&usbdrd30`（`dr_mode="host"`） |
| 电源 | vdd_arm / vdd_logic 由 **PWM1 / PWM2** 调压 | `vdd_arm` / `vdd_logic`（`pwm-regulator`） |
| 红外 / LED | GPIO4_C6 / GPIO4_B5,C0,B7 | `ir-receiver` / `leds` |

---

## 10. 验收 DoD（做完这些才算"同步 + 编译成功"）

1. `install_board.sh --check` → `OK`
2. `./build.sh -A -u -J6` → 退出码 0，出 `rockdev/Image-rk3528_m28k/update.img`
3. `md5sum update.img` 已登记（`build/MD5SUMS.txt`）
4. 烧录 → `Upgrade firmware ok.`
5. 第 7 节冒烟全过（`sys.boot_completed=1`、model=M28K、HDMI 有桌面、eth0 在）
6. `docs/WORKLOG.md` / `docs/PROGRESS.md` 已更新

**2026-11-20 实际达标情况**：

| # | 项 | 状态 | 证据 |
|---|---|---|---|
| 1 | `install_board.sh --check` | ✅ | 比对 5 文件 0 不一致 |
| 2 | 全量编译 | ✅ | `[100% 144010/144010]` / `Build android ok!` / 退出码 0 |
| 3 | md5 登记 | ✅ | `build/MD5SUMS.txt`（update.img `e2989b9a…`） |
| 4 | 烧录 | ✅ | `Download Firmware Success` + `Upgrade firmware ok.` |
| 5 | 冒烟 | ✅ 部分 | `sys.boot_completed=1` / model=M28K / 截屏 43 色块（TV 启动器）/ eth0 DHCP `192.168.31.15` + 外网通；**HDMI 未接屏（`disconnected`，靠截屏证明渲染链路）**；`wlan0`（2026-11-21 修好，能扫 AP）、`/dev/lirc0` + 13 个解码协议（2026-11-20 修好） |
| 6 | 文档 | ✅ | `docs/PROGRESS.md` 2026-11-20 条目 + `docs/WORKLOG.md` 流水 |
