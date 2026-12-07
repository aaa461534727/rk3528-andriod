# Android/rk3528_android/docs/SESSION_HANDOFF.md — 交接卡 (上个 AI 停在哪)

> **用途**: 换 AI / 换电脑 / 隔几天回来 / 死机重启后, **先读这一页**(1 分钟) 就知道从哪继续。
> 与 `WORKLOG.md` 的分工: WORKLOG = **逐条流水**(发生过什么); 本文件 = **当前状态快照**(现在在哪、下一步做什么)。
> 保持 1 屏以内 —— 老"下一步"做完了就删。

---

## 1. 现在停在哪

| 项 | 内容 |
|---|---|
| **最后更新** | 2026-11-19 17:20 (UTC) |
| **本轮任务** | 为主人的 RK3528 / MangoPi M28K 编出 **Android 13** 开源镜像 |
| **当前状态** | 🔄 进行中 —— sync ✅ 完成(113 G, `SYNC_EXIT=0`) / 板级叠加层 ✅ / **U-Boot ✅ 编过** / **Kernel + wifi ko ✅ 编过** (`resource.img` 内已含 `MangoPi M28K` DTB) / **Android 主体 (soong) 卡在"12 G 内存不够"被重启打断** |
| **为什么要重启** | `soong_build` 分析需 ~14 G 常驻, 本机 12 G; 且 16 G swapfile 与源码树同在慢盘 `/dev/sdb`(28 MB/s) ⇒ 换页冻结(1 小时只推进 6.5 分钟 CPU)。已把 swap 全迁 sda(176 MB/s) + 加 **12 G zram**(pri=1000), 重启回收泄漏的 8.5 G `AnonPages` |
| **机器** | 本机 `dengbaowen-ubuntu`（8 核 / 12 G + zram 12 G + sda swap 18 G，`-J6`） |

## 2. 下一步 (照做即可)

> 🔁 **已持久化**: `~/.config/systemd/user/rk3528-build.service`（已 enable + `loginctl enable-linger`）
> + `/etc/systemd/system/zram-swap.service`（开机建 12 G zram）。
> ⇒ **重启后无人值守自动开编**，不用登录。终端里手动看: `systemctl --user status rk3528-build`。

1. 重启后先确认环境：
   ```bash
   swapon --show                     # 应有 /dev/zram0 12G pri=1000 + /swapfile2 8G + /swapfile3 8G
   systemctl --user is-active rk3528-build
   ```
2. 盯进度：`tail -f Android/rk3528_android/logs/auto-build-*.log` + `build/logs/*-android13-full.log`
3. 出 `rockdev/Image-rk3528_m28k/update.img` 后：`bash scripts/verify_image.sh`（静态体检）→ 记 md5 → 板子接上烧录（`docs/SYNC_AND_BUILD.md` §6/§7）。
4. 若 soong 还是慢/被 OOM：本机 12 G 是硬瓶颈, 优先建议主人把 VM 内存加到 32 G（`docs/SYNC_AND_BUILD.md` 坑 #14）。

## 3. 关键约束 / 别踩的坑

- 🔴 **串口是 1500000**，不是 115200（u-boot `CONFIG_BAUDRATE=1500000`）。
- 🔴 当前 `/dev/ttyUSB0` 是**海奇 hc16xx 板**，**不要**当 M28K 操作。
- 🔴 `rock2a.config` 在公开镜像里**不存在** → 我们自带 `m28k.config`，别改回 `rock2a.config`。
- 🔴 `external/wifi_driver/Makefile` 的 aic8800 那行上游是**注释掉的** → `install_board.sh` 会自动取消注释，不跑脚本就没有 WiFi ko。
- 🔴 源码树在仓外 `~/linux/rk3528_android/work/radxa-rk3528-android13`（软链别名 `~/linux/rk3576_android`），~110 G + out ~100 G。
- 🔴 在源码树里调通的改动必须 `install_board.sh --pull` 回 `src/`，否则下次 `repo sync` 就丢。
- 🔴 `repo sync` **不处理 Git LFS** → 少了 `scripts/lfs_pull.sh` 就会出现 `clang exec format error`（坑 #13）。
- 🔴 派生 u-boot defconfig **绝不能删 `CONFIG_RADXA=y`**，否则 `boot_mode.c` 括号不平衡（坑 #11）。
- 🔴 **swap 不要放 `/dev/sdb`**（28 MB/s）；已在 `/etc/fstab` 停用，改 sda + zram（坑 #14）。

## 4. 未完成 / 已知问题

| # | 问题 | 影响 | 备注 |
|---|---|---|---|
| 1 | M28K DDR 容量未知 | 影响 `parameter.txt` 分区 / 可用内存 | 板子接上后 `cat /proc/meminfo` 确认 |
| 2 | 板子未接本机 | 无法烧录 / 上板验证 | 主人接线后走 `upgrade_tool` 或 `rkdeveloptool` |
| 3 | **本机内存 12 G < soong 需要 ~14 G** | 分析阶段慢/OOM 风险 | 已加 zram 12 G + sda swap 18 G；根治要把 VM 内存加到 32 G |
| 4 | `CONFIG_IR_GPIO_CIR` 曾失效 | 红外遥控不可用 | 已补 `CONFIG_RC_CORE=y`（`src/.../m28k.config`），重启后那轮编译会自动带上 |

## 5. 证据与入口 (下个 AI 第一站)

- 进度权威: `docs/PROGRESS.md` 顶部 3 条
- 现场流水: `docs/WORKLOG.md` 顶部 20 条
- **主文档: [`docs/SYNC_AND_BUILD.md`](SYNC_AND_BUILD.md)** — 环境→同步→铺板级→编译→烧录→冒烟→坑→DoD
- 烧录: [`docs/FLASH.md`](FLASH.md)（同板 Armbian 实测流程）
- WiFi: [`docs/AIC8800_DRIVER.md`](AIC8800_DRIVER.md)
- 硬件/引脚: [`docs/BOARD.md`](BOARD.md)
