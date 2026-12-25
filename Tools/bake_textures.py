#!/usr/bin/env python3
"""烘焙香篆场景用的全部贴图，写到 XiangZhuan/Textures。

用法（在项目根目录）：python3 Tools/bake_textures.py [名字 ...]
不带参数时全部重做；带名字只做那几组，例如：python3 Tools/bake_textures.py gilt ember

约定：
- 颜色先在线性空间里算，存盘时再转 sRGB。
- 法线贴图 x 向右、y 向上（图片第一行是 v = 1）。
- 炉身贴图横向绕炉一圈，纵向从炉底（下）到炉颈（上）。
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parent.parent / "XiangZhuan" / "Textures"
rng = np.random.default_rng(20261224)


# ---------- 工具 ----------

def lin(r, g, b):
    """sRGB 0...1 → 线性。"""
    c = np.array([r, g, b], np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def save_color(name, img, quality=90):
    img = np.clip(img, 0, 1)
    s = np.where(img <= 0.0031308, img * 12.92, 1.055 * img ** (1 / 2.4) - 0.055)
    Image.fromarray((s * 255 + 0.5).astype(np.uint8)).save(OUT / f"{name}.jpg", quality=quality, subsampling=0)


def save_gray(name, img):
    Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)).save(OUT / f"{name}.png", optimize=True)


def save_normal(name, h, strength):
    """高度图 → 法线。strength：高度 1 对应多少个像素。上下左右都按循环处理。"""
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * strength
    dy = -(np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * strength
    n = np.stack([-dx, -dy, np.ones_like(h)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    Image.fromarray(((n * 0.5 + 0.5) * 255 + 0.5).astype(np.uint8)).save(OUT / f"{name}.png", optimize=True)


def noise(h, w, lo, hi, beta=1.0, stretch=(1.0, 1.0)):
    """无缝噪声：只保留每张图 lo...hi 个周期的频率，能量按 f^-beta 衰减。结果约在 -1...1。"""
    fy = np.fft.fftfreq(h)[:, None] * h * stretch[0]
    fx = np.fft.rfftfreq(w)[None, :] * w * stretch[1]
    f = np.sqrt(fy ** 2 + fx ** 2)
    amp = np.where((f >= lo) & (f <= hi), np.maximum(f, 1e-6) ** -beta, 0)
    spec = np.fft.rfft2(rng.standard_normal((h, w))) * amp
    n = np.fft.irfft2(spec, (h, w)).astype(np.float32)
    return n / (n.std() * 2.5 + 1e-9)


def blur(img, sigma):
    h, w = img.shape
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.rfftfreq(w)[None, :]
    g = np.exp(-2 * (np.pi * sigma) ** 2 * (fx ** 2 + fy ** 2))
    return np.fft.irfft2(np.fft.rfft2(img) * g, (h, w)).astype(np.float32)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    t = t[..., None] if np.ndim(t) == 2 and np.ndim(a) != 2 else t
    return a * (1 - t) + b * t


def grid(h, w):
    """u 向右 0...1，v 向上 0...1。"""
    v, u = np.mgrid[0:h, 0:w].astype(np.float32)
    return (u + 0.5) / w, 1 - (v + 0.5) / h


def sample(img, x, y):
    """循环取样（双线性）。"""
    h, w = img.shape
    x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
    fx, fy = x - x0, y - y0
    g = lambda yy, xx: img[yy % h, xx % w]
    return ((g(y0, x0) * (1 - fx) + g(y0, x0 + 1) * fx) * (1 - fy)
            + (g(y0 + 1, x0) * (1 - fx) + g(y0 + 1, x0 + 1) * fx) * fy)


# ---------- 桌面 ----------

def wood():
    """深色胡桃木，纹理沿 u 方向。覆盖约 0.6 米见方。"""
    n = 2048
    u, v = grid(n, n)
    # 山形纹：缓慢的大起伏叠上细小的抖动。
    warp = noise(n, n, 1, 4, 1.8, (1, 1.9)) * 0.11 + noise(n, n, 5, 40, 1.5, (1, 9)) * 0.004
    y = v + warp
    # 年轮的深浅各不相同：用一条循环的随机曲线查表，疏密、浓淡都不重复。
    m = 4096
    f = np.fft.rfftfreq(m) * m
    def curve(lo, hi, beta):
        spec = np.fft.rfft(rng.standard_normal(m)) * np.where((f >= lo) & (f <= hi), np.maximum(f, 1) ** -beta, 0)
        c = np.fft.irfft(spec, m)
        return c / (c.std() * 2.5)
    rings = 0.62 * curve(6, 60, 0.5) + 0.38 * curve(40, 260, 0.3)
    at = (y - np.floor(y)) * m
    i = np.floor(at).astype(int) % m
    k = at - np.floor(at)
    ring = (rings[i] * (1 - k) + rings[(i + 1) % m] * k).astype(np.float32)
    fibre = noise(n, n, 60, 1000, 0.45, (1, 30))
    pores = smooth(0.70, 1.10, noise(n, n, 120, 1000, 0.1, (1, 22)))
    broad = noise(n, n, 1, 6, 1.3, (1, 2.5))
    a, b, c = lin(0.365, 0.24, 0.16), lin(0.225, 0.14, 0.092), lin(0.11, 0.068, 0.045)
    col = mix(np.broadcast_to(a, (n, n, 3)), b, np.clip(0.42 + 0.60 * ring, 0, 1))
    col = col * (1 + 0.12 * fibre + 0.16 * broad)[..., None]
    col = mix(col, c, pores * 0.50)
    save_color("wood_color", col, 88)
    save_normal("wood_normal", -pores * 0.9 + fibre * 0.16 - ring * 0.05, 0.55)
    save_gray("wood_rough", 0.44 + 0.06 * fibre + 0.18 * pores + 0.05 * ring + 0.05 * broad)


# ---------- 香灰、香粉 ----------

def ash():
    """压平的香灰，覆盖整个炉口。有细颗粒，还有灰押一下下转着压出来的扇形浅痕。"""
    n = 2048
    u, v = grid(n, n)
    x, y = u * 2 - 1, v * 2 - 1
    r, a = np.hypot(x, y), np.arctan2(y, x)
    fine = noise(n, n, 120, 480, 0.6)
    mid = noise(n, n, 12, 120, 1.0)
    # 灰押的压痕：一圈 26 下，每下边缘留一道极浅的棱。
    k = 26
    t = (a / (2 * np.pi) + 0.018 * np.sin(r * 5)) * k
    t = t - np.floor(t)
    press = smooth(0.0, 0.28, t) * (1 - smooth(0.28, 1.0, t)) - 0.5
    press *= smooth(0.10, 0.30, r) * (1 - smooth(0.90, 0.99, r))
    arcs = 0.12 * np.sin(r * 150 + 2 * mid) * smooth(0.2, 0.5, r)
    height = fine * 0.55 + mid * 0.9 + press * 5.0 + arcs * 1.2
    save_normal("ash_normal", height, 1.0)
    base = lin(0.785, 0.775, 0.755)
    speck = smooth(0.95, 1.3, noise(n, n, 200, 900, 0.0))
    col = base * (1 + 0.05 * fine + 0.055 * mid + 0.018 * press)[..., None]
    col = mix(col, lin(0.45, 0.42, 0.39), speck * 0.5)
    save_color("ash_color", col, 90)


def loose():
    """没压过的松灰：细绒绒的粉，间或有几粒没筛开的小块。没有裂纹。"""
    n = 1024
    fluff = noise(n, n, 10, 90, 1.1)
    fine = noise(n, n, 90, 420, 0.5)
    lumps = smooth(0.85, 1.35, noise(n, n, 30, 120, 0.3))
    col = lin(0.80, 0.785, 0.76) * (0.97 + 0.05 * fluff + 0.05 * fine + 0.06 * lumps)[..., None]
    col = mix(col, lin(0.47, 0.44, 0.41), smooth(1.05, 1.35, noise(n, n, 120, 480, 0.0)) * 0.45)
    save_color("loose_color", col, 91)
    save_normal("loose_normal", fluff * 1.0 + fine * 0.85 + lumps * 1.3, 1.7)


def grains(n, lo, hi, sharp):
    """颗粒：把噪声的亮处压成一粒粒小鼓包。"""
    a = noise(n, n, lo, hi, 0.0)
    b = noise(n, n, lo * 0.5, hi * 0.5, 0.0)
    return smooth(-0.8, sharp, a) * 0.65 + smooth(-0.6, 0.9, b) * 0.35


def powder():
    """香粉颗粒（灰度，用各种香的颜色去乘），一格 4 厘米。烧过的灰用另一张。"""
    n = 512
    g = grains(n, 45, 110, 0.7)
    dark = smooth(0.9, 1.3, noise(n, n, 30, 90, 0.0))
    light = smooth(0.95, 1.3, noise(n, n, 40, 110, 0.0))
    tone = 0.62 + 0.40 * g + 0.30 * light - 0.35 * dark
    save_color("powder_color", np.repeat(tone[..., None], 3, 2), 92)
    save_normal("powder_normal", g + 0.35 * noise(n, n, 6, 30, 0.8), 2.6)

    # 香篆烧成的灰：偏白、松脆，横着有细裂纹。
    g2 = grains(n, 40, 120, 0.8)
    crack = np.abs(noise(n, n, 8, 60, 0.8, (2.2, 0.8)))
    crack = 1 - smooth(0.0, 0.10, crack)
    tone = 0.80 + 0.16 * g2 + 0.10 * noise(n, n, 3, 20, 1)
    col = lin(0.83, 0.815, 0.79) * tone[..., None]
    col = mix(col, lin(0.38, 0.36, 0.345), crack * 0.55)
    save_color("burnt_color", col, 92)
    save_normal("burnt_normal", g2 * 0.7 - crack * 1.0, 2.0)


# 四种香粉的颜色，要和 Appearance.powder 保持一致。
POWDERS = {
    "cypress": (0.56, 0.41, 0.28),
    "sandal": (0.64, 0.31, 0.19),
    "agar": (0.30, 0.205, 0.145),
    "amber": (0.74, 0.54, 0.27),
}


def ember():
    """火线经过的一小段（3.2 厘米）。左边是烧完的灰，右边是没烧到的香粉。"""
    h, w = 128, 1024
    u, v = grid(h, w)
    n1 = noise(h, w, 4, 60, 0.7, (1.0, 0.25))
    n2 = noise(h, w, 30, 300, 0.2, (1.0, 0.25))
    s = u + 0.018 * n1 - 0.02 * (1 - np.abs(v * 2 - 1)) + 0.02   # 火线中间略靠前
    tone = 0.80 + 0.12 * n2
    ash_c = lin(0.83, 0.815, 0.79) * tone[..., None]
    grey, char = lin(0.40, 0.375, 0.36), lin(0.055, 0.045, 0.042)
    for name, rgb in POWDERS.items():
        powder_c = lin(*rgb) * (0.80 + 0.22 * n2)[..., None]
        col = mix(ash_c, grey, smooth(0.30, 0.62, s + 0.03 * n1))
        col = mix(col, char, smooth(0.55, 0.74, s + 0.05 * n2))
        col = mix(col, powder_c * 0.35, smooth(0.845, 0.87, s))
        col = mix(col, powder_c, smooth(0.865, 0.95, s))
        save_color(f"ember_{name}", col, 93)
    # 自发光：前沿一道橙黄，后面是灰缝里透出的暗红。
    front = np.exp(-((s - 0.815) / 0.030) ** 2)
    coal = smooth(0.62, 0.80, s) * (1 - smooth(0.82, 0.85, s)) * smooth(-0.45, 0.55, n1 + 0.7 * n2)
    tail = smooth(0.42, 0.66, s) * (1 - smooth(0.66, 0.80, s)) * smooth(0.55, 1.15, n1 + 0.6 * n2)
    e = (front * (0.75 + 0.35 * n2))[..., None] * np.array([1.0, 0.33, 0.045]) \
        + coal[..., None] * np.array([0.80, 0.13, 0.018]) + tail[..., None] * np.array([0.34, 0.035, 0.005])
    save_color("ember_glow", e.astype(np.float32), 94)


# ---------- 炉身 ----------

W, H = 2048, 512   # 炉身贴图：绕一圈 × 炉底到炉颈


def bronze():
    """宣铜：栗壳色的皮，摩挲久了的地方透出底下的铜色，低凹处发暗。绕炉一圈重复两次。"""
    h, w = 1024, 2048
    u, v = grid(h, w)
    st = (1.0, 0.62)
    cloud = noise(h, w, 1, 9, 1.3, st)
    mid = noise(h, w, 10, 90, 1.0, st)
    fine = noise(h, w, 90, 480, 0.4, st)
    pits = smooth(0.95, 1.35, noise(h, w, 60, 300, 0.2, st))
    deep, warm, gold = lin(0.33, 0.245, 0.185), lin(0.53, 0.415, 0.315), lin(0.80, 0.66, 0.47)
    col = mix(np.broadcast_to(deep, (h, w, 3)), warm, np.clip(0.55 + 0.26 * cloud + 0.20 * mid + 0.06 * fine, 0, 1))
    belly = np.exp(-((v - 0.60) / 0.15) ** 2)
    wear = np.clip(0.50 * belly * (0.8 + 0.4 * mid) + 0.28 * smooth(0.2, 1.2, cloud + 0.6 * mid + 0.3 * fine), 0, 1)
    col = mix(col, gold, wear * 0.55)
    col = mix(col, lin(0.17, 0.12, 0.09), pits * 0.55)
    save_color("bronze_color", col, 91)
    save_gray("bronze_rough", 0.36 - 0.10 * wear + 0.035 * mid + 0.03 * fine + 0.18 * pits)
    save_normal("bronze_normal", mid * 0.5 + fine * 0.10 - pits * 0.45, 0.5)


def crackle(h, w, cells, seed):
    """开片：循环的泰森多边形边界，带一点弯。"""
    r = np.random.default_rng(seed)
    aspect = w / h
    px, py = r.random(cells) * aspect, r.random(cells)
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32) / h
    xs = xs + noise(h, w, 3, 24, 1.0, (1, h / w)) * 0.012
    ys = ys + noise(h, w, 3, 24, 1.0, (1, h / w)) * 0.012
    d1 = np.full((h, w), 9.0, np.float32)
    d2 = d1.copy()
    for cx, cy in zip(px, py):
        dx = np.abs(xs - cx)
        dx = np.minimum(dx, np.abs(aspect - dx))
        dy = np.abs(ys - cy)
        dy = np.minimum(dy, np.abs(1 - dy))
        d = np.sqrt(dx * dx + dy * dy)
        near = d < d1
        d2 = np.where(near, d1, np.minimum(d2, d))
        d1 = np.where(near, d, d1)
    return d2 - d1


def fenqing():
    """龙泉粉青釉：像玉一样匀净，只有极淡的深浅和几处釉泡。绕炉一圈重复两次。"""
    u, v = grid(H, W)
    st = (1.0, 0.25)
    cloud = noise(H, W, 1, 10, 1.4, st)
    speck = smooth(1.0, 1.4, noise(H, W, 60, 250, 0.1, st))
    pale, jade, deep = lin(0.69, 0.80, 0.72), lin(0.56, 0.71, 0.625), lin(0.43, 0.59, 0.515)
    col = mix(np.broadcast_to(jade, (H, W, 3)), pale, np.clip(0.30 + 0.45 * cloud, 0, 1))
    # 靠下的地方釉积得厚，颜色深一点。
    col = mix(col, deep, 0.45 * (1 - smooth(0.05, 0.55, v)))
    col = mix(col, lin(0.75, 0.83, 0.76), speck * 0.25)
    save_color("fenqing_color", col, 92)


def ru():
    """汝窑天青釉：蓝里带一点灰，满是蝉翼一样的细开片。绕炉一圈重复三次。"""
    n = 1024
    cloud = noise(n, n, 1, 8, 1.4)
    big = 1 - smooth(0.0, 0.0050, crackle(n, n, 90, 21))
    small = 1 - smooth(0.0, 0.0038, crackle(n, n, 420, 22))
    base, pale, grey = lin(0.565, 0.70, 0.715), lin(0.66, 0.775, 0.775), lin(0.52, 0.64, 0.655)
    col = mix(np.broadcast_to(base, (n, n, 3)), pale, np.clip(0.35 + 0.5 * cloud, 0, 1))
    col = mix(col, grey, smooth(0.3, 1.2, -cloud) * 0.6)
    col = mix(col, lin(0.40, 0.42, 0.38), big * 0.42)
    col = mix(col, lin(0.47, 0.54, 0.53), small * 0.30)
    save_color("ru_color", col, 92)


# 缠枝纹的一个循环：一条波状主茎，两朵宝相花一正一反。毫米。
VINE_W, VINE_H = 126.0, 85.0


class Relief:
    """錾出来的浮雕：一笔一笔叠上圆鼓鼓的线条和花瓣，取最高处。单位毫米。"""

    def __init__(self, n):
        self.n = n
        self.sx, self.sy = n / VINE_W, n / VINE_H
        self.h = np.zeros((n, n), np.float32)

    def window(self, x, y, r):
        """(x, y) 周围 r 毫米内的像素：下标（横向循环）和相对坐标。"""
        i = np.arange(int(np.floor((x - r) * self.sx)), int(np.ceil((x + r) * self.sx)) + 1)
        j = np.arange(max(int(np.floor((VINE_H - y - r) * self.sy)), 0), min(int(np.ceil((VINE_H - y + r) * self.sy)) + 1, self.n))
        dx = (i + 0.5) / self.sx - x
        dy = VINE_H - (j + 0.5) / self.sy - y
        return np.ix_(j, i % self.n), dx[None, :], dy[:, None]

    def dome(self, x, y, r, height):
        at, dx, dy = self.window(x, y, r)
        d = np.sqrt(np.clip(1 - (dx * dx + dy * dy) / (r * r), 0, 1)) * height
        self.h[at] = np.maximum(self.h[at], d)

    def stroke(self, pts, radii, lift=1.0):
        """沿折线拖一个圆头：粗细跟着 radii 变，越粗越高。"""
        pts = np.asarray(pts, np.float32)
        for (x, y), r in zip(pts, radii):
            if r > 0.12:
                self.dome(x, y, r, min(r * 0.62, 1.5) * lift)

    def lobe(self, x, y, angle, length, width, curl):
        """一片逗号形的叶瓣：根细、肚圆、尖上卷。"""
        t = np.linspace(0, 1, 56)
        a = angle + curl * t ** 1.4
        step = length / len(t)
        px = x + np.cumsum(np.cos(a)) * step
        py = y + np.cumsum(np.sin(a)) * step
        self.stroke(np.stack([px, py], 1), width * (0.20 + 0.80 * np.sin(np.pi * t ** 0.80)) * (1 - 0.35 * t))

    def leaf(self, x, y, angle, size, turn):
        """卷草叶：一片主瓣，背上错落三片小瓣，都往同一边卷。"""
        self.lobe(x, y, angle, size, size * 0.150, turn * 1.7)
        for k, (at, spread, scale) in enumerate(((0.10, 1.05, 0.50), (0.30, 0.95, 0.52), (0.50, 0.85, 0.44))):
            a = angle + turn * 1.7 * at ** 1.4 * 0.6
            self.lobe(x + np.cos(a) * size * at, y + np.sin(a) * size * at, a - turn * spread, size * scale, size * 0.105, turn * 1.5)

    def petal(self, cx, cy, angle, inner, outer, width, height):
        """花瓣：中间凹、边上起棱，尖端微微分成两半。"""
        at, dx, dy = self.window(cx, cy, outer + 1)
        r = dx * np.cos(angle) + dy * np.sin(angle)
        s = -dx * np.sin(angle) + dy * np.cos(angle)
        t = np.clip((r - inner) / (outer - inner), 0, 1)
        half = width * np.sin(np.pi * np.clip(t, 0, 1) ** 1.35 * 0.86 + 0.42) ** 0.8
        notch = 0.10 * (outer - inner) * np.exp(-(s / (width * 0.22)) ** 2)
        d = np.minimum(half - np.abs(s), np.minimum(r - inner + 0.6, outer - notch - r))
        inside = smooth(0.0, 0.35, d)
        rim = np.exp(-((d - 0.55) / 0.42) ** 2)
        vein = np.exp(-(s / 0.28) ** 2) * smooth(0.0, 0.2, t) * (1 - smooth(0.55, 0.8, t))
        body = inside * (0.45 + 0.55 * rim + 0.22 * vein + 0.12 * t) * height
        self.h[at] = np.maximum(self.h[at], body)

    def flower(self, cx, cy, r):
        for i in range(8):
            self.petal(cx, cy, (i + 0.5) * np.pi / 4, r * 0.45, r, r * 0.33, 1.0)
        for i in range(8):
            self.petal(cx, cy, i * np.pi / 4, r * 0.22, r * 0.70, r * 0.235, 1.5)
        self.dome(cx, cy, r * 0.25, 1.9)
        for i in range(7):
            a = i * 2 * np.pi / 7
            self.dome(cx + np.cos(a) * r * 0.155, cy + np.sin(a) * r * 0.155, r * 0.062, 2.35)
        self.dome(cx, cy, r * 0.075, 2.6)


def vines(n):
    """画半个循环，再转 180° 叠上去：花一正一反，主茎首尾相接。"""
    k = Relief(n)
    mid, amp = VINE_H / 2, 21.0
    t = np.linspace(0, 1, 900)
    k.stroke(np.stack([t * VINE_W, mid + amp * np.sin(2 * np.pi * t)], 1), np.full(900, 1.55))
    cx, cy = VINE_W / 4, mid - 8.5
    # 从主茎分出一枝，从花下面绕过去，托住花，末端卷起来。
    q = np.linspace(0, 1, 520)
    a = np.radians(146 + 300 * q)
    rad = 27.5 - 9.5 * q ** 2.4
    branch = np.stack([cx + rad * np.cos(a) * 1.06, cy + rad * np.sin(a)], 1)
    k.stroke(branch, 1.35 - 0.55 * q)
    k.flower(cx, cy, 16.0)
    for at, size, side in ((0.13, 15, 1), (0.28, 18, 1), (0.43, 18, 1), (0.57, 17, 1), (0.71, 12, 1),
                           (0.20, 9, -1), (0.37, 9, -1), (0.54, 8, -1)):
        x, y = branch[int(at * 519)]
        heading = a[int(at * 519)] + np.pi / 2
        k.leaf(x, y, heading - 0.75 * side, size, side)
    # 主茎弯背上往外长的叶。
    for at, size, turn in ((0.10, 19, -1), (0.20, 17, -1), (0.30, 17, 1), (0.40, 18, 1)):
        x, y = at * VINE_W, mid + amp * np.sin(2 * np.pi * at)
        slope = np.arctan2(amp * 2 * np.pi / VINE_W * np.cos(2 * np.pi * at), 1)
        k.leaf(x, y, slope + (0.85 if turn < 0 else np.pi - 0.85), size, turn)
    return np.maximum(k.h, k.h[::-1, ::-1])


def gilt():
    """鎏金：鱼子地上錾缠枝宝相花。绕炉一圈重复五次。凸处金亮，凹处发红发暗。"""
    n = 1024
    u, v = grid(n, n)
    vine = blur(vines(n), 1.6)
    solid = smooth(0.10, 0.45, vine)
    X, Y = u * VINE_W, v * VINE_H
    # 鱼子地：密排的小圆珠，每颗 1.5 毫米。
    cols, rows = 84, 64
    ox, oy = X / VINE_W * cols, Y / VINE_H * rows
    row = np.floor(oy)
    ox = ox + (row % 2) * 0.5
    fx, fy = (ox - np.floor(ox) - 0.5), (oy - row - 0.5)
    bead = np.sqrt(np.clip(1 - (fx * fx + fy * fy) / 0.20, 0, 1))
    clear = 1 - smooth(0.0, 0.14, blur(solid, 5.0))          # 纹样四周留一圈平地，轮廓才利落
    ground = bead * 0.42 * (0.12 + 0.88 * clear)
    border = np.exp(-((Y - 2.2) / 0.8) ** 2) * 1.1 + np.exp(-((VINE_H - Y - 2.2) / 0.8) ** 2) * 1.1
    height = np.maximum(vine, border) + ground * (1 - solid)
    fine = noise(n, n, 60, 400, 0.4)
    wear = noise(n, n, 2, 26, 1.0)
    # 每毫米高差 → 斜率。横竖的像素密度不同，分开算。
    hx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.5 * n / VINE_W
    hy = -(np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 0.5 * n / VINE_H
    nrm = np.stack([-hx * 0.8, -hy * 0.8, np.ones_like(hx)], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    Image.fromarray(((nrm * 0.5 + 0.5) * 255 + 0.5).astype(np.uint8)).save(OUT / "gilt_normal.png", optimize=True)
    high = np.clip(np.maximum(vine, border) / 1.3, 0, 1)
    hollow = np.clip((blur(height, 7) - height) * 1.1, 0, 1)  # 比四周低的地方积了旧色
    low, gold, bright = lin(0.56, 0.36, 0.20), lin(0.94, 0.78, 0.50), lin(1.0, 0.90, 0.68)
    col = mix(np.broadcast_to(low, (n, n, 3)), gold, np.clip(0.18 + solid * 0.75 + ground * 1.3 - hollow * 0.9, 0, 1))
    col = mix(col, bright, smooth(0.55, 1.0, high) * 0.7)
    col = mix(col, lin(0.62, 0.34, 0.19), smooth(0.8, 1.4, wear + 0.3 * fine) * 0.35)
    save_color("gilt_color", col, 91)
    save_gray("gilt_rough", 0.46 - 0.19 * high + 0.10 * hollow + 0.03 * fine + 0.04 * wear)


# ---------- 模具、灰押 ----------

def metal():
    """拉丝黄铜：手工磨出的细划痕，带一点指印似的暗斑。给铜模和铜灰押用。"""
    n = 1024
    hair = noise(n, n, 60, 500, 0.2, (1, 40))
    hair2 = noise(n, n, 60, 500, 0.2, (9, 1))
    smudge = noise(n, n, 1, 14, 1.2)
    col = lin(0.89, 0.74, 0.50) * (1 + 0.07 * hair + 0.12 * smudge)[..., None]
    col = mix(col, lin(0.52, 0.38, 0.24), smooth(0.45, 1.3, smudge + 0.25 * hair2) * 0.6)
    save_color("brass_color", col, 91)
    save_gray("brass_rough", 0.31 + 0.05 * hair + 0.12 * smudge)
    save_normal("brass_normal", hair * 0.35 + hair2 * 0.15, 0.6)


def bamboo():
    """老竹：纵向的细维管束，颜色发蜜。"""
    n = 512
    fibre = noise(n, n, 20, 250, 0.4, (30, 1))
    dots = smooth(0.7, 1.2, noise(n, n, 40, 250, 0.1, (14, 1)))
    broad = noise(n, n, 1, 8, 1.0, (4, 1))
    col = lin(0.80, 0.59, 0.33) * (1 + 0.10 * fibre + 0.10 * broad)[..., None]
    col = mix(col, lin(0.42, 0.25, 0.12), dots * 0.55)
    save_color("bamboo_color", col, 91)
    save_normal("bamboo_normal", fibre * 0.4 - dots * 0.5, 0.8)


def feather():
    """羽尘：一片白羽。图的上端是羽尖，中间是羽轴，两边羽枝斜着向上长，边上有几处裂口。"""
    h, w = 1024, 256
    u, v = grid(h, w)
    x = u * 2 - 1                      # -1...1，0 是羽轴
    t = v                              # 0 = 羽尖，1 = 羽根
    side = np.abs(x)
    # 轮廓：尖端圆收，中段最宽，根部收窄成一点绒。两边不完全对称。
    width = np.where(x < 0, 0.72, 0.90) * smooth(0.0, 0.16, t) ** 0.55 * (1 - 0.72 * smooth(0.55, 1.0, t))
    # 沿羽枝的坐标：同一根羽枝上 k 相同。
    k = t + side * 0.115
    rows = 120
    strand = 0.5 + 0.5 * np.cos(k * rows * 2 * np.pi)
    ragged = np.interp(k * 200, np.arange(260), rng.random(260))
    gap = np.zeros_like(t)
    for c, s0, depth in ((0.30, 1, 0.55), (0.47, -1, 0.40), (0.62, 1, 0.35), (0.74, -1, 0.25), (0.17, -1, 0.7)):
        gap = np.maximum(gap, (np.sign(x) == s0) * smooth(0.012 * side, 0.0, np.abs(k - c)) * (side > depth * width))
    edge = width * (0.93 + 0.09 * ragged)
    alpha = smooth(0.0, 0.03, edge - side) * (1 - gap) * (t < 0.985)
    alpha *= 1 - 0.75 * smooth(0.80, 0.98, t) * (strand < 0.45) * (side > 0.08)
    tone = 0.80 + 0.13 * strand + 0.05 * noise(h, w, 4, 40, 0.8, (1, 3))
    col = lin(0.95, 0.925, 0.885) * tone[..., None]
    col = mix(col, lin(0.60, 0.50, 0.40), 0.5 * smooth(0.10, 0.0, t) + 0.25 * smooth(0.8, 1.0, t))
    save_color("feather_color", col, 92)
    save_normal("feather_normal", strand * 0.6 - side * 3, 1.2)
    a = (np.clip(alpha, 0, 1) * 255).astype(np.uint8)
    Image.fromarray(np.repeat(a[..., None], 4, 2)).save(OUT / "feather_alpha.png", optimize=True)


def peacock():
    """孔雀翎：图的上端是翎眼，往下是细密的长羽枝。颜色都顺着羽枝走，所以圈和圈之间是毛的，不是画出来的靶子。"""
    h, w = 1536, 576
    u, v = grid(h, w)
    x, t = u * 2 - 1, v                # t：0 = 翎尖，1 = 翎根
    half = 0.0255 / (0.158 * 0.72)     # 图的半宽相当于多少个图高
    side = np.abs(x)
    # 羽枝：从羽轴斜着向上长，越往尖越陡。同一根羽枝上 k 相同。
    rise = 0.30 + 0.25 * smooth(0.5, 0.0, t)
    k = t + side * half * rise * 2.2 + 0.004 * noise(h, w, 2, 9, 1.2)
    n = 170
    strand = 0.5 + 0.5 * np.cos(k * n * 2 * np.pi)
    # 每根羽枝有自己的长短、深浅。
    idx = np.clip((k * n).round().astype(int) + 20, 0, 299) * 2 + (x > 0)
    own = rng.random(640)[idx]
    jitter = (own - 0.5) * 0.10
    cx, cy = x * half, t - 0.235
    def egg(rx, up, down, dy=0.0):
        """上窄下宽的卵形，边缘按羽枝错开。"""
        y = cy - dy
        ry = np.where(y < 0, up, down)
        return np.sqrt((cx / rx) ** 2 + (y / ry) ** 2) + jitter
    green, gold = lin(0.36, 0.46, 0.13), lin(0.62, 0.52, 0.17)
    col = np.broadcast_to(green, (h, w, 3)) * 1.0
    col = mix(col, lin(0.46, 0.30, 0.12), smooth(0.25, 0.95, side) * smooth(0.40, 0.75, t))
    e = egg(0.200, 0.205, 0.190)
    col = mix(col, gold, 1 - smooth(0.92, 1.08, e))
    col = mix(col, lin(0.30, 0.44, 0.12), 1 - smooth(0.80, 0.90, e))
    e = egg(0.150, 0.150, 0.142, 0.006)
    col = mix(col, lin(0.60, 0.34, 0.12), 1 - smooth(0.92, 1.06, e))
    col = mix(col, lin(0.70, 0.46, 0.15), (1 - smooth(0.70, 0.95, e)) * 0.6)
    e = egg(0.094, 0.090, 0.088, 0.016)
    col = mix(col, lin(0.02, 0.46, 0.50), 1 - smooth(0.90, 1.08, e))
    col = mix(col, lin(0.03, 0.58, 0.46), (1 - smooth(0.95, 1.10, e)) * smooth(0.72, 0.98, e) * 0.7)
    # 翎心像颗心，缺口朝着翎根。
    notch = np.exp(-(cx / 0.013) ** 2) * smooth(0.012, 0.050, cy)
    e = egg(0.060, 0.050, 0.056, 0.022) + notch * 0.85
    col = mix(col, lin(0.06, 0.07, 0.36), 1 - smooth(0.88, 1.08, e))
    col = col * (0.50 + 0.62 * strand ** 0.7 + 0.22 * (own - 0.5) + 0.10 * noise(h, w, 4, 60, 0.7))[..., None]
    # 羽轴两侧压一点暗，才有前后。
    col = col * (1 - 0.35 * np.exp(-(side / 0.05) ** 2))[..., None]
    # 外形：翎眼处圆而密，下面收窄，羽枝之间越往外越疏。
    body = np.interp(t, [0, 0.02, 0.08, 0.20, 0.34, 0.50, 0.75, 1.0], [0.0, 0.36, 0.74, 0.93, 0.86, 0.72, 0.62, 0.40])
    reach = body * (0.86 + 0.20 * own)
    open_ = 0.10 + 0.50 * smooth(0.35, 0.60, t) * smooth(0.05, 0.8, side) + 0.45 * smooth(0.80, 1.0, side / np.maximum(reach, 1e-3))
    alpha = (strand > open_) * (side < reach)
    alpha = np.maximum(alpha, (1 - smooth(0.80, 0.90, egg(0.200, 0.205, 0.190))) > 0.5)
    alpha = np.maximum(alpha, (side < 0.030) * (t > 0.04)) * (t < 0.985)
    save_color("peacock_color", col, 92)
    save_normal("peacock_normal", strand * 0.7, 1.4)
    a = (blur(alpha.astype(np.float32), 0.7).clip(0, 1) * 255).astype(np.uint8)
    Image.fromarray(np.repeat(a[..., None], 4, 2)).save(OUT / "peacock_alpha.png", optimize=True)


# ---------- 光和烟 ----------

def light():
    n = 256
    u, v = grid(n, n)
    r = np.hypot(u * 2 - 1, v * 2 - 1)
    fall = np.clip(1 - r, 0, 1)
    halo = np.exp(-(r / 0.16) ** 2) * 0.55 + 0.30 * fall ** 3
    save_color("glow", halo[..., None] * np.array([1.0, 0.42, 0.12], np.float32), 95)
    # 炉底和桌面接触处的暗影：中间最黑，向外化开。
    a = 1 - smooth(0.36, 1.0, r)
    shade = np.repeat((np.clip(a ** 1.5, 0, 1) * 215).astype(np.uint8)[..., None], 4, 2)
    Image.fromarray(shade).save(OUT / "contact.png", optimize=True)
    # 灯光照不到的地方渐渐全黑，桌面就没有边。
    pool = np.clip(smooth(0.08, 0.80, r) ** 0.75 * 255, 0, 255).astype(np.uint8)
    Image.fromarray(np.repeat(pool[..., None], 4, 2)).save(OUT / "vignette.png", optimize=True)
    # 烟：横向是一缕烟的截面（中间淡、两边各有一条亮边），纵向从火点到消散。
    h, w = 512, 128
    u, v = grid(h, w)
    x = np.abs(u * 2 - 1)
    core = np.exp(-(x / 0.42) ** 2) * 0.5 + 0.65 * np.exp(-((x - 0.42) / 0.16) ** 2) * smooth(0.12, 0.5, v)
    body = core * (1 - smooth(0.80, 1.0, x))
    along = smooth(0.0, 0.03, v) * (1 - smooth(0.35, 1.0, v)) ** 1.25
    streak = 1 + 0.22 * noise(h, w, 2, 16, 0.9, (4, 1))
    smoke = np.full((h, w, 4), 255, np.uint8)
    smoke[..., 3] = (np.clip(body * along * streak, 0, 1) * 255).astype(np.uint8)
    Image.fromarray(smoke).save(OUT / "smoke.png", optimize=True)


GROUPS = dict(wood=wood, ash=ash, loose=loose, powder=powder, ember=ember, bronze=bronze, fenqing=fenqing,
              ru=ru, gilt=gilt, metal=metal, bamboo=bamboo, feather=feather, peacock=peacock, light=light)

if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for name in sys.argv[1:] or GROUPS:
        GROUPS[name]()
        print("已生成", name)
