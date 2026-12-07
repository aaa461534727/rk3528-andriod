#!/usr/bin/env bash
# =============================================================================
# sync.sh — 一键把 RK3528 Android 13 源码拉下来, 并铺上本项目的板级叠加层
#
# 走的是 Rockchip 公开镜像 (GitLab 组 rockchip_radxa_android13, 全 master),
# manifest 用 radxa.xml (1170 个 project, 与公开 refs 完全对得上)。
#
# 用法:
#   WS=~/rk3528_android13_ws JOBS=8 bash scripts/sync.sh          # 全量 (约 110 GB)
#   WS=/已有/源码树 bash scripts/sync.sh --no-sync                # 源码已在本地: 只重读 manifest + 铺 src
#   WS=... bash scripts/sync.sh --skip-board                      # 只要纯原厂树, 不铺 src
#   WS=... bash scripts/sync.sh --force-sync                      # 强制重拉 (repo sync --force-sync)
#   WS=... bash scripts/sync.sh --skip-lfs                        # 不补 Git LFS (clang/jdk 会是指针, 编不了)
#
# 说明: 本仓不存源码本体 (~110 GB 放不进 GitHub), 只存板级 src/ + 本脚本 + 文档。
#       manifest 直接用 Rockchip 公开镜像, 不需要本仓当 manifest 服务器。
# 依赖: repo (官方脚本) / git / python3
# =============================================================================
set -uo pipefail
BOARD="$(cd "$(dirname "$0")/.." && pwd)"
WS="${WS:-$HOME/rk3528_android13_ws}"
JOBS="${JOBS:-8}"
MANIFEST_URL="${MANIFEST_URL:-https://gitlab.com/rockchip_radxa_android13/manifests}"
MANIFEST_BRANCH="${MANIFEST_BRANCH:-default}"
MANIFEST_FILE="${MANIFEST_FILE:-radxa.xml}"

DO_SYNC=1
DO_BOARD=1
DO_LFS=1
FORCE=""
for a in "$@"; do
    case "$a" in
        --no-sync)    DO_SYNC=0 ;;
        --skip-board) DO_BOARD=0 ;;
        --skip-lfs)   DO_LFS=0 ;;
        --force-sync) FORCE="--force-sync" ;;
        -j[0-9]*)     JOBS="${a#-j}" ;;
        -h|--help)    sed -n '2,20p' "$0"; exit 0 ;;
        *) echo "未知参数: $a (见 --help)"; exit 2 ;;
    esac
done

echo "== rk3528 sync  BOARD=$BOARD"
echo "   WS=$WS  JOBS=$JOBS  manifest=$MANIFEST_URL ($MANIFEST_BRANCH/$MANIFEST_FILE)"
command -v repo >/dev/null || {
    echo "ERR 没装 repo。装法:"; echo "  mkdir -p ~/bin && curl -s https://storage.googleapis.com/git-repo-downloads/repo > ~/bin/repo && chmod a+x ~/bin/repo && export PATH=~/bin:\$PATH"
    exit 2; }

mkdir -p "$WS"
cd "$WS"

# ---- 1) repo init --------------------------------------------------------
if [ -d .repo ]; then
    echo "-- 已有 .repo, 重新 init 以刷新 manifest"
else
    echo "-- 首次 init"
fi
repo init -u "$MANIFEST_URL" -b "$MANIFEST_BRANCH" -m "$MANIFEST_FILE" --no-clone-bundle || {
    echo "ERR repo init 失败 (网络? 代理?)"; exit 2; }

# ---- 2) repo sync --------------------------------------------------------
if [ "$DO_SYNC" = 1 ]; then
    echo "-- repo sync -j$JOBS (约 110 GB; 断了直接重跑本脚本, 会续传)"
    repo sync -j"$JOBS" --no-clone-bundle $FORCE
    rc=$?
    if [ "$rc" != 0 ]; then
        echo "ERR repo sync 退出码 $rc —— 直接重跑本脚本即可续传 (不要删 .repo)"
        exit "$rc"
    fi
else
    echo "-- 跳过 repo sync (--no-sync)"
fi

# ---- 2.5) 补 Git LFS 真身 (repo sync 不懂 LFS) ----------------------------
# 不补的话 clang / javac 只是 130 字节的指针文本, 内核第一步就 `exec format error`.
if [ "$DO_LFS" = 1 ] && [ "$DO_SYNC" = 1 ]; then
    echo "-- 补 Git LFS 真身 (clang/jdk/rust ...)"
    WS="$WS" bash "$BOARD/scripts/lfs_pull.sh" || { echo "ERR LFS 拉取失败 (重跑 scripts/lfs_pull.sh 即可)"; exit 4; }
else
    echo "-- 跳过 LFS 补全 (--skip-lfs 或 --no-sync)"
fi

# ---- 3) 铺板级叠加层 ------------------------------------------------------
if [ "$DO_BOARD" = 1 ]; then
    echo "-- 铺板级叠加层 src/ → 源码树"
    SDK="$WS" bash "$BOARD/scripts/install_board.sh" --push || { echo "ERR install_board 失败"; exit 3; }
    SDK="$WS" bash "$BOARD/scripts/install_board.sh" --check || { echo "ERR install_board --check 不一致"; exit 3; }
else
    echo "-- 跳过板级叠加层 (--skip-board): 这棵树里 lunch 没有 rk3528_m28k"
fi

echo "OK 源码树就绪: $WS"
echo "   下一步: cd $WS && source build/envsetup.sh && lunch rk3528_m28k-userdebug"
echo "           然后 ./build.sh -A -u -J6   (文档: docs/SYNC_AND_BUILD.md)"
