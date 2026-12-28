"""香粉、香灰、松灰的颗粒贴图：真的一粒一粒排出来，每粒大小、颜色、高低都不同。四边接得上，可以平铺。

    python3 Tools/blender/powder.py 输出目录 [只做哪几种]，再用 pack.py 压小；skirt、ember 直接输出到 Textures（ember 要在 burnt 之后做）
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


BURNT = (.745, .705, .655)      # 烧成的灰：木头粉烧出来的，浅灰偏褐，比底下洗过、筛过的白灰略深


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
    """香篆烧成的灰：香粉有多细，灰只会更细。又松又酥，比底下压平的灰深一点、暖一点，只有很浅的细裂纹。"""
    rng = np.random.default_rng(8); n = 1024
    fine, a = grains(rng, n, 70000, .0014, .0036)     # 0.06 到 0.14 毫米，比香粉的粒细
    crack = 1 - smooth(0, .07, np.abs(noise(rng, n, 5, 40, 1.0)))
    lump = noise(rng, n, 4, 30, 1.2)
    tone = .84 + .10 * a + .13 * fine + .022 * lump
    col = lin(*BURNT) * tone[..., None]
    col = mix(col, lin(.50, .47, .44), crack * .30)
    save("burnt_fine", col, fine * .55 + lump * .16 - crack * .22, 1.9)


def ember():
    """火线那一小段，从灰过渡到粉。粉那头照旧，灰那头换成和 burnt 一样的颜色和细粒，接上看不出缝。"""
    here = Path(__file__).resolve().parents[2] / "XiangZhuan" / "Textures"
    burnt = np.asarray(Image.open(here / "burnt_fine_color.jpg").convert("RGB"), "f4") / 255
    goal = (burnt ** 2.2).mean((0, 1))
    for wood in ("sandal", "agar", "cypress", "amber", "jiangzhen"):
        c = (np.asarray(Image.open(here / f"ember_{wood}.jpg").convert("RGB"), "f4") / 255) ** 2.2
        h, w = c.shape[:2]
        rng = np.random.default_rng(11)
        g = .8 * noise(rng, w, 60, 400, .3)[:h] + .6 * noise(rng, w, 4, 40, 1.0)[:h]
        ash = goal * (1 + .06 * g)[..., None]
        t = smooth(.52, .28, (np.arange(w) + .5) / w)[None].repeat(h, 0)     # 0.28 以前全是灰
        near = c * (1 + (goal / c[:, : w // 5].mean((0, 1)) - 1) * smooth(.70, .30, (np.arange(w) + .5) / w)[None, :, None])
        out = np.clip(mix(near, ash, t), 0, 1) ** (1 / 2.2)
        Image.fromarray((out * 255 + .5).astype("u1")).save(OUT / f"ember_{wood}_fine.jpg", quality=93)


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
    col = lin(.905, .895, .88) * tone[..., None]
    col = mix(col, lin(.55, .53, .51), ((b > .99) & (crumb > .06)).astype("f4") * .45)
    save("loose_fine", col, h, 1.15)


def satin():
    """篆模板面的车床纹，一格 20 厘米：一圈圈的细丝，圆心在格子的角上。只要粗糙度和起伏，颜色和光带由 App 给。"""
    rng = np.random.default_rng(5); n = 2048
    c = ((np.arange(n) + .5) / n + .5) % 1 - .5
    x, y = np.meshgrid(c, c); r = np.hypot(x, y)
    def rings(v): return np.interp(r * n, np.arange(n), v[:n]).astype("f4")
    line = rings(rng.standard_normal(n)); line *= .75 + .25 * noise(rng, n, 2, 12, .8)      # 每一圈不是从头到尾一样深
    broad = rings(np.convolve(rng.standard_normal(n + 60), np.hanning(41), "same")); broad /= broad.std()
    h = noise(rng, n, 3, 9, 1.2)
    def unit(dx, dy, slope): k = slope / np.sqrt((dx ** 2 + dy ** 2).mean()); return dx * k, dy * k
    wx, wy = unit((np.roll(h, -1, 1) - np.roll(h, 1, 1)) * .5, (np.roll(h, 1, 0) - np.roll(h, -1, 0)) * .5, .018)      # 板子没有绝对平的
    lx, ly = unit(x / np.maximum(r, 1e-4) * line, -y / np.maximum(r, 1e-4) * line, .045)
    rough = .41 + .015 * np.clip(line, -2, 2) + .015 * broad + .019 * noise(rng, n, 3, 40, 1.4)
    Image.fromarray((np.clip(rough, 0, 1) * 255 + .5).astype("u1")).save(OUT / "kit_mold_rough.png")
    v = np.stack([-wx - lx, -wy - ly, np.ones_like(x)], -1); v /= np.linalg.norm(v, axis=-1, keepdims=True)
    Image.fromarray(((v * .5 + .5) * 255 + .5).astype("u1")).save(OUT / "kit_mold_normal.png")


def skirt():
    """粉脊脚下的一条：越往外越稀的细粉，和贴着灰面的暗影。横着是沿粉脊走，左右接得上；竖着 0 和 1 是最外面。

    粉脊的脚在离正中 0.65 处（见 IncenseScene 里 skirt 的宽度）。
    """
    rng = np.random.default_rng(10); n = 1024; h = 256
    g, a = grains(rng, n, 30000, .0022, .0060)
    away = np.abs((np.arange(h) + .5) / h * 2 - 1)[:, None]
    past = np.maximum(away - .60, 0)
    drift = noise(rng, n, 2, 14, .8)[:h] * .022              # 有的地方掉得多一点
    density = np.exp(-np.maximum(past + drift * smooth(0, .05, past), 0) / .070) * smooth(1, .86, away)
    dust = smooth(-.12, .12, density - a[:h]) * smooth(.02, .16, g[:h])
    dust = np.maximum(dust, smooth(.10, .0, past) * .85)
    tone = (.52 + .30 * a[:h] + .20 * g[:h])[..., None].repeat(3, -1)
    rgba = np.concatenate([np.clip(tone, 0, 1) ** (1 / 2.2), dust[..., None]], -1)
    Image.fromarray((np.clip(rgba, 0, 1) * 255 + .5).astype("u1")).save(OUT / "skirt_dust.png", optimize=True)
    shade = np.exp(-(past / .15) ** 1.3) * smooth(1, .80, away) * .46
    flat = np.concatenate([np.ones((h, 8, 3)), np.repeat(shade[..., None], 8, 1)], -1)
    Image.fromarray((flat * 255 + .5).astype("u1")).save(OUT / "skirt_shade.png", optimize=True)


todo = dict(powder=powder, burnt=burnt, loose=loose, skirt=skirt, ember=ember, satin=satin)
for name in sys.argv[2:] or todo: todo[name]()
