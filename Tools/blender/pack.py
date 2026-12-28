"""把烘好的大图压小，放进 App。

    python3 Tools/blender/pack.py 烘好的目录 [XiangZhuan/Textures]

尺寸按屏幕上看得出来的细节定；起伏、粗糙度存成高质量 JPG，比 PNG 小三到八倍。
"""
import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFile, ImageFilter

ImageFile.MAXBLOCK = 1 << 26        # 大图压缩时缓冲要够大，不然 PIL 会报错

SRC = Path(sys.argv[1])
OUT = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(__file__).resolve().parents[2] / "XiangZhuan" / "Textures"
# 这几种颗粒铺得密，屏幕上一格不到五百个像素，缩一半看不出来。
HALF = ("loose_fine", "powder_fine", "burnt_fine")
# 满是细纹的几张，压狠一点也看不出来，不然一张就四兆多。
FINE = dict(ash_fine_normal=90, gilt_body_normal=80, gilt_body_color=84, gilt_body_rough=80)
QUALITY = dict(color=90, rough=90, metal=90)

# 瓷：App 里的光不会钻进釉里，同样的颜色出来比 Blender 暗、比 Blender 黄。差多少是对着出图量的，在这里补上。
LIFT = dict(ru=(1.20, 1.21, 1.18), li=(1.28, 1.26, 1.30), jun=(1.18, 1.18, 1.18), lotus=(1.12, 1.12, 1.12))


def glazed(i, style):
    """釉的颜色：一部分光在釉里走了两三毫米才出来，所以裂纹、铁点的边是化开的，颜色也淡。"""
    a = (np.asarray(i, "f4") / 255) ** 2.2
    w = i.width
    wide = Image.merge("RGB", [Image.fromarray((np.clip(a[..., k], 0, 1) * 255).astype("u1")).filter(ImageFilter.GaussianBlur(w * .0016)) for k in range(3)])
    a = (a * .60 + np.asarray(wide, "f4") / 255 * .40) * np.array(LIFT[style], "f4")
    a = np.where(a > .8, .8 + .2 * np.tanh((a - .8) / .2), a)         # 本来就亮的地方慢慢收住，不冲成死白
    return Image.fromarray((np.clip(a, 0, 1) ** (1 / 2.2) * 255 + .5).astype("u1"))


for found in sorted(SRC.glob("*.bin")): shutil.copy(found, OUT)
for found in sorted(SRC.glob("*.png")) + sorted(SRC.glob("*.jpg")):
    if found.stem.startswith("look_"): continue
    if found.stem.endswith(("_shade", "_alpha")):       # 要透明，只能是 PNG
        shutil.copy(found, OUT); continue
    i = Image.open(found).convert("RGB")
    if found.stem.startswith("kit_") and found.stem.split("_")[-1] in ("rough", "ao", "metal"):      # 只有一个数的，存成灰度，进了显存只占四分之一
        i.convert("L").save(OUT / f"{found.stem}.jpg", quality=88, optimize=True); continue
    if found.stem.startswith(HALF): i = i.resize((i.width // 2, i.height // 2), Image.LANCZOS)
    style, kind = "lotus" if found.stem.startswith("kit_turntable_lotus") else found.stem.split("_")[0], found.stem.split("_")[-1]
    if style in LIFT and kind == "color": i = glazed(i, style)
    quality = FINE.get(found.stem) or QUALITY.get(found.stem.split("_")[-1], 92)
    i.save(OUT / f"{found.stem}.jpg", quality=quality, subsampling=0, optimize=True)
    print(found.stem, i.size, (OUT / f"{found.stem}.jpg").stat().st_size // 1024, "KB")
