# rk3528_android — 无屏远程看 Android 界面 (ws-scrcpy / scrcpy)

> **板子没有 HDMI 屏幕也能看、能点。** 原理: Android 的显示由 SurfaceFlinger 合成,
> `scrcpy-server` 通过 **adbd** 抓 H.264 再注入触摸/按键事件 ⇒ 不需要 HDMI、不需要接鼠标。
> 本项目采用**和 `rk3576_android14` 同一套方案**: 在一台和板子同网段的 Linux 机器上跑
> `ws-scrcpy`, 浏览器打开 `http://<那台机器>:8000` 即可。

---

## 0. 一句话上手 (家里 VM 已部署好)

| 你在哪 | 打开这个地址 |
|---|---|
| **家里那台物理机 / 与 VM 同一 VMnet 的机器** | <http://<家里LAN>.128:8000/> |
| **办公室 (经 tailscale)** | <http://<家里VM-tailscale-IP>:8000/> ⚠️ 页面能开, **视频会很卡** (中继 ~17 KB/s) |
| **和板子同网段 (192.168.31.x) 的电脑** | 直接跑原生 `scrcpy`: `adb connect $(bash scripts/find_board_adb.sh) && scrcpy`（地址会漂, 别写死） |

打开后: 点设备 `192.168.31.x:5555`（x 每次开机可能变）→ 点 **WebCodecs** (或 Broadway.js) → 出画面 + 右侧栏
电源/音量/返回/主页/任务/截图/旋转/键盘。

> 板子侧前提 (已设成持久): `persist.adb.tcp.port=5555` ⇒ 每次开机 adbd 自动监听 5555, 不用插 USB。

---

## 1. 为什么不是"页面跑在板子上"

板子里没有 `adb` **客户端** (只有 adbd), ws-scrcpy 依赖 adb 客户端枚举设备/test 服务,
所以在板内跑需要塞 arm64 Node + 静态 adb, 又慢又难维护。放在同网段 PC 上最稳 (与 RK3576 的做法一致)。

同样**不要跨 tailscale 中继看视频**: 两端都是对称 NAT, 实测只有 ~17 KB/s, 1080p 流必卡。

---

## 2. 在一台新机器上部署 (一条命令)

```bash
bash Android/rk3528_android/scripts/run_ws_scrcpy.sh 192.168.31.15 8000
```

脚本做的事: `adb connect` → 没有 `~/ws-scrcpy` 就 clone + `npm install` + `npm run dist` → 起 `node dist/index.js` → 打印可访问的 URL。

长期常驻 (开机自启, 用户级 systemd, 不需要 root):

```bash
mkdir -p ~/.config/systemd/user
cp Android/rk3528_android/scripts/ws-scrcpy.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now ws-scrcpy
loginctl enable-linger $USER        # 不登录也跑
# 看: systemctl --user status ws-scrcpy / journalctl --user -u ws-scrcpy -n 30
```

`scripts/ws-scrcpy-run.sh` 是 ExecStart 包装: 先 `adb connect <板子>:5555` 再 `exec node`,
否则重启后页面能开但**设备列表是空的**。

---

## 3. 坑表 (2026-11-20 实际踩的, 换机器必看)

| # | 现象 | 根因 | 处理 |
|---|---|---|---|
| 1 | `git clone https://github.com/...` 报 `Could not resolve hostname ssh.github.com` | 这台机器 `~/.gitconfig` 里有 `url.ssh://git@ssh.github.com:443.insteadOf=https://github.com`（ESP 工具链留下的），把 https clone 改写成 ssh | `GIT_CONFIG_GLOBAL=/dev/null git clone ...`（`run_ws_scrcpy.sh` 已内置） |
| 2 | 所有域名解析失败（`curl: (6) Could not resolve host`），但 `ping 223.5.5.5` 正常 | `systemd-resolved` 的 `/etc/systemd/resolved.conf` **没有任何上游 DNS**（`[Resolve]` 空） | `sudo tee /etc/systemd/resolved.conf` 写 `DNS=223.5.5.5 119.29.29.29 192.168.31.1` + `FallbackDNS=8.8.8.8` → `systemctl restart systemd-resolved` |
| 3 | `npm install` 每个包卡 60~80 s（半小时都装不完） | Node 优先走 IPv6，`registry.npmjs.org` 的 IPv6 黑洞；IPv4 也慢 | `npm install --registry=https://registry.npmmirror.com` + `NODE_OPTIONS=--dns-result-order=ipv4first`（实测镜像 7.9 MB/s，30 s 装完 487 包） |
| 4 | 启动 `node index.js` 报 `Cannot find module '../build/Release/pty.node'` | ws-scrcpy 依赖 `node-pty@0.10.1`，其原生模块没编出来（Node 24 无预编译） | `npm_config_disturl=https://npmmirror.com/mirrors/node npm rebuild node-pty --build-from-source`（要 gcc/g++/make/python3，缺 headers 会去 nodejs.org 下载 → 必须换镜像） |
| 5 | 页面能开、**设备列表空** | ws-scrcpy 只枚举 `adb devices`；TCP 设备不会自动出现 | `adb connect <板子>:5555`（`ws-scrcpy-run.sh` 已做，带 5 次重试） |
| 6 | 板子重启后连不上 5555 | 只设过 `service.adb.tcp.port`（临时） | 设**持久**属性：`setprop persist.adb.tcp.port 5555`（本项目已设，`getprop` 应为 5555） |
| 7 | 从 tailscale 打开后画面卡成 PPT | 两端对称 NAT ⇒ DERP 中继 ~17 KB/s | 别跨城看视频；要么本地 LAN 看，要么给 ws-scrcpy 降分辨率/码率（Configure stream） |
| 8 | npm 安装 Chrome 时 puppeteer 找不到浏览器 | `postinstall` 下载的 zip 没解压完 | `unzip -oq ~/.cache/puppeteer/chrome/<ver>-chrome-linux64.zip -d ~/.cache/puppeteer/chrome/linux-<ver>/` |

---

## 4. 验收证据 (2026-11-20)

| 项 | 实测 |
|---|---|
| 服务 | `systemd --user ws-scrcpy` = **active / enabled**, `loginctl enable-linger` 已开 |
| 监听 | `*:8000` (pid 15159) |
| 设备 | `adb devices` → `192.168.31.15:5555  device` |
| 浏览器页面 | 设备列表 4 个播放器链接；点 Broadway 后新标签标题 **`Stream MangoPi M28K`**，2 个 canvas 1312×736 |
| **画面截图** | `captures/20261120-2051-m28k-ws-scrcpy-browser.png`（md5 `5a862fd2ef41d68dbdaaa5ddc2259de8`，1366×800，采样 6200 点 **110 种颜色块**、平均亮度 68.4）—— 画面里是 Android TV 启动器（媒体中心 / 多屏互动 / Lightning / WiFiDisplay / 系统跟踪）+ 右侧控制栏 |
| 远程可达 | 办公室机 `curl http://<家里VM-tailscale-IP>:8000/` → **200**（0.75 s） |

抓法 (换机器可重跑, 用 puppeteer 无头 Chrome):

```bash
cd /tmp/pptr && node shot2.js     # 打开 http://127.0.0.1:8000/#!/devices → 点第一个播放器链接 → 等 3s 截图
```

---

## 5. 日常运维

```bash
systemctl --user status ws-scrcpy        # 是否在跑
systemctl --user restart ws-scrcpy       # 改完重编/换板子 IP 后重启
journalctl --user -u ws-scrcpy -n 50     # 日志 (含 "Listening on" 和每个设备的 "start server")
ss -lntp | grep 8000                     # 端口
adb devices                              # 板子在不在
```

### 5.1 板子 DHCP 地址会漂 —— 已用守护进程自动跟 (2026-11-21)

这块板子每次重启 DHCP 会换地址 (实测一路 `.15 → .132 → .194 → .227 → .117 → .213`),
所以**不要在任何地方写死 IP**。现在的做法:

| 组件 | 作用 |
|---|---|
| `scripts/find_board_adb.sh` | 扫 `192.168.31.2-254:5555`, 输出第一台响应的 `IP:5555` |
| `scripts/board_adb_watch.sh` | 每 20 s 检查一次: 上次的 IP 还在线就跳过; 掉线就重连; 连不上就重扫; 顺手清掉 `offline` 幽灵条目; 最近可用 IP 记在 `/tmp/board_adb_last` |
| `scripts/board-adb-watch.service` | 上面脚本的用户级 systemd 单元 (`Restart=always`), 和 `ws-scrcpy` 一起 enabled + linger |
| `scripts/ws-scrcpy-run.sh` | 默认 `auto`: 起 ws-scrcpy 前先 `find_board_adb.sh` 保证设备在线 |

```bash
# 装到新机器 (两条 user 服务)
mkdir -p ~/.config/systemd/user
cp scripts/ws-scrcpy.service scripts/board-adb-watch.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now ws-scrcpy board-adb-watch
loginctl enable-linger "$USER"
```

日志示例 (家里 VM): `[00:26:56] 发现并连上板子 192.168.31.213` —— 换地址后 20 s 内自动恢复。

> 想彻底固定地址: 在路由器上按板子 MAC (`ca:28:48:30:88:f4`) 做 DHCP 绑定; 不要用
> 在板子里硬加静态 IP 的办法 (试过 `exec ... ip addr add`, init 里引号/管道没成功执行, 已删)。

---

## 6. 备选方案

| 方案 | 说明 | 适合 |
|---|---|---|
| **原生 scrcpy (推荐给同网段电脑)** | 装 `scrcpy` ≥ 2.x，`adb connect 192.168.31.15:5555 && scrcpy` | 延迟最低、最流畅 |
| ws-scrcpy (本文) | 浏览器 + 无需装客户端 | 手机/平板/任意浏览器 |
| droidVNC-NG APK | 板内 VNC server | 需要在板内装 APK |
| HDMI 采集卡 | 硬件方案 | 有采集卡时最省事 |
