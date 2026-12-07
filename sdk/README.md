# sdk/ — SDK 子仓库挂载点 (状态: ⏳ 未挂载)

> 本目录是新项目的 **SDK 挂载点模板**。主仓只存本文件, **SDK 源码一律不进主仓**。
> 完整规则: 顶层 `AGENTS.md` §21。

## 1. 对应子仓库 (登记表)

| 项 | 值 |
|---|---|
| 子仓库 URL | ⏳ 待登记 (`ssh://git@ssh.github.com:443/aaa461534727/<项目>-sdk.git`) |
| 主仓记录方式 | git submodule (`gitlink` @ `<项目>/sdk`), 主仓只记 commit |
| 服务器权威源 | <服务器:路径> |
| 对应版本 / commit | ⏳ 待登记 |

## 2. 怎么拉

```bash
# 主仓 clone 默认不下载 SDK
git submodule update --init <项目>/sdk

# 还没挂 submodule 时
git clone ssh://git@ssh.github.com:443/aaa461534727/<项目>-sdk.git /tmp/x
cp -a /tmp/x/. <项目>/sdk/          # 保留 sdk/README.md
```

> ⚠️ GitHub 地址一律用 `ssh://git@ssh.github.com:443/...` (本机 insteadOf 会把 ssh 改成 https, 无凭据)。

## 3. 边界

- 自有代码在 `../src/`, SDK 在 `sdk/`, 不混放。
- SDK 内容不进主仓 (顶层 `.gitignore` 排 `*/sdk/*`)。改 SDK 前写 `../docs/WORKLOG.md`, 补丁存 `../archive/`。
- 编译产物放 `../build/`。
- 转 submodule: 先 `git rm <项目>/sdk/README.md`, 再 `git submodule add <url> <项目>/sdk`。
