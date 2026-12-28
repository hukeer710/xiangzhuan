"""书案的木头：棕眼、木丝、年轮都看得清，明暗和原来那张一样。一格 72 厘米，四边接得上。

    python3 Tools/blender/wood.py 输出目录     （再用 pack.py 压小）

木纹横着走，所以横向 2048 就够，竖向要 4096 才看得见一根根木丝。
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(sys.argv[1]); H, W = 4096, 2048
rng = np.random.default_rng(33)
FY, FX = np.fft.fftfreq(H)[:, None] * H, np.fft.rfftfreq(W)[None] * W       # 一格里起伏几次


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)


def grain(across, along, beta=0.0, low=0.0):
    """顺着木纹拉长的噪声：横过木纹一格 across 次，顺着木纹 along 次。"""
    f = np.sqrt((FY / across) ** 2 + (FX / along) ** 2)
    spec = np.fft.rfft2(rng.standard_normal((H, W)).astype("f4")) * np.exp(-f ** 2) * np.maximum(f, .02) ** -beta * (f > low)
    x = np.fft.irfft2(spec, (H, W)).astype("f4"); return (x - x.mean()) / x.std()


def lin(*c): return np.array(c, "f4") ** 2.2
def mix(a, b, t): return a + (b - a) * t[..., None]


y = (np.arange(H, dtype="f4")[:, None] / H).repeat(W, 1)
warp = grain(5, 1.8, .8) * .030 + grain(24, 3.5, .6) * .0022 + grain(200, 9) * .0004
at = (y + warp) % 1
# 年轮：疏密、浓淡都不重复；早材到晚材慢慢变深，过了轮线一下子变浅。
line = np.sort(np.concatenate([[0], np.cumsum(rng.gamma(2.4, 1, 105))])); line /= line[-1]
k = np.clip(np.searchsorted(line, at) - 1, 0, len(line) - 2); inside = (at - line[k]) / (line[k + 1] - line[k])
dark = rng.uniform(.25, 1, len(line)); dark[-1] = dark[0]
ring = dark[k] * (smooth(.25, .97, inside) * smooth(1.0, .90, inside))
broad, streak = grain(9, 2, .6), grain(120, 3)
fibre, fine = grain(900, 26), grain(1900, 70)
where = smooth(-.9, 1.1, grain(40, 6))                                        # 棕眼有的地方密，有的地方疏
pore = smooth(1.75, 2.7, grain(1700, 75) + .35 * where + .25 * smooth(.6, .3, inside))
col = mix(np.broadcast_to(lin(.40, .262, .172), (H, W, 3)), lin(.215, .132, .086), np.clip(.20 + .70 * ring + .10 * streak, 0, 1))
col = mix(col, lin(.36, .205, .115), smooth(-.4, 1.8, broad) * .35)
col = col * (1 + .085 * fibre + .055 * fine + .07 * broad)[..., None]
col = mix(col, lin(.085, .050, .034), pore * .62)
# 平均亮度和原来那张对齐：书案的明暗是定好的，不能变。
old = np.asarray(Image.open(Path(__file__).resolve().parents[2] / "XiangZhuan/Textures/wood_color.jpg").convert("RGB"), "f4") / 255
col = np.clip(col, 0, 1); col *= (old ** 2.2).mean((0, 1)) / col.mean((0, 1))
Image.fromarray((np.clip(col, 0, 1) ** (1 / 2.2) * 255 + .5).astype("u1")).save(OUT / "desk_fine_color.png")
