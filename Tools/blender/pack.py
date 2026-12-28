"""把烘好的大图压小，放进 App。

    python3 Tools/blender/pack.py 烘好的目录 [XiangZhuan/Textures]

尺寸按屏幕上看得出来的细节定；起伏、粗糙度存成高质量 JPG，比 PNG 小三到八倍。
"""
import sys
from pathlib import Path

from PIL import Image, ImageFile

ImageFile.MAXBLOCK = 1 << 26        # 大图压缩时缓冲要够大，不然 PIL 会报错

SRC = Path(sys.argv[1])
OUT = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(__file__).resolve().parents[2] / "XiangZhuan" / "Textures"
# 名字：（缩到几分之一，JPG 质量）
MAPS = dict(
    bo_color=(1, 90), bo_rough=(1, 90), bo_normal=(1, 92), bo_metal=(1, 90), bo_ao=(1, 92), bo_bounce=(1, 92),
    ash_fine_color=(1, 90), ash_fine_normal=(1, 90), ash_fine_ao=(1, 92),
    loose_fine_color=(2, 90), loose_fine_normal=(2, 92),
    powder_fine_color=(2, 92), powder_fine_normal=(2, 92), burnt_fine_color=(2, 92), burnt_fine_normal=(2, 92),
    desk_gloss_rest=(1, 93), desk_gloss_work=(1, 93), desk_gloss_burn=(1, 93),
)
for name, (shrink, quality) in MAPS.items():
    found = next((p for p in (SRC / f"{name}.png", SRC / f"{name}.jpg") if p.exists()), None)
    if not found: continue
    i = Image.open(found).convert("RGB")
    if shrink > 1: i = i.resize((i.width // shrink, i.height // shrink), Image.LANCZOS)
    i.save(OUT / f"{name}.jpg", quality=quality, subsampling=0, optimize=True)
    print(name, i.size, (OUT / f"{name}.jpg").stat().st_size // 1024, "KB")
