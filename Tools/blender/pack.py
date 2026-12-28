"""把烘好的大图压小，放进 App。

    python3 Tools/blender/pack.py 烘好的目录 [XiangZhuan/Textures]

尺寸按屏幕上看得出来的细节定；起伏、粗糙度存成高质量 JPG，比 PNG 小三到八倍。
"""
import shutil
import sys
from pathlib import Path

from PIL import Image, ImageFile

ImageFile.MAXBLOCK = 1 << 26        # 大图压缩时缓冲要够大，不然 PIL 会报错

SRC = Path(sys.argv[1])
OUT = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(__file__).resolve().parents[2] / "XiangZhuan" / "Textures"
# 这几种颗粒铺得密，屏幕上一格不到五百个像素，缩一半看不出来。
HALF = ("loose_fine", "powder_fine", "burnt_fine")
# 满是细纹的几张，压狠一点也看不出来，不然一张就四兆多。
FINE = dict(ash_fine_normal=90, gilt_body_normal=80, gilt_body_color=84, gilt_body_rough=80)
QUALITY = dict(color=90, rough=90, metal=90)

for found in sorted(SRC.glob("*.png")) + sorted(SRC.glob("*.jpg")):
    if found.stem.endswith("_shade"):       # 要透明，只能是 PNG
        shutil.copy(found, OUT); continue
    i = Image.open(found).convert("RGB")
    if found.stem.startswith(HALF): i = i.resize((i.width // 2, i.height // 2), Image.LANCZOS)
    quality = FINE.get(found.stem) or QUALITY.get(found.stem.split("_")[-1], 92)
    i.save(OUT / f"{found.stem}.jpg", quality=quality, subsampling=0, optimize=True)
    print(found.stem, i.size, (OUT / f"{found.stem}.jpg").stat().st_size // 1024, "KB")
