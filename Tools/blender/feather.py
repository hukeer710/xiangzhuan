"""画四种羽毛：一根根羽枝从羽轴斜着长出来，钩成一簇一簇的，簇和簇之间裂开口子；根上是散的绒。

    python3 Tools/blender/feather.py 输出目录 [goose crane pheasant peacock]

每种三张图：颜色、镂空、起伏。横着是整片羽的宽，竖着从羽尖（下）到羽根（上），和 ToolKit.plume 的坐标一样。
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(sys.argv[1]); OUT.mkdir(parents=True, exist_ok=True)
SUPER = 2


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)


def noise(x, seed, n=4096):
    """一条平滑的随机线，-1 到 1。"""
    r = np.random.default_rng(seed).uniform(-1, 1, n); i = np.floor(x).astype(int); f = x - i; f = f * f * (3 - 2 * f)
    return r[i % n] * (1 - f) + r[(i + 1) % n] * f


def draw(name, half, length, width, reach, paint, pitch=.30, slope=(1.05, .012), clump=(3.0, 8.0), spread=.10, down=(.80, 1.0), loose=None, tip=3.0, round_=.15):
    """half、length：半宽、片长，毫米。reach(t, 边)：羽枝伸多远（0…1）。paint(…)：每根羽枝每一处的颜色。

    slope：羽枝往羽尖斜多少、弯多少；clump：一簇多宽；spread：各簇歪开多少；down：从哪里起散成绒；loose：哪里的羽枝不成片。
    """
    W = width * SUPER; H = int(round(width * length / (2 * half) / 32) * 32) * SUPER
    x = ((np.arange(W) + .5) / W * 2 - 1) * half; y = (1 - (np.arange(H) + .5) / H) * length
    X, Y = np.meshgrid(x, y); A = np.abs(X)
    alpha = np.zeros((H, W), "f4"); color = np.zeros((H, W, 3), "f4"); tilt = np.zeros((H, W, 2), "f4")
    for s in (-1, 1):
        rng = np.random.default_rng(abs(hash((name.encode()[0], len(name), s))) % 2 ** 31)
        edges = [0.0]
        while edges[-1] < length * 1.35: edges.append(edges[-1] + rng.uniform(*clump) * rng.choice([.6, 1, 1, 2.2]))
        for c in range(len(edges) - 1):
            lo, hi = edges[c], edges[c + 1]
            bend, lift = np.clip(rng.normal(0, spread), -1.5 * spread, 1.5 * spread) * (1 if edges[c] > tip * 3 else .25), rng.uniform(.95, 1.03)
            side = X * s >= 0
            root = Y + A * slope[0] + A * A * slope[1] + bend * A * smooth(half * .25, half, A)     # 这一点的羽枝是从羽轴哪里长出来的
            t = root / length
            fluff = smooth(down[0], down[1], t)
            root = root + fluff * (.9 * noise(A * .55 + root * .16, 11) + .35 * noise(A * 1.9 + root * .5, 12))
            here = side & (root >= lo) & (root < hi)
            if not here.any(): continue
            r, a, tt, fl = root[here], A[here], np.clip(t[here], 0, 1.3), fluff[here]
            gap = pitch; k = np.floor(r / gap); ph = (r / gap - k) * 2 - 1          # 哪一根，在它的哪一侧
            jitter, shade = noise(k * 3.7, 21 + s), noise(k * 5.1, 31 + s)
            far = half * np.clip(reach(tt, s), 0, 1) * lift * (1 + .035 * jitter)
            free = 1 if loose is None else 1 - loose(X[here], Y[here])                                # 1：钩成一片；0：各走各的
            far = np.minimum(far, half * 1.02 * np.clip(Y[here] / (length * round_), 0, 1) ** .62 * (1 + .03 * jitter))         # 羽尖收圆
            far = far * smooth(1.0, .86, Y[here] / length + .025 * jitter) ** .5                      # 羽根也收拢
            along = a / np.maximum(far, 1e-3)
            thick = (1 - smooth(.80, 1.0, along) * .72) * (free + (1 - free) * .84) * (1 - .22 * fl * (1 + .8 * jitter))
            soft = .22
            cover = smooth(thick + soft, thick - soft, np.abs(ph)) if np.ndim(thick) else 0
            cover = np.where((thick > .97) & (fl < .02), 1, cover) * smooth(1.0, .985, along)
            # 簇的边上收进去一点，裂口才看得见，越往外越宽。
            crack = np.minimum(r - lo, hi - r) - .10 * smooth(.35, 1, along)
            cover = cover * (1 - smooth(.30, .62, along) * (1 - smooth(-.02, .08, crack)))
            col = paint(X[here], Y[here], k, jitter, along, tt, s)
            barbule = noise(a * 9 + k * 13.7, 41)                                                     # 羽枝上再分出的细枝，一点点明暗
            lum = 1 + .055 * shade + .05 * barbule - .13 * np.abs(ph) ** 2 - .10 * smooth(.9, 1.5, a / 1.0 * 0 + 1 - np.minimum(a / 1.2, 1))
            lum *= 1 - .09 * smooth(.30, 0, crack) * smooth(.05, .5, along)
            col = col * lum[:, None]
            on = cover > alpha[here]
            m = np.zeros_like(here); m[here] = on
            alpha[m] = cover[on]; color[m] = col[on]
            d = np.array([slope[0], 1.0]) / np.hypot(slope[0], 1)
            lean = (ph * .42 + noise(np.full(ph.shape, c * 1.0), 51) * .10)[on]
            tilt[m] = np.stack([lean * d[0] * s, lean * d[1]], 1)
    def shrink(a):
        a = a.reshape(H // SUPER, SUPER, W // SUPER, SUPER, -1).mean((1, 3)); return a
    weight = shrink(alpha[..., None]); col = shrink(color * alpha[..., None]) / np.maximum(weight, 1e-4); til = shrink(tilt * alpha[..., None])
    # 镂空的地方也要有颜色，不然边上会发黑。
    fill = weight > .05
    for _ in range(24):
        pad, n = np.zeros_like(col), np.zeros_like(weight)
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)): f = np.roll(fill, (dy, dx), (0, 1)); pad += np.roll(col, (dy, dx), (0, 1)) * f; n += f
        grow = ~fill & (n > 0); col = np.where(grow, pad / np.maximum(n, 1), col); fill |= grow
    col = np.where(fill, col, (col * weight).sum((0, 1)) / weight.sum())
    n = np.concatenate([til, np.ones_like(weight)], 2); n /= np.linalg.norm(n, axis=2, keepdims=True)
    save = lambda a, end: Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype("u1")).save(OUT / f"kit_vane_{name}_{end}.png")
    save(col ** (1 / 2.2), "color"); save(n * .5 + .5, "normal")
    a = (np.clip(weight[..., 0], 0, 1) * 255 + .5).astype("u1"); Image.fromarray(np.repeat(a[..., None], 4, 2)).save(OUT / f"kit_vane_{name}_alpha.png")
    print(name, a.shape[::-1])


def lin(*c): return np.array(c, "f4") ** 2.2
def mix(a, b, f): return a + (b - a) * np.asarray(f)[..., None]


def goose(X, Y, k, j, along, t, s):
    c = mix(lin(.945, .925, .885), lin(.905, .870, .810), .5 + .5 * noise(k * .11, 3))
    return mix(c, lin(.850, .820, .775), smooth(.70, 1, t) * .7)


def crane(X, Y, k, j, along, t, s):
    c = mix(lin(.955, .950, .935), lin(.915, .905, .880), .5 + .5 * noise(k * .13, 5))
    ink = mix(lin(.130, .125, .135), lin(.215, .200, .195), .5 + .5 * noise(k * .3, 6))
    return mix(c, ink, smooth(.355, .285, t + .012 * j + .02 * noise(k * .08, 8)))


def pheasant(X, Y, k, j, along, t, s):
    c = mix(lin(.800, .610, .380), lin(.700, .470, .260), smooth(.2, .9, along))
    c = mix(c, lin(.560, .240, .130), smooth(.72, 1.0, along) * .8)
    phase = (Y + .55 * np.abs(X) + .5 * j + 1.1 * noise(np.abs(X) * .5 + s * 9, 9)) / 8.2
    d = np.abs(phase - np.round(phase)) * 2
    c = mix(c, lin(.900, .770, .560), smooth(.62, .40, d))
    c = mix(c, lin(.120, .080, .065), smooth(.36, .24, d))
    speck = noise(np.abs(X) * 3 + k * 7.7, 10)
    return mix(c, lin(.250, .150, .100), smooth(.55, .85, speck) * .45 * smooth(.4, .7, d))


EYE = 26.0
def ring(X, Y): return np.hypot(X / 15.5, (Y - EYE) / 18.0)


def peacock(X, Y, k, j, along, t, s):
    r = ring(X, Y) + .012 * j
    green, gold, bronze = lin(.330, .440, .160), lin(.640, .590, .230), lin(.610, .360, .150)
    c = mix(green, lin(.430, .360, .150), .5 + .5 * noise(k * .5, 12))
    c = mix(c, gold, smooth(1.30, 1.08, r)); c = mix(c, lin(.300, .470, .170), smooth(1.08, 1.0, r))
    c = mix(c, bronze, smooth(.96, .86, r)); c = mix(c, lin(.700, .470, .190), smooth(.80, .66, r) * .6)
    c = mix(c, lin(.080, .560, .560), smooth(.60, .52, r))
    heart = np.hypot(X / 6.6, (Y - EYE + 1.2) / 6.8) + .30 * smooth(2.6, 0, np.abs(X)) * smooth(-1, 6, Y - EYE)
    return mix(c, lin(.090, .085, .370), smooth(1.02, .88, heart + .02 * j))


def blade(up, top, side): return lambda t, s: smooth(-.02, up, t) ** .6 * (1 - top * smooth(.55, 1.05, t)) * (1 if s > 0 else side)

KINDS = sys.argv[2:] or ["goose", "crane", "pheasant", "peacock"]
if "goose" in KINDS: draw("goose", 16.5, 102.4, 512, blade(.16, .66, .80), goose)
if "crane" in KINDS: draw("crane", 16.5, 114.8, 512, blade(.22, .58, .80), crane)
if "pheasant" in KINDS: draw("pheasant", 11.8, 144.5, 384, blade(.40, .40, .94), pheasant, slope=(1.5, .02), clump=(4, 11), spread=.06, round_=.30)
if "peacock" in KINDS: draw("peacock", 25.5, 113.8, 768, lambda t, s: smooth(-.02, .16, t) ** .5 * (1 - .52 * smooth(.38, .85, t)), peacock, pitch=.42, slope=(1.0, .004), clump=(2, 5), spread=.09, down=(1.2, 1.3), loose=lambda X, Y: smooth(1.0, 1.22, ring(X, Y)), round_=.17)
