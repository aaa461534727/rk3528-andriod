# Android/rk3528_android/scripts — 脚本目录

> 规矩: 顶层 `AGENTS.md` §24.2.4。**开发 / 调试 / 验证 / 取证 / 快速测试脚本放这里**, 临时命令进 `docs/WORKLOG.md`。
> 每个脚本**前 5 行写清**: 用途 / 在哪台机器跑 / 用法 / 依赖 / 危险动作提示。

## 脚本清单

| 脚本 | 作用 | 在哪跑 | 危险? |
|---|---|---|---|
| `quickstart.sh` | ⭐ **换机器唯一入口**：预检 → `sync.sh` → `build.sh`，一条命令从 clone 到 `update.img`；支持 `--sync-only` / `--build-only` | 新机器（普通用户） | 写源码树；不碰 `.repo` |
| `sync.sh` | 一键 `repo init` + `repo sync`（~110 GB Rockchip Android 13 BSP）+ 铺板级叠加层 | 本机（编译机） | 写源码树；断了重跑续传，**别删 `.repo`** |
| `install_board.sh` | `src/` ⇄ 源码树 三模式同步（`--push` 默认 / `--check` 只比 md5 / `--pull` 回收）+ 2 个幂等补丁（kernel Makefile 登记 dtb、wifi_driver 打开 aic8800） | 本机 | 覆盖源码树同名文件；不碰 `.repo` |
| `build.sh` | 一条命令出 `update.img`：铺叠加层 → `lunch rk3528_m28k-userdebug` → `./build.sh -A -u -J6` → 记 md5 | 本机（8核/11G+16G swap） | 写源码树 `out/` `rockdev/`；产物不进仓 |
| `check_src_sdk_sync.sh` | 校验 `src/` 与源码树逐文件一致（§23.5），内部调 `install_board.sh --check` | 本机 | 否（只读比对） |
| `auto_build.sh` | 无人值守链：等 `rk3528-sync` 结束 → 铺板级 → `--check` → `lunch` → `./build.sh -U -K -A -u` → 记 md5 | 本机（由 `systemd --user` 单元 `rk3528-build` 拉起） | 写源码树 `out/` `rockdev/` |
| `zram_swap.sh` | 建 **12 G zram 压缩 swap**（pri=1000，zstd）。12 G 内存编 Android 13 必开，否则 soong 分析阶段换页冻结 | 本机（root） | 只动 swap；幂等；`--off` 关掉 |
| `verify_image.sh` | 出固件后静态体检：产物齐不齐 + md5、`resource.img` 里有没有我们的 DTB、内核关键 config、aic8800 ko/固件、板级变量 | 本机 | 否（只读） |
| `lfs_pull.sh` | 把源码树里被 **Git LFS** 过滤的大二进制拉成真身（`repo sync` 不懂 LFS，clang/jdk/rust 下来只是 134 字节指针 ⇒ 编译 `exec format error`）。`--check` 只检查，`--all` 连 darwin/windows 一起拉 | 本机（编译机） | 否（只补文件，不改源码）；需 `git-lfs` + 能连 gitlab.com |
| `fetch_image_parts.sh` | 从 filebin 公网直链**分片并发**拉镜像/固件，断点续传，完成才合并 + 打 md5（跨城 1.4 GB 实测 ~11 MB/s；分片数 = filebin 请求数配额，别超 32） | 板子那侧的机器（家里） | 否（只下载）；必须核 md5 |
| `run_ws_scrcpy.sh` | 一键把 ws-scrcpy（浏览器版 scrcpy）跑起来：`adb connect` 板子 → 装依赖 → `npm run dist` → 起用户级 systemd 单元 | 板子同网段/同 tailnet 的 Linux | 装 npm 依赖、写 `~/.config/systemd/user/` |
| `push_vendor_wifi.sh` | 把 AIC8800 两处 vendor 侧修正推上在跑的板子：`aicsdio/*` 13 个固件 → `/vendor/etc/firmware/aicsdio/`，新 `librkwifi-ctrl.so` + `libwifi-hal.so` → `/vendor/lib[64]/`（走 `disable-verity`+`remount` overlayfs） | 编译机 / 能 adb 到板子的机器 | **改 /vendor**；overlay 在 `/data`，重启不丢 |
| `verify_board_ir_wifi.sh` | 上板验收红外（`rc0/protocols`、`/dev/lirc0`）和 WiFi（`wlan0`、`aicsdio` 固件、`c8a1:0182`、扫描结果），输出直接抄进 PROGRESS | 编译机 / 能 adb 到板子的机器 | 否（只读 + `svc wifi enable`） |
| `find_board_adb.sh` | 扫 LAN 段找板子的 adb 5555（板子是 DHCP，IP 会漂），输出 `IP:5555` | 板子同网段的机器（家里 VM） | 否（只扫端口） |
| `board_adb_watch.sh` | 常驻守护板子 adb 连接：每 20 s 检查/重连/重扫，清掉 offline 幽灵条目；最近可用 IP 记在 `/tmp/board_adb_last` | 跑 ws-scrcpy 的那台机器（家里 VM） | 改 `adb devices` 连接状态（不动板子） |
| `board-adb-watch.service` | 上面脚本的用户级 systemd 单元（`systemctl --user enable --now board-adb-watch`），开机自启 + `Restart=always` | 同 `board_adb_watch.sh` | 写 `~/.config/systemd/user/` |

## 典型顺序

```bash
# 一次性
WS=~/rk3528_android13_ws JOBS=8 bash scripts/sync.sh     # 拉源码 + 铺板级
# 之后每次改完 src/
bash scripts/install_board.sh --check                    # 必须 OK
bash scripts/build.sh                                    # 出 update.img
```

## 写脚本的 5 条约定

1. **头部注释 5 行**: 用途 / 机器 / 用法 / 依赖 / 危险动作
2. `set -euo pipefail` + `cd "$(dirname "$0")/.."` (从脚本位置定位项目根)
3. **路径用变量**, 不写死绝对家目录 (换机器就跑不了); 源码树路径用 `SDK=` 环境变量覆盖
4. **破坏性动作先打印再执行**, 或要求 `--yes`
5. 产出物写进 `build/logs/` 或 `logs/`, 不要丢项目根
