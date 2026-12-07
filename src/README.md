# src/ — 只放**我们改过的源码** (板级叠加层索引)

> 规矩出处: 顶层 `AGENTS.md` §23。**本文件是本项目 `src/` 的入口**。
> 本项目性质特殊: 上游是 Rockchip 公开 Android 13 BSP（`repo` 多仓，~110 GB，不入仓），
> 这里只放**板级移植的叠加层**——路径照抄源码树根，用 `scripts/install_board.sh` 铺进去。

## 0. 一句话

- `src/<相对路径>` = 相对**源码树根**的 overlay（例: `src/kernel-5.10/arch/arm64/boot/dts/rockchip/xxx.dts`
  → 落到 `<源码树>/kernel-5.10/arch/arm64/boot/dts/rockchip/xxx.dts`）。
- 原厂代码不在这里——靠 `scripts/sync.sh` 从 GitLab `rockchip_radxa_android13` 拉。
- 改完必须 `install_board.sh --push` + `--check`，否则编出来的固件没有板级改动。

## 1. 叠加层清单

| `src/` 路径 | 落到源码树 | 一句话作用 | 状态 |
|---|---|---|---|
| `kernel-5.10/arch/arm64/boot/dts/rockchip/rk3528-mangopi-m28k-android.dts` | 同名 | **M28K 板级 DTS**：由同板 OpenWrt DTS + `rk3528-android.dtsi` 合成（eMMC/SD/AIC8800 SDIO/双千兆/HDMI/PWM 调压）。已 `cpp+dtc` 编译通过 | ✅ |
| `device/rockchip/common/modules/make_boot.mk` | 同名 | **控制台改 ttyS0**：`BOARD_KERNEL_CMDLINE` / `ROCKCHIP_ANDROID_BOOT_CMDLINE` 里的 `console=ttyFIQ0` → `console=ttyS0,1500000`。不改则串口 1.38 s 后全哑（坑 #18） | ✅ |
| `kernel-5.10/arch/arm64/configs/m28k.config` | 同名 | 板级内核片段：`REGULATOR_PWM` / `R8169` / `IR_GPIO_CIR` / `LEDS_GPIO` | ✅ |
| `device/rockchip/rk3528/rk3528_m28k/` | 整目录 | 板级 product（由 `rk3528_rock_2a` 派生）：`BoardConfig.mk` 改 DTS/config/u-boot、`rk3528_m28k.mk`、overlay、`recovery.fstab`、`config.cfg` | ✅ |
| `device/rockchip/rk3528/AndroidProducts.mk` | 整文件 | 加 `rk3528_m28k` 的 `PRODUCT_MAKEFILES` + `COMMON_LUNCH_CHOICES` → `lunch rk3528_m28k-userdebug` 来源 | ✅ |
| `u-boot/configs/mangopi-m28k_defconfig` | 同名 | u-boot 板级 defconfig（由 BSP `rk3528_defconfig` 派生，只改 `DEFAULT_DEVICE_TREE`） | ✅ |
| `u-boot/arch/arm/dts/rk3528-mangopi-m28k.dts` | 同名 | 最小 u-boot dts（`CONFIG_USING_KERNEL_DTB_V2=y` ⇒ 正式阶段用内核 DTB，这里只管 SPL） | ✅ |

## 2. 脚本内联补丁 (不在 `src/`，由 `install_board.sh` 幂等维护)

| 目标 | 改什么 | 为什么 |
|---|---|---|
| `kernel-5.10/arch/arm64/boot/dts/rockchip/Makefile` | 追加 `dtb-$(CONFIG_ARCH_ROCKCHIP) += rk3528-mangopi-m28k-android.dtb` | 不登记 = dtb 不生成 |
| `external/wifi_driver/Makefile` | 取消注释 `obj-$(CONFIG_AIC8800_WLAN_SUPPORT) += aic8800/` | 上游默认注释掉 = 完全不会编出 aic8800 ko |

## 3. 常用命令

```bash
# src → 源码树 (默认) / 只比对 / 回收
SDK=~/linux/rk3528_android/work/radxa-rk3528-android13 bash scripts/install_board.sh --push
SDK=... bash scripts/install_board.sh --check      # 必须 OK
SDK=... bash scripts/install_board.sh --pull       # 源码树里调通了拉回来
```

## 4. 禁做

- ❌ 把整个源码树 / 上游整包搬进 `src/`（只放叠加层）。
- ❌ `src/` 改了不 `--push` 就宣称已生效；或源码树改通了不 `--pull` 回 `src/`。
- ❌ 编译产物（`.o` / `.a` / `*.img` / `out/`）留在 `src/`。
