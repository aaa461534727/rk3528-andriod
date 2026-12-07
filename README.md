# rk3528_android — RK3528 (MangoPi M28K) Android 13 镜像

## 快速开始（换机器直接照这三条走）

```bash
git clone https://github.com/aaa461534727/rk3528-andriod.git ~/rk3528-andriod
cd ~/rk3528-andriod
bash scripts/quickstart.sh          # 预检 → repo sync 110G → 补 LFS → 铺板级 → 编译 update.img
```

源码树默认落在 `$HOME/rk3528_android13_ws`（可用 `WS=... JOBS=...` 覆盖）；编译完产物在
`$HOME/rk3528_android13_ws/rockdev/Image-rk3528_m28k/update.img`，烧录见 `docs/FLASH.md`。
**不要删 `.repo`**：`sync` 中断直接重跑 `bash scripts/quickstart.sh` 续传。
需要 zram 内存时：`sudo bash scripts/zram_swap.sh 12G`。

> 把一块 **RK3528 / MangoPi M28K** 单板做成能跑 **Android 13** 的机器：
> 用 Rockchip 公开 BSP（GitLab `rockchip_radxa_android13`）同步源码，做 M28K 板级移植（DTS / device / u-boot / 内核配置），
> 编出 `update.img` 烧进 eMMC。本仓**只放板级叠加层 `src/` + 脚本 + 文档**，源码本体靠 `repo sync` 拉。

## 📇 项目信息卡 (AI 秒查)

> **查本项目信息只信本目录** (`Android/rk3528_android/README.md` + `Android/rk3528_android/docs/`); 顶层 `INDEX.md` 仅是路由表.

| 字段 | 值 |
|------|-----|
| **项目** | `rk3528_android` — RK3528 (MangoPi M28K) Android 13 |
| **一句话** | Rockchip 公开 Android 13 BSP（kernel 5.10.157）+ M28K 板级移植，编 `update.img` 烧 eMMC |
| **SDK 挂载点** | ⏳ 未挂载 (`sdk/`) —— 源码树 ~110 GB，不入仓，用 `scripts/sync.sh` 现场拉 |
| **源码仓库** | ⭐ `https://github.com/aaa461534727/rk3528-andriod.git` (main) —— 独立仓，只含本项目板级 `src/` + 脚本 + 文档；换机器 `git clone` 后按 `scripts/quickstart.sh` 即可复现固件（主仓 `project-framework` 里的是同一份源码的留存） |
| **SDK 位置** | 新机器默认 `$HOME/rk3528_android13_ws`（`scripts/sync.sh` 与所有脚本统一默认值，可用 `WS=`/`SDK=` 覆盖）；本机历史路径 `$HOME/linux/rk3528_android/work/radxa-rk3528-android13` 已清；上游 manifest：`https://gitlab.com/rockchip_radxa_android13/manifests` (`-b default -m radxa.xml`) |
| **参考硬件资料** | 同板 OpenWrt SDK：`bob@10.0.100.224:/home/bob/rid/pangu-owrt`（`target/linux/rockchip/rk3528/`、`feeds/rockchip/bootloader/uboot-rockchip/files/`）—— 板级 DTS / u-boot defconfig / AIC8800 驱动都从这取 |
| **操作机器** | 本机编（8 核 / 11 G + 16 G swap，`-J6`）；板子 USB 直连烧录 |
| **本机地址** | 🔴 板子 IP / 串口 / 网段**因机器而异**: 执行前只信 `python3 bin/machine local rk3528_android`; 本文档里的地址只作历史证据, 换机器别照抄 (§22.8) |
| **分类** | 系统构建 |
| **状态** | `active` — Android 13 在 M28K 上整体跑通: 烧录/开机/TV 启动器/以太网 DHCP+adb 5555/无屏浏览器(ws-scrcpy)看控/红外 13 解码器/板载 AIC8800D80 WiFi (wlan0 上线 + 能扫 AP) 全部实测通过; 下一步只剩整包刷一次做固化 | <!-- gen:rk3528_android:status -->
| **权威来源** | `Android/rk3528_android/README.md` + `Android/rk3528_android/docs/` |
| **主入口** | ⭐ [`docs/SYNC_AND_BUILD.md`](docs/SYNC_AND_BUILD.md) — 环境→同步→铺板级→编译→烧录→冒烟→10 个坑→验收 DoD |
| **编译入口** | `WS=... bash scripts/sync.sh` → `lunch rk3528_m28k-userdebug` → `./build.sh -A -u -J6` |
| **部署/运行** | `update.img` 走 `upgrade_tool uf`（板子能进 loader）；Maskrom 走 `rkdeveloptool db/ef/wl`（见 `docs/FLASH.md`） |
| **服务器 / 板子** | 板 = MangoPi M28K（RK3528，4×A53，eMMC 32 GB，HDMI，双千兆，AIC8800 WiFi6+BT，**只有 USB2**） |
| **互斥** | 与 `rk3528-armbian` 共用同一块 M28K 板（刷了 Android 就没有 Armbian，反之亦然） |
| **最后更新** | 2026-11-21 | <!-- gen:rk3528_android:date -->

## 📌 当前进度 (由 `python3 bin/render` 生成 — **不许手改**)

> 状态只写 `docs/project.json`; 改完跑 `python3 bin/render` → `python3 bin/check` (CONTRACT.md §3).

<!-- BEGIN:gen:rk3528_android -->
| 项 | 内容 |
|------|------|
| **状态** | `active` — Android 13 在 M28K 上整体跑通: 烧录/开机/TV 启动器/以太网 DHCP+adb 5555/无屏浏览器(ws-scrcpy)看控/红外 13 解码器/板载 AIC8800D80 WiFi (wlan0 上线 + 能扫 AP) 全部实测通过; 下一步只剩整包刷一次做固化 |
| **最新里程碑** | · 2026-11-21 — <br>· 2026-11-21 — <br>· 2026-11-21 —  |
| **进行中** | 1) WiFi 修好(2026-11-21): 四层根因全清 — ① wifi_bt_common.mk 打开 device-aic.mk 让 13 个 aicsdio 固件进 vendor ② rk_wifi_ctrl.cpp 补 {"AIC8800","c8a1:0182"} ③ wifi_hal_common.cpp 的 AIC 预加载模块从 aic8800_fdrv.ko 改回 aic8800_bsp.ko ④ 板级 dts 的 sdio_wifi@1 删掉重复的 pinctrl-0(与 wireless-wlan 抢同一根 GPIO1_A7) · 2) WiFi 实测: wlan0 MAC f4:20:15:67:83:55, lsmod aic8800_bsp(Used by 1)+aic8800_fdrv, cmd wifi start-scan 扫到 CMCC-1602/ChinaNet-YRTD/CMCC-ynx3-5G/Lenovo-9E7D 等; 日志 logs/20261121-0028-m28k-ir-wifi-final.log md5 3d7202af… · 3) 红外修好(2026-11-20): m28k.config 补 13 项 RC/LIRC => /dev/lirc0 + protocols 13 个解码器(rc-5 nec rc-6 jvc sony rc-5-sz sanyo sharp mce_kbd xmp imon rc-mm [lirc]) · 4) 无屏看/控界面: 家里 VM 常驻 ws-scrcpy (用户级 systemd + linger) + 新增 board-adb-watch.service 自动发现/保活板子 DHCP 地址 => 浏览器 :8000 出画面并可点 · 5) adb 持久化: setprop persist.adb.tcp.port 5555; 板子 DHCP 地址会漂(.15→.132→.194→.227→.117→.213), 用 scripts/find_board_adb.sh 扫段自动发现, 不再写死 IP · 6) 烧录: upgrade_tool uf update.img 全量成功; 改 DTS/内核只用 adb push + dd 写 /dev/block/by-name/boot(回读 md5 一致) · 7) 启动/显示: sys.boot_completed=1 / zygote+surfaceflinger running / /dev/dri card0+renderD128 / mCurrentFocus=leanbacklauncher.MainActivity / wm size=1920x1080; 截屏 captures/20261121-0029-m28k-android13-wifi-ok.png md5 a442d663… · 8) 网络: eth0 DHCP(当次 192.168.31.213) + ping 223.5.5.5 27.7 ms 0% 丢包; 串口 console=ttyS0,1500000 可用 |
| **待办** | 1) 整包刷一次新 update.img(已传到家里 VM: ~/rk3528-flash/update-new.img 1,503,074,890 B md5 1e0b6de9fdf16a279c45a302ac7ed4a8) 把 WiFi/红外固化进 super/vendor(现在板上是 overlayfs 覆盖层推的, 重启不丢但恢复出厂会丢); 镜像内容已用 grep 验过含 aic8800_bsp.ko/c8a1:0182/aicsdio 固件/wlan-platdata · 2) WiFi 实际连一次 AP(需要主人给 SSID/密码) 并验证上网; 现在只验到能扫描 · 3) 红外要认具体遥控器协议/键值: 需要人拿遥控器按几下, 用 getevent/ir-keytable 记录 · 4) 接一次 HDMI 显示器复验(本次仍无屏, 靠截屏 + ws-scrcpy 证明渲染) · 5) 板子 DHCP 地址漂移: 已用 board-adb-watch 自动发现缓解; 若要固定地址需路由器做 MAC 绑定(板子 MAC ca:28:48:30:88:f4) |
| **阻塞** | 无 |
| **SDK** | 无 |
| **详细进度** | `Android/rk3528_android/docs/PROGRESS.md` · 现场 `Android/rk3528_android/docs/WORKLOG.md` |
| **更新 (UTC)** | 2026-11-21T08:57:03Z |
<!-- END:gen:rk3528_android -->

## 项目日期
- **创建**: 2026-11-19

## 独立性声明

本项目**完全独立**于其他项目, 不依赖 `../<其他项目>/`. 任何文件/依赖都**自包含**.

## 📂 目录职责 (AGENTS.md §24 — 顶层只许这 9 项)

| # | 项 | 本项目放什么 |
|---|---|---|
| 1 | `archive/` | 旧版本 / 改坏的代码 / 旧固件（一次一个目录，归档后只读） |
| 2 | `build/` | 编译日志 `build/logs/<时间>-<目标>-<成功或失败>.log` + `MD5SUMS.txt`（**固件本体不入仓**） |
| 3 | `captures/` | 板子抓的原始数据（截图 / dmesg dump / 抓包），每个文件在 `docs/CAPTURES.md` 登记 md5 + 抓取命令 |
| 4 | `docs/` | `SYNC_AND_BUILD.md`(主手册) / `REMOTE_DISPLAY.md`(无屏看界面) / `PROGRESS.md`(L2) / `WORKLOG.md`(L4) / `BOARD.md` / `FLASH.md` / `CAPTURES.md` |
| 5 | `logs/` | 实测文字证据（串口 / dmesg / 编译摘要） |
| 6 | `README.md` | 本文件 |
| 7 | `scripts/` | `sync.sh`(拉源码+铺板级) / `install_board.sh`(src⇄源码树三模式) / `build.sh` / `check_src_sdk_sync.sh` |
| 8 | `sdk/` | SDK 挂载点（本项目源码树在仓外，见信息卡） |
| 9 | `src/` | **只放我们改过的源码**，路径照抄源码树：`kernel-5.10/` `device/rockchip/rk3528/` `u-boot/` |

## 主入口

- **接手先看**: [`docs/SYNC_AND_BUILD.md`](docs/SYNC_AND_BUILD.md)（唯一操作手册）→ [`docs/SESSION_HANDOFF.md`](docs/SESSION_HANDOFF.md)（断点）→ [`docs/WORKLOG.md`](docs/WORKLOG.md) 最上面 10 条
- **没屏怎么看界面**: [`docs/REMOTE_DISPLAY.md`](docs/REMOTE_DISPLAY.md)（家里 VM 已常驻 ws-scrcpy，浏览器开 `:8000`）
- **版本结论**: Android **13**（公开可用的最高版本），kernel **5.10.157**；`rockchip_android14_*` 全系没有 rk3528
- **源码入口**: `src/README.md` → `src/device/rockchip/rk3528/rk3528_m28k/BoardConfig.mk` / `src/kernel-5.10/.../rk3528-mangopi-m28k-android.dts`
- **烧录**: `docs/FLASH.md`（来自同板 Armbian 项目的实测流程）

## 互斥

- **本机算力 (最主要)**: 全量编译 (Lunch + soong) 需 **8 核 + 约 10 G 常驻内存**; 编译期间别在本机跑第二个重负载构建, 否则 soong 分析会被挤进 swap (实测: 12 G 内存时 soong 曾 1 小时无进展; 15 G 才过)。
- **磁盘 (sdb)**: 源码树 + `out/` 同在一块顺序读 **28 MB/s** 的盘上, 它就是编译瓶颈; 别在这块盘上做大批量拷贝/备份。
- **USB + 串口 (冒烟时才用)**: 烧录要独占一根 USB (loader / Maskrom), 串口固定 **1500000 8N1**; 用前先 `ls /dev/ttyUSB*` 确认没被别的板子占用。
- **网络**: adb 只能走 `adb connect <板子IP>` (板上 USB 仅 USB2 且 `dr_mode="host"`, 不能 `adb reboot loader`)。

## 编译入口

```bash
WS=~/rk3528_android13_ws JOBS=8 bash scripts/sync.sh           # 一次性: 拉 ~110GB + 铺板级
cd $WS && source build/envsetup.sh && lunch rk3528_m28k-userdebug
./build.sh -A -u -J6                                          # 产物 rockdev/Image-rk3528_m28k/update.img
```

## 整理历史

- 2026-11-19: 创建（从 RK3576 Android 14 项目迁出后，改做 RK3528 Android 13）
