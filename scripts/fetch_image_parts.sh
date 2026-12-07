#!/bin/bash
# 干什么: 从公网直链(实测 filebin)分片并发拉 update.img, 断点续传, 完成才合并 + 打 md5
# 怎么用: URL='https://filebin.net/<BIN>/update.img' N=24 PAR=24 bash scripts/fetch_image_parts.sh
# 依赖:   bash + curl (+ coreutils stat/truncate); 无需 root
# 在哪跑: 板子所在那台机器 (本项目 = 家里 Ubuntu); 编译机只负责上传
# 产出:   ${DIR}/part.NNN 分片, 全部 OK 后合并成 ${OUT} 并打印 md5 (核对 build/MD5SUMS.txt)
#
# 关键约束 (2026-11-20 实测教训, 详见 docs/SYNC_AND_BUILD.md §6.3):
#   1) filebin 单个文件有"请求次数上限", 超了 403 => 分片数就是请求数, N 用 24~32, 别 64 路狂重试
#   2) 限流返回的 429/403 是 HTML 错误页 => 只接受 HTTP 206/200 且字节数 <= 该段期望, 否则丢弃
#      (踩过: 无脑 >> 追加 => 文件大小完全正确但 md5 全错)
#   3) 分片按文件偏移切, 与 URL 无关 => 换新 bin 后可继续续传
# v4 实现 (大分片 + 受控并发 + 请求预算保护)
#   - 分片按偏移切, 内容与 URL 无关 => 换新的 filebin bin 后可继续续传
#   - 遇到 403 "requested too many times" 立即退出(不空烧请求), 由外面换新 bin 再来
set -u
URL="${URL:?need URL}"
TOTAL="${TOTAL:-1499941450}"
N="${N:-48}"
PAR="${PAR:-48}"
DIR="${DIR:-$HOME/rk3528-flash/parts}"
OUT="${OUT:-$HOME/rk3528-flash/update.img}"
mkdir -p "$DIR"
SIZE=$(( (TOTAL + N - 1) / N ))
FLAG="$DIR/.cap_hit"
rm -f "$FLAG"

fetch() {
  i=$1
  [ -f "$FLAG" ] && { echo "SKIP $i"; return; }
  s=$(( i * SIZE )); e=$(( s + SIZE - 1 ))
  [ "$e" -ge "$TOTAL" ] && e=$(( TOTAL - 1 ))
  want=$(( e - s + 1 ))
  out="$DIR/part.$(printf %03d "$i")"
  [ -f "$out" ] || : > "$out"

  have=$(stat -c%s "$out" 2>/dev/null || echo 0)
  [ "$have" -gt "$want" ] && { truncate -s "$want" "$out"; have=$want; }

  fails=0
  while :; do
    have=$(stat -c%s "$out" 2>/dev/null || echo 0)
    [ "$have" -ge "$want" ] && break
    off=$(( s + have ))
    tmp="$out.tmp"
    code=$(curl -sL -H 'Accept: application/octet-stream' -r "$off-$e" \
             --max-time 1200 -o "$tmp" -w '%{http_code}' "$URL" 2>/dev/null)
    got=$(stat -c%s "$tmp" 2>/dev/null || echo 0)
    if { [ "$code" = "206" ] || [ "$code" = "200" ]; } && [ "$got" -gt 0 ] && [ "$got" -le "$want" ]; then
      cat "$tmp" >> "$out"; rm -f "$tmp"; fails=0; continue
    fi
    rm -f "$tmp"
    if [ "$code" = "403" ] || [ "$code" = "410" ]; then
      touch "$FLAG"; echo "CAP  $i code=$code"; return
    fi
    fails=$(( fails + 1 ))
    [ "$fails" -ge 8 ] && { echo "FAIL $i code=$code have=$have/$want"; return; }
    sleep $(( fails < 6 ? fails * 3 : 20 ))
  done
  echo "OK   $i $want"
}
export -f fetch
export URL TOTAL N SIZE DIR FLAG

seq 0 $(( N - 1 )) | xargs -P "$PAR" -I{} bash -c 'fetch {}' > "$DIR/.result" 2>&1
grep -c '^OK' "$DIR/.result" | xargs -I{} echo "完成 {} / $N 段"
grep -E '^(CAP|FAIL)' "$DIR/.result" | head -5

good=$(grep -c '^OK' "$DIR/.result" || echo 0)
if [ "$good" -eq "$N" ]; then
  cat "$DIR"/part.* > "$OUT"
  ls -l "$OUT"; md5sum "$OUT"; echo "MD5_EXPECT e2989b9aa64659cae1ba8b73b31db86f"
elif [ -f "$FLAG" ]; then
  echo "CAP_REACHED: filebin 请求上限, 换新 bin 后重跑本脚本即可续传"
else
  echo "INCOMPLETE $good/$N, 重跑本脚本续传"
fi
