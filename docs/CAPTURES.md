# rk3528_android — 取证 / 产出物台账 (captures/)

> **规矩**: 顶层 `AGENTS.md` **§14.6 产出物落盘铁律** + **§24.2.3 captures/** + **§18.2 自查第 12 项**。
> **本台账进 git**; `captures/` 里的原始数据**不进 git** (二进制大文件) —— 所以**换机器 clone 后本机没有数据**,
> 只能按「抓取命令」重抓, 再用 **md5** 核对是不是同一份。
> **登记判据**: `captures/` 下每个文件 (README.md 除外) 必须有一行; **没登记 = 线索缺失 = 违规**。
> **怎么补**: `python3 bin/captures write <项目>` 自动补缺失行 (md5 / 大小 / 时间 / 机器), 然后手工补
> 「抓取命令」「证明什么」「对应 PROGRESS」三列 —— 不许留 `TODO` 就算完。
> **检查**: `python3 bin/captures check` (verify.sh / pre-commit 会自动跑)。

## 取证文件

| 文件 (相对 captures/) | 大小 | md5 | 抓取时间 (UTC) | 抓取机器 | 抓取命令 | 证明什么 | 对应 PROGRESS |
|---|---|---|---|---|---|---|---|

<!-- 一行一个文件, 例:
| `20261016-0801-rv1106-usbaudio.wav` | 4.0M | `201dd480f5acd89b0760b6ee4aee365d` | 2026-10-16 00:55 | `bob-220` | `arecord -D hw:1,0 -f S16_LE -r 48000 -c 2 -d 22 /tmp/a.wav` | 证明 USB 音频切到 RV1106 后有真实声音 (mean -17.9dB) | 2026-10-16 |
--> 

## 登记规则 (照抄, 别自己发明)

1. **文件名**: `captures/<YYYYMMDD-HHMM>-<板子或机器>-<抓什么>.<扩展名>` (§24.2.3), 例 `20261016-0801-rv1106-usbaudio.wav`。
2. **抓取命令必须能照着重抓** (带接口名 / 过滤表达式 / 时长), 不许写"抓了个包"。
3. **证明什么** 写"这条数据支持哪条结论", 与 `docs/PROGRESS.md` 对应条目对得上。
4. **md5** 是换机器认数据的唯一凭据; 重抓后 md5 不同 = 不是同一份, 要在本行注明差异。
5. 只登记 `captures/` 里的原始数据; **文字日志 / 编译日志 / 脚本 / 文档不登记在这里** (各自进 `logs/` / `build/logs/` / `scripts/` / `docs/`, 见 §14.6.1)。
| `20261120-1945-m28k-android13-launcher.png` | 111.1K | `83ac0c4ee8dab6d898298fbaadb6c0db` | 2026-11-21 03:48 | dengbaowen-ubuntu | `adb -s 127.0.0.1:15556 exec-out screencap -p > captures/20261120-1945-m28k-android13-launcher.png` | 证明 Android 13 真的渲染出 TV 启动器画面: 1920x1080 RGBA, 采样 3240 点有 **43 种颜色块**、平均亮度 76 (纯黑/卡死只会 1 种); 配合 `mCurrentFocus=com.rockchips.android.leanbacklauncher/.MainActivity` | 2026-11-20 |
| `20261120-2051-m28k-ws-scrcpy-browser.png` | 140.9K | `5a862fd2ef41d68dbdaaa5ddc2259de8` | 2026-11-21 04:51 | dengbaowen-ubuntu | `cd /tmp/pptr && node shot2.js`（puppeteer 无头 Chrome → `http://127.0.0.1:8000/#!/devices` → 点播放器链接 → 等 3s → `page.screenshot()`；脚本见 docs/REMOTE_DISPLAY.md §4） | 证明 M28K 的 Android 13 桌面**经 ws-scrcpy 在浏览器里真实渲染并可控制**: 1366x800, 采样 6200 点 **110 种颜色块**、平均亮度 68.4；画面是 TV 启动器（媒体中心/多屏互动/Lightning/WiFiDisplay/系统跟踪）+ 右侧控制栏 | 2026-11-20 |
| `20261121-0029-m28k-android13-wifi-ok.png` | 112.2K | `a442d663b5caca2b66095364a3fd32e0` | 2026-11-21 08:29 | dengbaowen-ubuntu (经家里 VM adb) | `adb -s 192.168.31.213:5555 exec-out screencap -p > captures/20261121-0029-m28k-android13-wifi-ok.png` | WiFi 修好后首张整机截图 (红外+WiFi 同时在线期间), 证明界面仍是正常渲染的 TV 启动器, 没有被 wifi 驱动加载影响 | 2026-11-21 |
| `20261121-0035-m28k-ws-scrcpy-wifi-ok.png` | 141.6K | `63d10fec8fde7383a2797f0789656420` | 2026-11-21 08:35 | dengbaowen-ubuntu (家里 VM 无头 Chrome) | `cd /tmp/pptr && node shot2.js`（puppeteer → `http://127.0.0.1:8000/#!/devices` → 点 `a.link-stream` → 等 canvas 1312x736 出现 → 截图；脚本见 docs/REMOTE_DISPLAY.md §4） | WiFi 修好后的浏览器看控取证: 1366x800, **41694 种颜色**, 画面标题 `Stream MangoPi M28K`, canvas 1312x736 (证明 ws-scrcpy 真在解码, 不是白屏) | 2026-11-21 |
