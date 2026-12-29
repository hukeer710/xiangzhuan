#!/bin/bash
# 给收藏柜拍缩略图：用调试版的 scenePreview 参数摆好场景，截屏，再裁出每件收藏品。
# 篆模不用拍，界面直接画走线。
# 用法（先把调试版装到已开机的模拟器上，机型用 iPhone 17 Pro Max，裁切位置按它定）：
#   Tools/shoot_thumbnails.sh <模拟器 UDID> [只拍 id 匹配这个正则的]
set -e
cd "$(dirname "$0")/.."
UDID="$1"
ONLY="${2:-.}"
[ -n "$UDID" ] || { echo "缺少模拟器 UDID"; exit 1; }
OUT=XiangZhuan/Thumbnails
TMP=$(mktemp -d)
mkdir -p "$OUT"

shoot() {
  [[ "$1" =~ $ONLY ]] || return 0
  xcrun simctl terminate "$UDID" com.example.xiangzhuan 2>/dev/null || true
  xcrun simctl launch "$UDID" com.example.xiangzhuan -scenePreview "clean $1 $2" >/dev/null
  sleep 9 # 烘好的图要多加载一会儿
  xcrun simctl io "$UDID" screenshot "$TMP/$1.png" >/dev/null 2>&1
}

for c in bo qiaoer li ru youer gilt jun; do shoot "censer.$c" "rough"; done
for p in cypress sandal agar amber jiangzhen; do shoot "incense.$p" "ready mold.ruyi"; done
# 彩香各配一块节日篆模。
shoot "incense.fireworks" "ready mold.yanhua"
shoot "incense.lamb" "ready mold.yang"
for t in ebony brass luodian marble enamel lotus; do shoot "turntable.$t" "rough show=turntable"; done
for t in plain bamboo ebony twist chain jade; do shoot "chopsticks.$t" "ready show=chopsticks"; done
for t in round fan begonia lotus celadon ginkgo; do shoot "tamper.$t" "ready show=tamper"; done
for t in goose crane brush pheasant peacock whisk; do shoot "feather.$t" "ready show=feather"; done
for t in round willow bamboo lotus shell gourd; do shoot "spoon.$t" "ready show=spoon"; done
for t in axe flat leaf ruyi moon bat; do shoot "shovel.$t" "ready show=shovel"; done

python3 - "$TMP" "$OUT" <<'PY'
import sys
from pathlib import Path
from PIL import Image
tmp, out = sys.argv[1:]
# 每一类：中心 x、中心 y、边长，都按屏幕宽度的比例算。
crops = dict(censer=(0.5, 0.89, 0.98), incense=(0.5, 0.835, 0.34), turntable=(0.5, 1.03, 0.96))
alone = {"incense.fireworks": (0.507, 0.88, 0.46), "incense.lamb": (0.503, 0.88, 0.40)}
failed = []
for shot in Path(tmp).glob("*.png"):
    cx, cy, size = alone.get(shot.stem) or crops.get(shot.name.split(".")[0], (0.5, 0.955, 0.70))
    im = Image.open(shot).convert("RGB")
    w = im.width
    box = [int(v * w) for v in (cx - size / 2, cy - size / 2, cx + size / 2, cy + size / 2)]
    # 模拟器太慢，场景还没亮就截了图：不要覆盖好的那张。
    if max(hi for _, hi in im.crop(box).getextrema()) < 60:
        failed.append(shot.stem)
        continue
    im.crop(box).resize((512, 512), Image.LANCZOS).save(f"{out}/thumb_{shot.stem}.jpg", quality=86)
if failed:
    sys.exit("这几张是黑的，请单独重拍：" + " ".join(sorted(failed)))
PY
rm -rf "$TMP"
echo "已拍好"
