#!/bin/bash
# 给印谱拍印章的照片：用调试版的 chopPreview 参数摆好一枚，截屏，裁成方的。
# 用法（先把调试版装到已开机的 iPhone 模拟器上；给几台就分着拍，快一些）：
#   Tools/shoot_chops.sh <UDID>[,<UDID>...] [只拍名字匹配这个正则的]
set -e
cd "$(dirname "$0")/.."
ONLY="${2:-.}"
[ -n "$1" ] || { echo "缺少模拟器 UDID"; exit 1; }
IFS=, read -ra UDIDS <<< "$1"
OUT="$PWD/XiangZhuan/Thumbnails"

# 名字|参数。能升级的三枚各有三档；没得到的是各自那一块石料，搭配类是锦盒。
SHOTS=()
for c in first six unbroken moon rekindle dawn seasons rain study hours.100 hours.300 hours.1000; do SHOTS+=("${c}_0|$c 0"); done
for c in breath hands days; do for g in 0 1 2; do SHOTS+=("${c}_$g|$c $g"); done; done
for c in first six breath hands days unbroken moon rekindle dawn seasons hours.100 hours.300 hours.1000; do SHOTS+=("blank_$c|$c blank"); done
SHOTS+=("blank_casket|rain blank")
# 月令三档，节令一档，和各自还没刻的石料。
for m in 1 2 3 4 5 6 7 8 9 10 11 12; do for g in 0 1 2; do SHOTS+=("month.${m}_$g|month.$m $g"); done; SHOTS+=("blank_month.$m|month.$m blank"); done
for f in newyear spring lantern qingming dragonboat qixi midautumn chongyang solstice christmas; do SHOTS+=("festival.${f}_0|festival.$f 0" "blank_festival.$f|festival.$f blank"); done

cat > "${TMPDIR:-/tmp}/crop_chop.py" <<'PY'
import sys
from PIL import Image
shot, out = sys.argv[1:]
im = Image.open(shot).convert("RGB")
w, h = im.size
im = im.crop((0, (h - w) // 2, w, (h + w) // 2)).resize((512, 512), Image.LANCZOS)
# 四周的纸都亮了，画面才算好。正中可能是深色的印章，不看。
if min(max(im.getpixel(p)) for p in [(20, 490), (490, 490), (490, 250)]) < 50:
    sys.exit(1)
im.save(out, quality=84)
PY

shoot() {
  local udid=$1 name=$2 args=$3 tmp
  tmp=$(mktemp).png
  xcrun simctl launch --terminate-running-process "$udid" com.example.xiangzhuan -chopPreview "$args" >/dev/null
  for _ in 1 2 3 4 5 6; do
    sleep 2
    xcrun simctl io "$udid" screenshot "$tmp" >/dev/null 2>&1
    # 连着两次都亮了再用：第一次可能还在淡入。
    if python3 "${TMPDIR:-/tmp}/crop_chop.py" "$tmp" "$tmp.jpg"; then
      sleep 0.6
      xcrun simctl io "$udid" screenshot "$tmp" >/dev/null 2>&1
      python3 "${TMPDIR:-/tmp}/crop_chop.py" "$tmp" "$OUT/chop_$name.jpg" && return 0
    fi
  done
  echo "没拍成：$name"
}

for k in "${!UDIDS[@]}"; do
  (
    i=0
    for shot in "${SHOTS[@]}"; do
      name=${shot%%|*}
      [[ "$name" =~ $ONLY ]] || continue
      if [ $((i % ${#UDIDS[@]})) -eq "$k" ]; then shoot "${UDIDS[$k]}" "$name" "${shot#*|}"; fi
      i=$((i + 1))
    done
  ) &
done
wait
echo "已拍好"
