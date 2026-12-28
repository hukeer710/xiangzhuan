"""香粉、香灰、松灰的颗粒贴图：真的一粒一粒排出来，每粒大小、颜色、高低都不同。四边接得上，可以平铺。

    python3 Tools/blender/powder.py 输出目录，再用 pack.py 压小
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[2] / "XiangZhuan" / "Textures"


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def noise(rng, n, lo, hi, beta=1.0):
    """循环的噪声，lo 到 hi 是一格里起伏几次。"""
    f = np.hypot(np.fft.fftfreq(n)[:, None] * n, np.fft.rfftfreq(n)[None] * n)
    spec = np.fft.rfft2(rng.standard_normal((n, n))) * np.where((f >= lo) & (f <= hi), np.maximum(f, 1) ** -beta, 0)
    x = np.fft.irfft2(spec, (n, n))
    return (x / x.std()).astype("f4")


def grains(rng, n, count, small, big):
    """撒 count 粒，每粒是一个小鼓包。返回高度（0 到 1）、每个像素属于哪一粒的随机数、离粒心多远。"""
    p, r, tag = rng.random((count, 2)) * n, (small + (big - small) * rng.random(count) ** 2.2) * n, rng.random(count).astype("f4")
    height, owner = np.zeros((n, n), "f4"), np.zeros((n, n), "f4")
    turn, flat, dent = rng.random(count) * np.pi, .55 + .45 * rng.random(count), rng.random((count, 2)) * 6.3
    for (y, x), radius, t, a, f, w in zip(p, r, tag, turn, flat, dent):
        k = int(radius) + 2
        ys, xs = np.arange(int(y) - k, int(y) + k + 1), np.arange(int(x) - k, int(x) + k + 1)
        v, u = ys[:, None] + .5 - y, xs[None] + .5 - x
        u, v = u * np.cos(a) + v * np.sin(a), (v * np.cos(a) - u * np.sin(a)) / f     # 有长有短，不是圆珠子
        round_ = np.arctan2(v, u)
        d = 1 - (u * u + v * v) / (radius * (.84 + .11 * np.sin(2 * round_ + w[0]) + .09 * np.sin(3 * round_ + w[1]))) ** 2
        bump = np.sqrt(np.maximum(d, 0)) * (radius / r.max())
        at = np.ix_(ys % n, xs % n)
        over = bump > height[at]                  # 几粒挨着时取最高的
        height[at] = np.where(over, bump, height[at]); owner[at] = np.where(over, t, owner[at])
    return height, owner


def lin(*c): return np.array(c, "f4") ** 2.2


def mix(a, b, t): return a * (1 - t[..., None]) + b * t[..., None]


def save(name, color, height, strength):
    c = np.clip(color, 0, 1) ** (1 / 2.2)
    Image.fromarray((c * 255 + .5).astype("u1")).save(OUT / f"{name}_color.jpg", quality=92)
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength
    dy = (np.roll(height, 1, 0) - np.roll(height, -1, 0)) * strength
    v = np.stack([-dx, -dy, np.ones_like(dx)], -1); v /= np.linalg.norm(v, axis=-1, keepdims=True)
    Image.fromarray(((v * .5 + .5) * 255 + .5).astype("u1")).save(OUT / f"{name}_normal.png")


def powder():
    """压实的香粉，一格 4 厘米。磨得不匀：细粉里夹着粗粒、浅色的木屑和深色的皮。颜色是灰度，用各种香去乘。"""
    rng = np.random.default_rng(7); n = 1024
    fine, a = grains(rng, n, 42000, .0025, .0052)     # 0.1 到 0.2 毫米
    bits, b = grains(rng, n, 1500, .0040, .0105)      # 0.2 到 0.4 毫米的粗粒
    lump = noise(rng, n, 5, 26, 1.0)
    h = fine * .55 + bits * 1.25 + lump * .10
    tone = .50 + .30 * a + .26 * fine + .05 * lump
    tone = np.where(bits > .12, np.where(b > .55, .92 + .35 * (b - .55), np.where(b < .28, .30 + .5 * b, tone * 1.02)), tone)
    tone *= .95 * (.62 + .38 * smooth(-.05, .40, fine + bits))   # 粒和粒之间的缝是暗的
    warm = np.stack([1 + .10 * (a - .5), np.ones_like(a), 1 - .16 * (a - .5)], -1)
    save("powder_fine", tone[..., None] * warm, h, 1.7)


def burnt():
    """香篆烧成的灰：粉粒的样子还在，只是白了、松了、酥了，有细裂纹和没烧尽的黑点。"""
    rng = np.random.default_rng(8); n = 1024
    fine, a = grains(rng, n, 30000, .0026, .0062)
    crack = 1 - smooth(0, .11, np.abs(noise(rng, n, 6, 60, .8)))
    lump = noise(rng, n, 5, 40, .9)
    tone = .70 + .12 * a + .16 * fine + .04 * lump
    col = lin(.86, .85, .83) * tone[..., None]
    col = mix(col, lin(.42, .40, .39), crack * .55)
    col = mix(col, lin(.20, .18, .17), ((a > .985) & (fine > .1)).astype("f4") * .8)
    save("burnt_fine", col, fine * .6 + lump * .22 - crack * .5, 2.6)


def loose():
    """拨松的香灰，一格 10 厘米：细得像面粉，自己抱成大大小小的软团，团和团之间陷下去。"""
    rng = np.random.default_rng(9); n = 2048
    dust = noise(rng, n, 200, 900, .2)
    clod, a = grains(rng, n, 15000, .0030, .0150)      # 半毫米到一毫米半的软团
    crumb, b = grains(rng, n, 9000, .0015, .0050)
    soft = noise(rng, n, 5, 60, 1.1)
    body = smooth(0, .75, clod + .10 * dust)          # 团的边是毛的
    h = body * 2.6 + crumb * 1.0 + soft * 1.1 + dust * .16
    tone = .80 + .12 * body + .05 * crumb + .02 * soft + .015 * dust
    col = lin(.83, .81, .775) * tone[..., None]
    col = mix(col, lin(.40, .37, .345), ((b > .975) & (crumb > .06)).astype("f4") * .7)
    save("loose_fine", col, h, 1.15)


for f in (powder, burnt, loose): f()
