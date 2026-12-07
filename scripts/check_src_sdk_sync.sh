#!/usr/bin/env bash
# =============================================================================
# check_src_sdk_sync.sh — 校验 src/ (板级叠加层) 与源码树是否逐文件一致
#
# 规矩: 顶层 AGENTS.md §23.5 —— 编译只在源码树里做 ⇒
#       src/ 改了没 push = 编出来还是旧的; 源码树改通了没 pull = 换机器就丢。
#
# 本项目特点: 上游是 ~110 GB 的多仓 Android 树, 不在本仓 sdk/ 下,
#             所以本脚本直接调用 install_board.sh --check (它按 FILE_MAP/DIR_MAP 逐文件比 md5)。
#
# 用法:
#   bash scripts/check_src_sdk_sync.sh
#   SDK=/其它/源码树 bash scripts/check_src_sdk_sync.sh
# 退出码: 0 = 一致; 1 = 不一致 (含源码树缺文件 / 补丁未打); 2 = 环境错
# =============================================================================
set -uo pipefail
PROJ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SDK="${SDK:-$HOME/rk3528_android13_ws}"

if [ ! -d "$SDK" ]; then
    echo "ERR 源码树不存在: $SDK"
    echo "    设 SDK=<路径>, 或先跑 scripts/sync.sh"
    exit 2
fi

echo "== src/ ⇄ $SDK"
SDK="$SDK" bash "$PROJ/scripts/install_board.sh" --check
rc=$?
if [ "$rc" = 0 ]; then
    echo "OK src 与源码树一致"
else
    echo "DIFF —— 用以下之一修:"
    echo "  SDK=$SDK bash scripts/install_board.sh --push   # src → 源码树 (src 是权威)"
    echo "  SDK=$SDK bash scripts/install_board.sh --pull   # 源码树 → src (树里调通了)"
fi
exit "$rc"
