# build/ — 构建与测试佐证 (每个项目必建)

> 规矩: `AGENTS.md` §24.1 / §24.2.2。**每个项目必须有本目录**; 后续 AI 接手先看这里。
> git: 本 `README.md` 入仓 (force-add); 目录内其余内容被 `.gitignore` 排除, 不进主仓。

## 放什么

- **编译日志**: `logs/<YYYYMMDD-HHMM>-<目标>-<成功|失败>.log` —— 成功和失败都留, 失败日志更值钱
- **测试/运行日志**: 板子或本机的 stdout / dmesg / 串口输出 (作为"验证过"的佐证)
- **交付物清单**: `MD5SUMS.txt` —— 文件名 · md5 · 大小 · 取回路径 · 重打命令

## 不放什么

- ❌ **生成的固件 / 整包镜像** (`.img` `.bin` `.trx` `.ota` `.chk` `.itb` `.ubi` · `spinorflash*` · `sd_update*`) —— 太大
- ❌ 整棵构建树 / sysroot / 几十 MB 以上的二进制
- 固件放**仓库外交付目录 / 编译服务器 / 外置盘**; 这里只留 md5 + 路径 + 重打命令 (`AGENTS.md` §12.8)

## 约定

- 日志命名统一; 长日志同时留全量与末 50 行
- 删本目录前先确认日志已归档或结论已写进 `docs/` —— 只删临时产物, 不删证据

## 本项目

- 编译日志: `logs/<YYYYMMDD-HHMM>-android13-build.log`（`scripts/build.sh` 自动生成）
- 产物清单: `MD5SUMS.txt`（`update.img` 的 md5 + 大小；镜像本体在源码树 `rockdev/`，不进仓）
- 产物位置（仓外）: `~/linux/rk3528_android/work/radxa-rk3528-android13/rockdev/Image-rk3528_m28k/update.img`
- 重打命令: `bash scripts/build.sh -u`（只重新打包）或 `bash scripts/build.sh`（全量）
