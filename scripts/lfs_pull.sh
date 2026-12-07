#!/usr/bin/env bash
# =============================================================================
# lfs_pull.sh — 把源码树里被 Git LFS 过滤的大二进制拉成真身
#
# 干什么:
#   `repo sync` 完全不懂 Git LFS —— 凡是 .gitattributes 里 filter=lfs 的文件,
#   下来只有 130 字节的指针文本 ("version https://git-lfs.github.com/spec/v1"),
#   编译时会报 `exec format error`（clang / javac 这些宿主工具都是 LFS 存的）。
#   本脚本扫出所有指针文件, 按仓库分组逐个 `git lfs pull --include=...` 拉真身。
#
# 怎么用:
#   WS=~/rk3528_android/work/radxa-rk3528-android13 bash scripts/lfs_pull.sh
#   WS=... bash scripts/lfs_pull.sh --all        # 连 darwin/windows/emulator 一起拉 (慢, 占盘)
#   WS=... bash scripts/lfs_pull.sh --check      # 只检查不拉 (有指针 → 退出码 1)
#
# 依赖: git-lfs (apt install git-lfs) / 能连 gitlab.com
# 在哪台机器跑: 任意有源码树的 linux x86_64 构建机
# 产出: 真身文件 + 一行行 "拉/跳过" 日志 (stdout); 不改任何源码
#
# 默认跳过 (本板不需要): darwin-* / windows-* / android-emulator / robolectric /
#                        remoteexecution-client / chromium-webview 的 x86_64 apk
# =============================================================================
set -uo pipefail

WS="${WS:-$HOME/rk3528_android/work/radxa-rk3528-android13}"
MODE="pull"
for a in "$@"; do
    case "$a" in
        --all)   MODE="pull-all" ;;
        --check) MODE="check" ;;
        -h|--help) sed -n '2,28p' "$0"; exit 0 ;;
        *) echo "未知参数: $a (见 --help)"; exit 2 ;;
    esac
done

[ -d "$WS" ] || { echo "ERR 源码树不存在: $WS"; exit 2; }
# WS 可能是软链 (git 返回的是真实路径,
# 必须用 realpath 剥前缀, 否则 include 列表算不出来 (踩过: 脚本静默跳过所有仓库)
WS_REAL="$(realpath "$WS")"
command -v git-lfs >/dev/null || { echo "ERR 没装 git-lfs: sudo apt-get install git-lfs"; exit 2; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PTR="$TMP/pointers.txt"; REPOS="$TMP/repos.txt"

echo "== 扫描 LFS 指针文件  WS=$WS  (100 万+ 文件, 约 1~2 分钟)"
find "$WS" -path "$WS/.repo" -prune -o -path "$WS/out" -prune -o -type f -size -2k -print0 2>/dev/null \
  | xargs -0 -P8 -n300 grep -l -F "https://git-lfs.github.com/spec/v1" 2>/dev/null \
  | sed "s|^$WS/||" | sort > "$PTR"
echo "   指针文件: $(wc -l < "$PTR") 个"

if [ "$MODE" = "check" ]; then
    cat "$PTR"
    [ -s "$PTR" ] && { echo "FAIL 还有 LFS 指针没拉 (跑本脚本不带 --check 去拉)"; exit 1; }
    echo "OK 没有 LFS 指针"
    exit 0
fi

if [ "$MODE" = "pull" ]; then
    grep -vE "darwin|windows|android-emulator|robolectric|remoteexecution|chromium-webview/prebuilt/x86_64|module_sdk/art/1/host-exports/x86_64" \
        "$PTR" > "$TMP/want.txt" || true
else
    cp "$PTR" "$TMP/want.txt"
fi
echo "   需要拉: $(wc -l < "$TMP/want.txt") 个"

while read -r f; do
    (cd "$WS/$(dirname "$f")" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null)
done < "$TMP/want.txt" | sort -u > "$REPOS"

fail=0
while read -r repo; do
    [ -z "$repo" ] && continue
    sub="${repo#$WS_REAL/}"
    inc=$(grep -F "$sub/" "$TMP/want.txt" | sed "s|^$sub/||" | paste -sd, -)
    [ -z "$inc" ] && continue
    echo "-- $sub"
    if ( cd "$repo" && git lfs install --local >/dev/null 2>&1 && git lfs pull --include="$inc" >/dev/null 2>&1 ); then
        echo "   ✅ 已拉"
    else
        echo "   ❌ 拉失败 (网络/权限? 可重跑本脚本)"; fail=1
    fi
done < "$REPOS"

echo "-- 复核"
still=0
while read -r f; do
    [ -f "$WS/$f" ] || continue
    head -c 100 "$WS/$f" | grep -q "git-lfs.github.com/spec" && { echo "   STILL_POINTER $f"; still=1; }
done < "$TMP/want.txt"

if [ "$still" = 0 ]; then
    echo "OK LFS 全部就绪"
    exit 0
else
    echo "FAIL 仍有指针未解 (重跑本脚本)"; exit 1
fi
