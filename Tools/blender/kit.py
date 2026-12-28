"""把工具、转盘、提柄一件件烘好：每件一套图，加一份换好贴图坐标的网格。

    Blender -b --python Tools/blender/kit.py -- 导出的目录 输出目录 chopsticks_jade shovel_bat …  [--scale .5] [--look]

导出的目录由调试版 App 的 `-kitDump` 写出，形状和 App 完全一样。
同一种材料的零件按同一套写法上皮，但磨损、积垢是照这一件自己的形状算的：棱上磨亮，接缝里发黑。
`--look` 另外拍一张照片，看材质用。输出的图再用 pack.py 压小。
"""
import argparse, base64, json, math, struct, sys, zlib
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import scene
from scene import Nodes, lin

# ---------- 材质 ----------


class Skin(Nodes):
    """多几样这里常用的量。"""
    def __init__(self, name, item):
        super().__init__(name)
        self.item = item
        self.rand = self.t.nodes.new("ShaderNodeAttribute"); self.rand.attribute_name = "rand"
        self.knob = self.t.nodes.new("ShaderNodeAttribute"); self.knob.attribute_name = "knob"
        uv = self.t.nodes.new("ShaderNodeUVMap"); uv.uv_map = "Orig"
        self.uv = uv.outputs[0]
        s = self.t.nodes.new("ShaderNodeSeparateXYZ"); self.link(self.uv, s.inputs[0])
        self.u, self.v = s.outputs[0], s.outputs[1]
        p = self.t.nodes.new("ShaderNodeSeparateXYZ"); self.link(self.t.nodes.new("ShaderNodeTexCoord").outputs["Object"], p.inputs[0])
        self.x, self.y, self.z = p.outputs
        # 离干活那一头多远，0 到 1。箸和羽尘竖着做，别的横着做。
        self.t01 = self.math("DIVIDE", self.z if item.startswith(("chopsticks", "feather")) else self.math("ABSOLUTE", self.x), .15, clamp=True)
        self.far = self.math("SQRT", self.math("ADD", self.math("MULTIPLY", self.x, self.x), self.math("MULTIPLY", self.y, self.y)))

    def along(self, radius=.0025):
        """顺着杆走的坐标：(绕一圈, 绕一圈, 长度)，单位米，每根再错开一点。"""
        a = self.math("MULTIPLY", self.u, 2 * math.pi)
        c = self.t.nodes.new("ShaderNodeCombineXYZ")
        shift = self.math("MULTIPLY", self.rand.outputs["Fac"], 3.0)
        self.link(self.math("ADD", self.math("MULTIPLY", self.math("COSINE", a), radius), shift), c.inputs[0])
        self.link(self.math("MULTIPLY", self.math("SINE", a), radius), c.inputs[1])
        self.link(self.math("MULTIPLY", self.v, .1), c.inputs[2])
        return c.outputs[0]

    def sum(self, *parts):
        """[(量, 分量)…] 加起来。"""
        out = None
        for x, k in parts:
            one = self.math("MULTIPLY", x, k)
            out = self.math("ADD", out, one) if out else one
        return out

    def off(self, x): return self.math("SUBTRACT", x, .5)

    def done(self, color, rough, metal, height, glow=None, over=None):
        self.set("Base Color", color); self.set("Roughness", rough); self.set("Metallic", metal)
        self.set("Normal", self.bump(height, .001, over))
        flat = lambda v: v if isinstance(v, bpy.types.NodeSocket) else self.value(v)
        self.maps = dict(color=color, rough=flat(rough), metal=flat(metal))
        if glow: self.maps["glow"] = glow
        return self

    def value(self, v):
        n = self.t.nodes.new("ShaderNodeValue"); n.outputs[0].default_value = v; return n.outputs[0]


def metal(item, skin, bare, grime, gloss=.20, wear=0.0, mark="rod", metallic=1.0, crust=None, name="metal"):
    """手里用的小件：常擦，保养得好，看着是新的。皮色匀净，棱上略亮，只有接缝最里头深一线。

    skin 是深浅两种皮色，bare 是擦亮的本色，crust 是低处的颜色。
    mark 是手工的痕迹：rod 顺着杆磨的，lathe 车出来一圈圈的，beat 一锤锤打的，none 没有。
    """
    n = Skin(name, item)
    cloud, spots, fine = n.noise(75, 6, .6), n.noise(330, 8, .66), n.noise(2600, 4, .6)
    hollow = n.ramp(n.sum((n.shelter(.0034, False), 1), (n.off(spots), .30)), .74, .30)
    edge = n.ramp(n.sum((n.shelter(.0007, True), 1), (n.off(spots), .16)), .47, .20)
    # 手握的那一截，和干活的那一头，都比中间亮。
    held = n.math("MAXIMUM", n.ramp(n.t01, .34, .62), n.math("MULTIPLY", n.ramp(n.t01, .16, .02), .6))
    rub = n.math("ADD", n.sum((edge, .50), (held, .12), (n.off(cloud), .30), (n.off(spots), .10)), .24 + wear)
    worn = n.ramp(rub, .08, .62)
    color = n.mix(*skin, n.ramp(cloud, .30, .72, 0, .45))
    color = n.mix(color, bare, n.math("MULTIPLY", worn, .8))
    dirt = n.math("MULTIPLY", n.math("POWER", hollow, 2.0), .42)
    color = n.mix(color, crust or grime, dirt)
    # 使出来的细划痕：主要顺着杆，少数横过来。
    line = n.along()
    if mark == "rod":
        scratch = n.math("MAXIMUM", n.ramp(n.noise(1, 3, .5, (5200, 5200, 70), line), .63, .70), n.math("MULTIPLY", n.ramp(n.noise(1, 3, .5, (260, 260, 4200), line), .69, .73), .7))
    elif mark == "lathe":
        ring = n.t.nodes.new("ShaderNodeCombineXYZ"); n.link(n.far, ring.inputs[0]); n.link(n.math("MULTIPLY", n.math("ARCTAN2", n.y, n.x), .0016), ring.inputs[1])
        scratch = n.ramp(n.noise(1, 4, .6, (5200, 1400, 1), ring.outputs[0]), .50, .66)
    else:
        scratch = n.ramp(n.noise(1, 3, .5, (420, 5200, 420)), .66, .72)
    smudge = n.ramp(n.noise(120, 5, .6), .40, .68)
    rough = n.math("ADD", n.sum((smudge, .025), (scratch, .05), (dirt, .25)), gloss + (.02 if mark == "beat" else .13), clamp=True)
    solid = n.math("MULTIPLY", n.math("SUBTRACT", 1, n.math("MULTIPLY", dirt, .8)), metallic)
    h = n.sum((n.noise(210, 2, .4), .030), (fine, .0018), (scratch, -.0020))
    if mark == "beat":
        # 锤坑：一片片相挨的浅碗，锤一下一个；边上被磨平。
        cell = n.t.nodes.new("ShaderNodeTexVoronoi"); cell.feature = "SMOOTH_F1"; cell.inputs["Scale"].default_value = 215; cell.inputs["Smoothness"].default_value = .06
        n.link(n.t.nodes.new("ShaderNodeTexCoord").outputs["Object"], cell.inputs["Vector"])
        bowl = n.math("POWER", cell.outputs["Distance"], 2.0)
        h = n.math("ADD", h, n.math("MULTIPLY", bowl, .50))
        ridge = n.ramp(cell.outputs["Distance"], .52, .72)
        color = n.mix(color, bare, n.math("MULTIPLY", ridge, .5))
    return n.done(color, rough, solid, h)


def brass(item, **k): return metal(item, (lin(.800, .625, .365), lin(.655, .485, .275)), lin(.940, .790, .510), lin(.150, .105, .065), **k)
def silver(item, **k): return metal(item, (lin(.800, .780, .745), lin(.660, .635, .600)), lin(.930, .915, .885), lin(.115, .100, .090), gloss=.17, **k)
def copper(item, **k): return metal(item, (lin(.690, .375, .265), lin(.520, .265, .190)), lin(.930, .640, .510), lin(.120, .070, .055), gloss=.18, **k)
def gold(item, **k): return metal(item, (lin(.970, .795, .490), lin(.900, .690, .385)), lin(.985, .850, .580), lin(.250, .155, .085), gloss=.15, wear=.05, **k)
def verdigris(item, **k): return metal(item, (lin(.545, .500, .290), lin(.400, .400, .245)), lin(.800, .690, .420), lin(.090, .100, .075), crust=lin(.340, .500, .420), gloss=.24, **k)
def dark(item, **k): return metal(item, (lin(.430, .295, .215), lin(.285, .195, .145)), lin(.800, .610, .380), lin(.080, .055, .045), gloss=.22, wear=-.20, **k)
def inkcopper(item, **k): return metal(item, (lin(.190, .172, .178), lin(.130, .118, .125)), lin(.420, .350, .310), lin(.050, .045, .045), gloss=.24, wear=-.24, **k)


def timber(item, deep, mid, light, gloss=.27):
    """硬木：棕眼是一道道短短的凹槽，顺着木纹走；握久了，表面养出一层蜡光。"""
    n = Skin("timber", item)
    line = n.along(.006) if not item.startswith("turntable") else n.t.nodes.new("ShaderNodeTexCoord").outputs["Object"]
    # 转盘是一整块板，木纹顺着 x 走；杆子顺着长度走。
    grain = (lambda across, run: (run, across, across)) if item.startswith("turntable") else (lambda across, run: (across, across, run))
    slow = 1 if not item.startswith("turntable") else .30
    figure = n.noise(1, 5, .55, grain(330 * slow, 9 * slow), line)
    band = n.noise(1, 3, .5, grain(900 * slow, 14 * slow), line)
    fibre = n.noise(1, 4, .6, grain(3400, 90), line)
    pore = n.math("MULTIPLY", n.ramp(n.noise(1, 2, .5, grain(3000, 170), line), .635, .70), n.ramp(n.noise(1, 2, .5, grain(500, 30), line), .34, .56))
    color = n.mix(deep, mid, n.ramp(figure, .34, .66))
    color = n.mix(color, light, n.math("MULTIPLY", n.ramp(band, .55, .74), .55))
    color = n.mix(color, deep, n.math("MULTIPLY", n.ramp(fibre, .52, .72), .45))
    color = n.mix(color, tuple(v * .28 for v in deep), n.math("MULTIPLY", pore, .85))
    hollow = n.ramp(n.shelter(.0030, False), .72, .30)
    color = n.mix(color, tuple(v * .2 for v in deep), n.math("MULTIPLY", hollow, .75))
    edge = n.ramp(n.shelter(.0009, True), .45, .20)
    color = n.mix(color, light, n.math("MULTIPLY", edge, .35))
    wax = n.ramp(n.noise(95, 5, .6), .36, .66)
    rough = n.math("ADD", n.sum((wax, -.09), (pore, .30), (fibre, .10), (hollow, .25), (edge, -.05)), gloss, clamp=True)
    return n.done(color, rough, 0.0, n.sum((pore, -.030), (fibre, .0060), (figure, .012)))


def bamboo(item):
    """老竹：盘得发红发亮。竹筋一丝丝顺着长，节上一道深线，节下泛白。"""
    n = Skin("bamboo", item)
    line = n.along(.0045)
    strand, fine = n.noise(1, 3, .5, (2300, 2300, 16), line), n.noise(1, 4, .6, (5200, 5200, 60), line)
    patch = n.noise(1, 5, .6, (260, 260, 45), line)
    color = n.mix(lin(.770, .565, .315), lin(.640, .420, .205), n.ramp(patch, .36, .64))
    color = n.mix(color, lin(.500, .290, .130), n.math("MULTIPLY", n.ramp(strand, .50, .68), .55))
    color = n.mix(color, lin(.860, .690, .440), n.math("MULTIPLY", n.ramp(fine, .56, .74), .45))
    node = n.knob.outputs["Fac"]
    color = n.mix(color, lin(.840, .690, .470), n.math("MULTIPLY", n.ramp(node, .15, .60), .5))
    groove = n.ramp(node, .84, .97)
    color = n.mix(color, lin(.250, .130, .060), n.math("MULTIPLY", groove, .85))
    # 握的地方出汗上色，深一层。
    color = n.mix(color, lin(.560, .310, .130), n.math("MULTIPLY", n.ramp(n.sum((n.t01, 1), (n.off(patch), .6)), .30, .85), .45))
    hollow = n.ramp(n.shelter(.0030, False), .72, .32)
    color = n.mix(color, lin(.170, .090, .045), n.math("MULTIPLY", hollow, .7))
    wax = n.ramp(n.noise(110, 5, .6), .38, .66)
    rough = n.math("ADD", n.sum((wax, -.08), (fine, .14), (groove, .25), (hollow, .25)), .24, clamp=True)
    return n.done(color, rough, 0.0, n.sum((strand, .016), (fine, .006), (groove, -.05)))


def jade(item):
    """白玉：油润，里头有絮，靠柄头带一片糖色。"""
    n = Skin("jade", item)
    cloud, wisp = n.noise(60, 6, .62), n.noise(1, 5, .6, (240, 240, 60))
    color = n.mix(lin(.800, .830, .745), lin(.690, .765, .660), n.ramp(cloud, .36, .64))
    color = n.mix(color, lin(.905, .905, .850), n.math("MULTIPLY", n.ramp(wisp, .54, .70), .7))
    sugar = n.ramp(n.sum((n.t01, 1), (n.off(cloud), .9)), .62, .98)
    color = n.mix(color, lin(.690, .455, .235), n.math("MULTIPLY", sugar, .70))
    color = n.mix(color, lin(.480, .270, .130), n.math("MULTIPLY", n.math("MULTIPLY", n.ramp(wisp, .60, .66), sugar), .6))
    hollow = n.ramp(n.shelter(.0028, False), .70, .30)
    color = n.mix(color, lin(.330, .300, .220), n.math("MULTIPLY", hollow, .5))
    glow = n.mix((0, 0, 0), color, .16)
    rough = n.math("ADD", n.sum((n.ramp(n.noise(140, 4, .6), .4, .68), .07), (hollow, .2)), .11, clamp=True)
    return n.done(color, rough, 0.0, n.sum((n.noise(240, 2, .4), .022), (wisp, .003)), glow)


def gourd(item):
    """手捻的葫芦：盘得红亮，皮下有深浅的斑，脐上一点深。"""
    n = Skin("gourd", item)
    cloud, mott, fine = n.noise(130, 6, .62), n.noise(520, 6, .6), n.noise(2100, 3, .6)
    color = n.mix(lin(.735, .430, .165), lin(.560, .270, .095), n.ramp(cloud, .34, .66))
    color = n.mix(color, lin(.860, .600, .290), n.math("MULTIPLY", n.ramp(mott, .54, .70), .5))
    color = n.mix(color, lin(.330, .130, .050), n.math("MULTIPLY", n.ramp(mott, .43, .30), .55))
    edge = n.ramp(n.shelter(.0006, True), .46, .20)
    color = n.mix(color, lin(.880, .650, .350), n.math("MULTIPLY", edge, .6))
    hollow = n.ramp(n.shelter(.0034, False), .60, .25)
    color = n.mix(color, lin(.260, .110, .045), n.math("MULTIPLY", hollow, .45))
    rough = n.math("ADD", n.sum((n.ramp(n.noise(150, 4, .6), .4, .68), .08), (fine, .05)), .11, clamp=True)
    return n.done(color, rough, 0.0, n.sum((mott, .016), (fine, .003)), n.mix((0, 0, 0), color, .10))


def pearl(item):
    """贝：从铰合处一圈圈长出来的，每圈颜色差一点；换个角度看是粉、绿、青。"""
    n = Skin("pearl", item)
    dx = n.math("SUBTRACT", n.x, .0149)
    reach = n.math("SQRT", n.math("ADD", n.math("MULTIPLY", dx, dx), n.math("MULTIPLY", n.y, n.y)))
    wave = n.noise(170, 4, .55)
    ring = n.math("SINE", n.sum((reach, 5200), (wave, 9)))
    slow = n.math("ADD", n.math("MULTIPLY", n.math("SINE", n.sum((reach, 620), (wave, 11), (n.y, 260))), .5), .5)
    color = n.mix(lin(.905, .880, .850), lin(.800, .890, .855), n.ramp(slow, .15, .50))
    color = n.mix(color, lin(.905, .770, .800), n.ramp(slow, .50, .80))
    color = n.mix(color, lin(.735, .790, .895), n.ramp(slow, .82, 1.0))
    color = n.mix(color, lin(.930, .910, .880), n.ramp(n.noise(320, 4, .6), .42, .64))
    color = n.mix(color, lin(.690, .610, .520), n.math("MULTIPLY", n.ramp(ring, .55, .98), .22))
    hollow = n.ramp(n.shelter(.0024, False), .66, .28)
    color = n.mix(color, lin(.430, .340, .250), n.math("MULTIPLY", hollow, .4))
    rough = n.math("ADD", n.sum((n.ramp(n.noise(160, 4, .6), .4, .68), .08), (hollow, .2)), .14, clamp=True)
    return n.done(color, rough, .12, n.sum((ring, .0035), (n.noise(500, 3, .5), .006)), n.mix((0, 0, 0), color, .10))


def porcelain(item):
    """粉青小件：瓣沟里釉厚发绿，瓣尖上釉薄发白。"""
    n = Skin("porcelain", item)
    cloud, mist, fine = n.noise(70, 5, .55), n.noise(280, 6, .6), n.noise(3200, 3, .6)
    hollow = n.ramp(n.sum((n.shelter(.0030, False), 1), (n.off(cloud), .2)), .93, .55)
    edge = n.ramp(n.sum((n.shelter(.0011, True), 1), (n.off(mist), .12)), .50, .22)
    color = n.mix(lin(.690, .790, .705), lin(.630, .755, .680), n.ramp(cloud, .36, .64))
    color = n.mix(color, lin(.430, .600, .510), n.math("MULTIPLY", hollow, .85))
    color = n.mix(color, lin(.925, .915, .845), n.math("MULTIPLY", edge, .80))
    color = n.mix(color, lin(.840, .890, .840), n.math("MULTIPLY", n.ramp(fine, .56, .70), .16))
    pin = n.ramp(n.noise(800, 2, .45), .75, .78)
    color = n.mix(color, lin(.360, .300, .220), n.math("MULTIPLY", pin, .6))
    rough = n.math("ADD", n.sum((n.ramp(n.noise(110, 5, .6), .42, .68), .09), (pin, .5)), .10, clamp=True)
    return n.done(color, rough, 0.0, n.sum((n.noise(180, 2, .4), .035), (pin, -.02)), n.mix((0, 0, 0), color, .12))


def lacquer(item, body, under, worn=.5):
    """大漆：一层层髹出来的，亮得照人；棱上磨薄了，透出底下那层。"""
    n = Skin("lacquer", item)
    cloud, spots = n.noise(60, 5, .6), n.noise(420, 7, .65)
    edge = n.ramp(n.sum((n.shelter(.0008, True), 1), (n.off(spots), .30)), .42, .20)
    color = n.mix(body, tuple(v * .72 for v in body), n.ramp(cloud, .36, .66))
    color = n.mix(color, under, n.math("MULTIPLY", edge, worn))
    hollow = n.ramp(n.shelter(.0030, False), .70, .30)
    color = n.mix(color, tuple(v * .2 for v in body), n.math("MULTIPLY", hollow, .6))
    hair = n.ramp(n.noise(1, 3, .5, (260, 5200, 260)), .67, .71)
    rough = n.math("ADD", n.sum((n.ramp(n.noise(70, 5, .6), .42, .70), .07), (hair, .10), (edge, .10), (hollow, .2)), .085, clamp=True)
    return n.done(color, rough, 0.0, n.sum((n.noise(120, 2, .4), .030), (hair, -.0012)))


def hair(item, root, tip, gloss=.45):
    """毛：每根深浅不一样，根上深，尖上淡。"""
    n = Skin("hair", item)
    r = n.rand.outputs["Fac"]
    along = n.math("MULTIPLY", n.v, .1 / .075, clamp=True)
    color = n.mix(tip, root, n.ramp(along, .25, 1))
    color = n.mix(color, tuple(min(v * 1.55, .95) for v in tip), n.math("MULTIPLY", n.ramp(r, .60, 1.0), .55))
    color = n.mix(color, tuple(v * .42 for v in root), n.math("MULTIPLY", n.ramp(r, .35, 0), .60))
    streak = n.noise(1, 3, .6, (3000, 3000, 160), n.along(.0008))
    color = n.mix(color, tuple(v * .5 for v in root), n.math("MULTIPLY", n.ramp(streak, .5, .72), .4))
    return n.done(color, n.math("ADD", n.math("MULTIPLY", streak, .2), gloss - .1), 0.0, n.math("MULTIPLY", streak, .004))


def quill(item):
    """羽轴：角质的，半透，靠近羽枝的一段发白。"""
    n = Skin("quill", item)
    fine = n.noise(1, 4, .6, (4200, 4200, 60), n.along(.001))
    color = n.mix(lin(.900, .850, .730), lin(.780, .660, .470), n.ramp(n.t01, .45, 1.0))
    color = n.mix(color, lin(.690, .540, .350), n.math("MULTIPLY", n.ramp(fine, .54, .74), .4))
    return n.done(color, n.math("ADD", n.math("MULTIPLY", fine, .14), .24), 0.0, n.math("MULTIPLY", fine, .005), n.mix((0, 0, 0), color, .10))


# ---------- 转盘的盘面 ----------

def picture(n, name, color=True, tile=(1, 1)):
    """App 里原来的那张图，按原来的坐标铺。"""
    m = n.t.nodes.new("ShaderNodeMapping"); m.inputs["Scale"].default_value = (*tile, 1); n.link(n.uv, m.inputs["Vector"])
    i = n.t.nodes.new("ShaderNodeTexImage"); i.interpolation = "Cubic"; i.extension = "EXTEND" if tile == (1, 1) else "REPEAT"
    path = next(p for e in ("jpg", "png") if (p := scene.TEX / f"{name}.{e}").exists())
    i.image = bpy.data.images.load(str(path), check_existing=True)
    if not color: i.image.colorspace_settings.name = "Non-Color"
    n.link(m.outputs[0], i.inputs["Vector"])
    return i.outputs[0]


def gray(n, color):
    b = n.t.nodes.new("ShaderNodeRGBToBW"); n.link(color, b.inputs[0]); return b.outputs[0]


def swirls(n):
    """擦盘子留下的细痕：一圈圈的，断断续续。"""
    ring = n.t.nodes.new("ShaderNodeCombineXYZ"); n.link(n.far, ring.inputs[0]); n.link(n.math("MULTIPLY", n.math("ARCTAN2", n.y, n.x), .012), ring.inputs[1])
    return n.math("MULTIPLY", n.ramp(n.noise(1, 3, .55, (3600, 160, 1), ring.outputs[0]), .62, .70), n.ramp(n.noise(45, 3, .5), .36, .60))


def marble(item):
    """云石盘面：白里透青灰，石筋有粗有细，磨得发亮。"""
    n = Skin("marble", item)
    base = picture(n, "marble_color")
    fog, vein, grain = n.noise(16, 6, .62), n.noise(28, 9, .70), n.noise(1500, 3, .6)
    color = n.mix(base, lin(.735, .745, .745), n.math("MULTIPLY", n.ramp(fog, .42, .68), .55))
    thin = n.ramp(n.math("ABSOLUTE", n.off(vein)), .012, .001)
    color = n.mix(color, lin(.520, .515, .505), n.math("MULTIPLY", n.math("MULTIPLY", thin, n.ramp(n.noise(11, 3, .5), .44, .66)), .55))
    color = n.mix(color, lin(.930, .925, .905), n.math("MULTIPLY", n.ramp(grain, .55, .72), .20))
    hair = swirls(n)
    rough = n.math("ADD", n.sum((n.ramp(n.noise(38, 5, .6), .42, .70), .11), (hair, .12), (grain, .04)), .10, clamp=True)
    return n.done(color, rough, 0.0, n.sum((n.noise(60, 2, .4), .030), (thin, -.006), (hair, -.002)), n.mix((0, 0, 0), color, .05))


def soft(n, name, radius):
    """把 App 里那张图的明暗抹开 radius（占整张图多宽），当成釉有多厚：光在厚釉里走了几毫米才出来，边都是化开的。"""
    path = next(p for e in ("jpg", "png") if (p := scene.TEX / f"{name}.{e}").exists())
    image = bpy.data.images.load(str(path), check_existing=True); w, h = image.size
    a = np.array(image.pixels[:], "f4").reshape(h, w, 4)[..., :3].mean(2)
    lo, hi = np.percentile(a, [40, 99]); a = np.clip((a - lo) / (hi - lo), 0, 1)
    f = np.exp(-2 * (math.pi * radius) ** 2 * ((np.fft.fftfreq(h)[:, None] * h) ** 2 + (np.fft.rfftfreq(w)[None] * w) ** 2))
    a = np.fft.irfft2(np.fft.rfft2(a) * f, (h, w)); a = np.clip((a - a.min()) / (np.percentile(a, 99.5) - a.min()), 0, 1)
    out = bpy.data.images.new(f"soft{radius}", w, h, float_buffer=True); out.colorspace_settings.name = "Non-Color"
    out.pixels = np.concatenate([a[..., None].repeat(3, 2), np.ones((h, w, 1))], 2).astype("f4").reshape(-1)
    t = n.t.nodes.new("ShaderNodeTexImage"); t.image = out; t.interpolation = "Cubic"; t.extension = "EXTEND"; n.link(n.uv, t.inputs["Vector"])
    return gray(n, t.outputs[0])


def leaf(item):
    """青瓷荷叶：和瓷炉一样的厚釉。叶脉上釉流薄了，透出底下的白胎；离脉越远釉越厚，绿得越深，中间慢慢过渡。

    光从薄的地方钻进去，在釉里散开再出来，所以脉的两边和叶边有一圈淡淡的亮。
    """
    n = Skin("leaf", item)
    core, near, wide = soft(n, "leaf_color", .0022), soft(n, "leaf_color", .0090), soft(n, "leaf_color", .0260)
    cloud, mist, fine = n.noise(30, 5, .55), n.noise(150, 6, .6), n.noise(2600, 3, .6)
    rim = n.ramp(n.math("ADD", n.far, n.math("MULTIPLY", n.off(mist), .0020)), .1090, .1235)
    thin = n.math("ADD", n.sum((near, .42), (wide, .62), (rim, .48), (n.off(cloud), .70), (n.off(mist), .14)), .13, clamp=True)
    color = n.mix(lin(.455, .625, .560), lin(.620, .745, .680), n.ramp(thin, -.05, .60))
    color = n.mix(color, lin(.775, .850, .780), n.ramp(thin, .34, 1.05))
    color = n.mix(color, lin(.895, .915, .840), n.math("MULTIPLY", n.math("MAXIMUM", n.ramp(core, .30, 1.0), n.math("POWER", rim, 6)), .50))
    color = n.mix(color, lin(.850, .910, .850), n.math("MULTIPLY", n.ramp(fine, .54, .72), .18))       # 釉里的小气泡
    pin = n.ramp(n.noise(620, 2, .45), .77, .80)
    color = n.mix(color, lin(.400, .360, .270), n.math("MULTIPLY", pin, .45))
    rough = n.math("ADD", n.sum((n.ramp(n.noise(44, 5, .6), .42, .68), .07), (pin, .35)), .095, clamp=True)
    nm = n.t.nodes.new("ShaderNodeNormalMap"); nm.uv_map = "Orig"; nm.inputs["Strength"].default_value = .45      # 釉把脉的棱埋圆了
    n.link(picture(n, "leaf_normal", False), nm.inputs["Color"])
    glow = n.mix((0, 0, 0), color, n.math("ADD", n.math("MULTIPLY", thin, .30), .12))
    # 脉和脉之间微微凹下去，釉面像水一样有起伏，倒影才会走。
    return n.done(color, rough, 0.0, n.sum((near, .42), (wide, .55), (n.noise(26, 2, .4), .42), (pin, -.02)), glow, nm.outputs[0])


def cloisonne(item):
    """掐丝珐琅：釉一格格填进铜丝里，烧完磨平；釉面有砂眼，丝上的金磨得有深有浅。"""
    n = Skin("cloisonne", item)
    base, wire = picture(n, "enamel_color"), n.ramp(gray(n, picture(n, "enamel_metal", False)), .30, .65)
    cloud, mott, pit = n.noise(90, 6, .62), n.noise(520, 5, .6), n.ramp(n.noise(1050, 2, .5), .70, .74)
    shade = n.t.nodes.new("ShaderNodeMix"); shade.data_type = "RGBA"; shade.blend_type = "MULTIPLY"; shade.inputs[0].default_value = 1
    n.link(base, shade.inputs[6]); tone = n.ramp(n.sum((cloud, .6), (mott, .4)), .32, .68, .62, 1.12); n.link(tone, shade.inputs[7])
    glass = n.mix(shade.outputs[2], lin(.10, .09, .08), n.math("MULTIPLY", pit, .75))
    # 每一格靠着丝的地方，釉略深一圈。
    gild = n.mix(lin(.950, .775, .470), lin(.870, .670, .380), n.ramp(cloud, .40, .70))
    color = n.mix(glass, gild, wire)
    hair = swirls(n)
    smooth = n.math("ADD", n.sum((n.ramp(n.noise(42, 5, .6), .42, .70), .10), (hair, .10), (pit, .35)), .11, clamp=True)
    rough = n.math("ADD", smooth, n.math("MULTIPLY", wire, .10), clamp=True)
    return n.done(color, rough, wire, n.sum((wire, .012), (mott, .014), (pit, -.03), (hair, -.002)))


def nacre(item):
    """螺钿：薄贝片嵌在黑漆里，一片片颜色都不一样，片上刻着细线；漆面有擦出来的细痕。"""
    n = Skin("nacre", item)
    base = picture(n, "luodian_color"); shell = n.ramp(gray(n, base), .10, .24)
    slow = n.math("ADD", n.math("MULTIPLY", n.math("SINE", n.sum((n.noise(120, 4, .55), 26), (n.x, 300))), .5), .5)
    tone = n.mix(lin(.560, .860, .800), lin(.900, .620, .740), n.ramp(slow, .30, .62)); tone = n.mix(tone, lin(.560, .680, .930), n.ramp(slow, .70, .95))
    piece = n.mix(base, tone, .45); piece = n.mix(piece, lin(.930, .930, .900), n.math("MULTIPLY", n.ramp(n.noise(700, 4, .6), .52, .68), .45))
    crack = n.ramp(n.math("ABSOLUTE", n.off(n.noise(260, 3, .5))), .010, .002)
    piece = n.mix(piece, lin(.12, .10, .09), n.math("MULTIPLY", crack, .55))
    ink = n.mix(lin(.105, .080, .072), lin(.070, .052, .048), n.ramp(n.noise(30, 5, .6), .36, .66))
    color = n.mix(ink, piece, shell)
    hair = swirls(n)
    rough = n.math("ADD", n.sum((n.ramp(n.noise(40, 5, .6), .42, .70), .08), (hair, .13), (shell, .07)), .075, clamp=True)
    return n.done(color, rough, n.math("MULTIPLY", shell, .25), n.sum((shell, .010), (n.noise(80, 2, .4), .030), (hair, -.0015)))


def turnery(item):
    """车光的铜盘面：满是细细的车刀纹，常放炉子的那一圈略亮。"""
    n = Skin("turnery", item)
    ring = n.t.nodes.new("ShaderNodeCombineXYZ"); n.link(n.far, ring.inputs[0]); n.link(n.math("MULTIPLY", n.math("ARCTAN2", n.y, n.x), .004), ring.inputs[1])
    tool, band = n.noise(1, 4, .65, (4200, 260, 1), ring.outputs[0]), n.noise(1, 3, .5, (420, 60, 1), ring.outputs[0])
    cloud, spots = n.noise(28, 8, .64), n.noise(150, 9, .68)
    # 炉脚蹭的一圈。
    foot = n.math("MULTIPLY", n.ramp(n.far, .058, .066), n.ramp(n.far, .090, .078))
    rub = n.sum((n.off(cloud), .45), (n.off(spots), .15), (n.off(band), .4), (foot, .14))
    worn = n.ramp(rub, -.12, .30)
    groove = n.ramp(n.shelter(.0016, False), .93, .70)
    color = n.mix(lin(.690, .520, .300), lin(.780, .605, .360), n.ramp(cloud, .36, .62)); color = n.mix(color, lin(.900, .730, .450), worn)
    color = n.mix(color, lin(.130, .090, .055), n.math("MULTIPLY", groove, .85))
    hair = swirls(n)
    rough = n.math("ADD", n.sum((n.ramp(n.noise(36, 5, .6), .40, .68), .02), (tool, .10), (hair, .05), (groove, .20)), .33, clamp=True)
    return n.done(color, rough, n.math("SUBTRACT", 1, n.math("MULTIPLY", groove, .6)), n.sum((tool, .0060), (band, .012), (hair, -.002)))


EBONY = lin(.120, .088, .076), lin(.185, .135, .110), lin(.290, .205, .155)
ZITAN = lin(.165, .080, .066), lin(.275, .130, .098), lin(.420, .215, .150)
ROSEWOOD = lin(.275, .125, .072), lin(.430, .215, .120), lin(.590, .335, .190)
HUANGHUALI = lin(.390, .205, .100), lin(.580, .340, .170), lin(.730, .480, .260)


def pick(item, part):
    """这一块是什么材料。照 App 里的贴图名和颜色认。"""
    tex, tint = part.get("texture") or "", part["tint"]
    def like(*c): return max(abs(a - b) for a, b in zip(c, tint)) < .03
    if tex == "honed_color":
        kind = silver if like(.84, .82, .78) else copper if like(.74, .40, .27) else verdigris if like(.62, .66, .42) else brass
        return ("beat", *tint), lambda: kind(item, mark="beat")
    if tex == "wood_color":
        look = EBONY if tint[0] < .5 else HUANGHUALI if item == "tamper_fan" else ROSEWOOD if tint[0] > .64 else ZITAN
        return ("wood", look), lambda: timber(item, *look)
    if tex == "bamboo_color":
        if like(.62, .42, .30): return "coir", lambda: hair(item, lin(.360, .190, .110), lin(.560, .350, .205), .62)
        return "bamboo", lambda: bamboo(item)
    if tex in ("jade_color", "gourd_color", "pearl_color"): return tex, lambda: dict(jade_color=jade, gourd_color=gourd, pearl_color=pearl)[tex](item)
    if tex == "marble_color": return tex, lambda: marble(item)
    if tex == "leaf_color": return tex, lambda: leaf(item)
    if tex == "enamel_color": return tex, lambda: cloisonne(item)
    if tex == "luodian_color": return tex, lambda: nacre(item)
    if tex == "bronze_color": return "dark", lambda: dark(item, mark="lathe")
    if tex == "brass_color":
        if like(1, .86, .58) or like(1, .95, .84) or like(.96, .84, .64): return "gold", lambda: gold(item, mark="lathe" if item.startswith("turntable") else "rod")
        if like(.82, .55, .56): return "copper", lambda: copper(item)
        return "brass", lambda: brass(item, mark="lathe" if item.startswith("turntable") else "rod")
    # 没有贴图的：靠颜色和是不是金属认。
    if part["metallic"] > .5:
        if like(1, 1, 1):       # 灰押的盘面，App 里是现算的皮
            kind = dict(tamper_begonia=copper, tamper_lotus=silver).get(item, brass)
            return ("disc", item), lambda: kind(item, mark="lathe")
        if like(.80, .62, .38): return "turnery", lambda: turnery(item)
        if like(.74, .40, .27): return "copper", lambda: copper(item)
        if like(.62, .66, .42): return "verdigris", lambda: verdigris(item)
        if like(.185, .172, .178): return "ink", lambda: inkcopper(item)
        return "silver", lambda: silver(item)
    if like(.60, .735, .655) or like(.50, .67, .59): return "porcelain", lambda: porcelain(item)
    if like(.50, .075, .045): return "red", lambda: lacquer(item, lin(.470, .085, .055), lin(.130, .060, .045), .75)
    if like(.05, .038, .036): return "black", lambda: lacquer(item, lin(.105, .080, .072), lin(.330, .160, .095), .55)
    if like(.86, .80, .68): return "quill", lambda: quill(item)
    if tint[0] > .75: return ("mane", *tint), lambda: hair(item, *(tuple(v * tint[0] ** 2 for v in c) for c in (lin(.780, .690, .540), lin(.930, .905, .850))), .42)
    raise SystemExit(f"{item}：不认识的材料 {tex} {tint}")


# ---------- 网格 ----------

VANES = ("feather_color", "crane_color", "peacock_color", "pheasant_color")
PAD = 8
# 篆模的提柄：三种铜各取一块篆模上的，别的篆模按高矮拉一拉就能用。
GRIPS = dict(grip_brass="mold_lian", grip_silver="mold_baike", grip_black="mold_bianfu")
MOLD = .0032        # 板厚，提柄立在板面上


def load(folder, item):
    """读出各块，按连着的面拆成一片一片。羽片另外做，不进图集。"""
    chunks, vanes = [], []
    rng = np.random.default_rng(7)
    for part in json.loads((folder / f"{GRIPS.get(item, item)}.json").read_text()):
        if item in GRIPS and not part["path"].startswith("/grip"): continue
        get = lambda k, t, w: np.frombuffer(base64.b64decode(part[k]), t).reshape(-1, w)
        p, nrm, uv, tri = get("positions", "<f4", 3), get("normals", "<f4", 3), get("uvs", "<f4", 2), get("indices", "<u4", 3).astype(int)
        if item in GRIPS: p = p - [0, MOLD, 0]
        group = "plate" if part["path"].startswith("/plate") else "base" if part["path"].startswith("/base") else "main"
        if (part.get("texture") or "") in VANES: vanes.append((p, nrm, uv, tri)); continue
        root = np.arange(len(p))
        while True:         # 顶点连成片
            m = root[tri].min(1); new = root.copy()
            for k in range(3): np.minimum.at(new, tri[:, k], m)
            new = new[new]
            if (new == root).all(): break
            root = new
        key, make = pick(item, part)
        for r in np.unique(root[tri[:, 0]]):
            f = tri[root[tri[:, 0]] == r]; used, f = np.unique(f, return_inverse=True); f = f.reshape(-1, 3)
            area = np.linalg.norm(np.cross(p[used][f[:, 1]] - p[used][f[:, 0]], p[used][f[:, 2]] - p[used][f[:, 0]]), axis=1).sum() / 2
            if area < 1e-9: continue
            chunks.append(dict(p=p[used], n=nrm[used], uv=uv[used], f=f, key=key, make=make, group=group, area=area, rand=rng.random(), planar=(part.get("texture") == "honed_color")))
    return chunks, vanes


def stretch(c, uv):
    """贴图坐标走一格，实物上走多远（米）：横竖各一个。"""
    p, f = c["p"], c["f"]
    e1, e2 = p[f[:, 1]] - p[f[:, 0]], p[f[:, 2]] - p[f[:, 0]]
    d1, d2 = uv[f[:, 1]] - uv[f[:, 0]], uv[f[:, 2]] - uv[f[:, 0]]
    det = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
    ok = np.abs(det) > 1e-12
    if not ok.any(): return 0, 0, 0
    du = (e1 * d2[:, 1:] - e2 * d1[:, 1:])[ok] / det[ok, None]; dv = (e2 * d1[:, :1] - e1 * d2[:, :1])[ok] / det[ok, None]
    w = np.linalg.norm(np.cross(e1, e2), axis=1)[ok]
    def top(d):
        s = np.linalg.norm(d, axis=1); o = np.argsort(s); cum = np.cumsum(w[o]); return s[o][np.searchsorted(cum, cum[-1] * .85)]
    return top(du), top(dv), np.abs(det[ok]).sum() / 2


def flatten(c):
    """给一片找一块平铺的坐标，返回 (坐标 0...1, 宽, 高) ，宽高单位米。"""
    p, n, uv = c["p"], c["n"], c["uv"]
    size = p.max(0) - p.min(0)
    facing = np.abs(n[:, 1]).mean()
    if (facing > .93 and min(size[0], size[2]) > .02) or c["planar"]:
        # 平的盘面、铲面：俯视铺开最匀。
        flat = p[:, [0, 2]] * [1, -1]; lo = flat.min(0); wh = np.maximum(flat.max(0) - lo, 1e-5)
        if c["planar"] and facing < .93:    # 铲面的侧边：沿着边走一圈，竖着是厚度
            ang = np.arctan2(flat[:, 1] - flat[:, 1].mean(), flat[:, 0] - flat[:, 0].mean())
            return np.stack([(ang + math.pi) / (2 * math.pi), (p[:, 1] - p[:, 1].min()) / max(size[1], 1e-6)], 1), 2 * (wh[0] + wh[1]), max(size[1], .001)
        return (flat - lo) / wh, *wh
    lo, hi = uv.min(0), uv.max(0); wh = np.maximum(hi - lo, 1e-6)
    su, sv, _ = stretch(c, uv)
    return (uv - lo) / wh, su * wh[0], sv * wh[1]


def pack(chunks, width, limit):
    """一条条码进图集：长的横着放。毛太多，几十根合用一条。返回 (宽, 高)，坐标写进每一片。"""
    slots, shared = [], {}
    for c in chunks:
        at, w, h = flatten(c)
        if h > w: at, w, h = np.stack([at[:, 1], at[:, 0]], 1), h, w
        c["at"] = at
        crowd = sum(1 for o in chunks if o["key"] == c["key"]) > 60
        if crowd:
            k = (c["key"], int(c["rand"] * 24))
            if k in shared: c["slot"] = shared[k]; c["rand"] = shared[k]["rand"]; continue
            slot = shared[k] = dict(w=w, h=h, rand=c["rand"], crowd=True)
        else: slot = dict(w=w, h=h, rand=c["rand"])
        c["slot"] = slot; slots.append(slot)
    slots.sort(key=lambda s: -s["h"])
    density = min((width - 2 * PAD) / max(min(s["w"], .27) for s in slots), 16000)
    while True:
        x = y = PAD; row = 0
        for s in slots:
            pw, ph = min(max(s["w"] * density, 10), width - 2 * PAD), max(s["h"] * density, 6)
            if x + pw + PAD > width: x, y, row = PAD, y + row + PAD, 0
            s["box"] = (x, y, pw, ph); x += pw + PAD; row = max(row, ph)
        height = y + row + PAD
        if height <= limit: break
        density *= .96
    height = int(math.ceil(height / 64) * 64)
    for c in chunks:
        x, y, pw, ph = c["slot"]["box"]
        c["atlas"] = (c["at"] * [pw, ph] + [x, y]) / [width, height]
    print(f"图集 {width}×{height}，一毫米 {density / 1000:.1f} 像素，{len(slots)} 块")
    return width, height


def knobs(c):
    """杆上每一圈鼓起来多少，0 到 1。竹节用。"""
    v = np.round(c["uv"][:, 1], 5); out = np.zeros(len(v), "f4")
    rows = np.unique(v)
    if len(rows) < 20 or len(rows) > 400: return out
    r = np.array([np.linalg.norm(c["p"][v == k] - c["p"][v == k].mean(0), axis=1).mean() for k in rows])
    smooth = np.convolve(np.pad(r, 12, "edge"), np.ones(25) / 25, "valid"); up = np.clip(r - smooth, 0, None)
    if up[3:-3].max() < 1e-5: return out
    up = np.clip(up / np.percentile(up[3:-3], 98), 0, 1); up[:4] = up[-4:] = 0
    return up[np.searchsorted(rows, v)].astype("f4")


def build(chunks, item):
    """全部拼成一个物体，每种材料一个。"""
    skins, order = {}, []
    P, N, U, A, F, M, R, K, G = [], [], [], [], [], [], [], [], []
    base = 0
    for c in chunks:
        if c["key"] not in skins: skins[c["key"]] = c["make"](); order.append(c["key"])
        P.append(c["p"]); N.append(c["n"]); U.append(c["uv"]); A.append(c["atlas"]); F.append(c["f"] + base)
        M += [order.index(c["key"])] * len(c["f"]); R.append(np.full(len(c["p"]), c["rand"])); K.append(knobs(c)); G += [c["group"]] * len(c["f"]); base += len(c["p"])
    P, N, U, A, F = map(np.concatenate, (P, N, U, A, F)); turn = lambda a: np.stack([a[:, 0], -a[:, 2], a[:, 1]], 1)
    m = bpy.data.meshes.new(item); m.from_pydata(turn(P).tolist(), [], F.tolist())
    for name, uv in (("Orig", U), ("Atlas", A)): m.uv_layers.new(name=name).data.foreach_set("uv", uv[F.reshape(-1)].astype("f4").reshape(-1))
    for name, v in (("rand", np.concatenate(R)), ("knob", np.concatenate(K))): m.attributes.new(name, "FLOAT", "POINT").data.foreach_set("value", v.astype("f4"))
    for k in order: m.materials.append(skins[k].mat)
    m.polygons.foreach_set("material_index", np.array(M, "i4")); m.polygons.foreach_set("use_smooth", np.ones(len(F), bool))
    m.normals_split_custom_set_from_vertices(turn(N).tolist())
    m.uv_layers.active = m.uv_layers["Atlas"]; m.uv_layers["Atlas"].active_render = False; m.uv_layers["Orig"].active_render = True
    o = bpy.data.objects.new(item, m); bpy.context.collection.objects.link(o)
    return o, [skins[k] for k in order], dict(P=P, N=N, A=A, F=F, G=np.array(G))


def write(path, o, d, vanes):
    """App 读的网格：四个字节的说明长度、说明、压过的数据。

    每块依次是：位置（16 位，按说明里的 low、size 展开）、法线、切线和它的正反（16 位）、坐标（16 位）、三角形（32 位）。
    """
    m = o.data; m.calc_tangents(uvmap="Atlas")
    t = np.zeros(len(m.loops) * 3, "f4"); s = np.zeros(len(m.loops), "f4"); m.loops.foreach_get("tangent", t); m.loops.foreach_get("bitangent_sign", s)
    t = t.reshape(-1, 3); corner = d["F"].reshape(-1)
    T, S = np.zeros((len(d["P"]), 3)), np.zeros(len(d["P"]))
    np.add.at(T, corner, np.stack([t[:, 0], t[:, 2], -t[:, 1]], 1)); np.add.at(S, corner, s)
    T -= d["N"] * (T * d["N"]).sum(1, keepdims=True); T /= np.maximum(np.linalg.norm(T, axis=1, keepdims=True), 1e-9); S = np.where(S < 0, -1, 1)
    head, blob = [], b""
    def add(name, P, N, T, S, uv, F):
        nonlocal blob
        used, f = np.unique(F, return_inverse=True); P, N, T, S, uv = P[used], N[used], T[used], S[used], uv[used]
        low = P.min(0); size = np.maximum(P.max(0) - low, 1e-9)
        whole = lambda a, k, kind: np.round(np.clip(a, -1, 1) * k).astype(kind).tobytes()
        blob += whole((P - low) / size, 65535, "<u2") + whole(N, 32767, "<i2") + whole(np.concatenate([T, S[:, None]], 1), 32767, "<i2") + whole(np.clip(uv, 0, 1), 65535, "<u2") + f.reshape(-1).astype("<u4").tobytes()
        head.append(dict(name=name, vertices=len(used), indices=int(F.size), low=[float(v) for v in low], size=[float(v) for v in size]))
    for g in dict.fromkeys(d["G"]): add(str(g), d["P"], d["N"], T, S, d["A"], d["F"][d["G"] == g])
    for p, n, uv, f in vanes:
        across = np.tile([1., 0, 0], (len(p), 1)); across -= n * (across * n).sum(1, keepdims=True); across /= np.linalg.norm(across, axis=1, keepdims=True)
        add("vane", p, n, across, np.ones(len(p)), uv, f)
    j = json.dumps(head).encode()
    path.write_bytes(struct.pack("<I", len(j)) + j + zlib.compress(blob, 9)[2:-4])       # 去掉头尾，就是苹果认的那种


# ---------- 烘 ----------

def bake(o, skins, out, item, size, scale, open_=()):
    s = bpy.context.scene; s.cycles.use_denoising = False; s.world = bpy.data.worlds.new("w"); s.world.light_settings.distance = .02
    o.select_set(True); bpy.context.view_layer.objects.active = o
    def one(name, factor, samples, kind, socket=None, linear=True):
        w, h = (max(int(v * scale * factor), 16) for v in size)
        image = bpy.data.images.new(name, w, h)
        if linear: image.colorspace_settings.name = "Non-Color"
        for k in skins:
            target = k.t.nodes.new("ShaderNodeTexImage"); target.image = image; k.t.nodes.active = target
            if socket:
                glow = k.t.nodes.new("ShaderNodeEmission"); v = k.maps.get(socket)
                if v: k.link(v, glow.inputs[0])
                else: glow.inputs[0].default_value = (0, 0, 0, 1)
                k.link(glow.outputs[0], k.out.inputs[0])
            else: k.link(k.bsdf.outputs[0], k.out.inputs[0])
        s.cycles.samples = samples
        bpy.ops.object.bake(type=kind, margin=6, use_clear=True)
        if name == "ao" and open_:
            # 几十根毛合用一条，遮蔽叠在一起会算成全黑：毛是透光的，给一个匀的值。
            px = np.array(image.pixels[:], "f4").reshape(h, w, 4)
            for x, y, pw, ph in open_: px[int(y * h / size[1]):math.ceil((y + ph) * h / size[1]) + 1, int(x * w / size[0]):math.ceil((x + pw) * w / size[0]) + 1, :3] = .9
            image.pixels = px.reshape(-1)
        image.filepath_raw = str(out / f"kit_{item}_{name}.png"); image.file_format = "PNG"; image.save()
    one("color", 1, 24, "EMIT", "color", False)
    one("rough", 1, 24, "EMIT", "rough")
    one("normal", 1, 4, "NORMAL")
    one("ao", .5, 160, "AO")
    if any("metal" in k.maps for k in skins): one("metal", .5, 16, "EMIT", "metal")
    if any("glow" in k.maps for k in skins): one("glow", .5, 16, "EMIT", "glow", False)
    for k in skins: k.link(k.bsdf.outputs[0], k.out.inputs[0])


def look(o, path, width):
    """在书案的灯下拍一张，长的斜着放。"""
    s = bpy.context.scene; scene.room()
    p = np.array([v.co for v in o.data.vertices]); lo, hi = p.min(0), p.max(0); size = hi - lo
    k = .30 / size.max(); o.scale = (k,) * 3
    if size[2] > .1: o.rotation_euler = (0, math.radians(90), math.radians(25))
    bpy.context.view_layer.update()
    q = np.array([o.matrix_world @ v.co for v in o.data.vertices]); lo, hi = q.min(0), q.max(0)
    o.location = -Vector((lo + hi) / 2) + Vector((0, 0, scene.DESK + (hi - lo)[2] / 2))
    desk = scene.wood(); bpy.ops.mesh.primitive_plane_add(size=3, location=(0, 0, scene.DESK)); bpy.context.object.data.materials.append(desk.mat)
    cam = bpy.data.cameras.new("c"); eye = bpy.data.objects.new("c", cam); bpy.context.collection.objects.link(eye); s.camera = eye
    e = math.radians(56); d = Vector((0, -math.cos(e), math.sin(e))); eye.location = d * .8 + Vector((0, 0, scene.DESK)); eye.rotation_euler = d.to_track_quat("Z", "Y").to_euler(); cam.angle = math.radians(25)
    s.render.resolution_x = s.render.resolution_y = width; s.cycles.use_denoising = True; s.cycles.samples = 64
    s.view_settings.view_transform = "AgX"; s.view_settings.look = "AgX - Medium High Contrast"
    s.render.filepath = str(path); bpy.ops.render.render(write_still=True)


def main():
    a = argparse.ArgumentParser(); a.add_argument("dump"); a.add_argument("out"); a.add_argument("items", nargs="+")
    a.add_argument("--scale", type=float, default=1); a.add_argument("--look", action="store_true"); a.add_argument("--only-look", action="store_true")
    o = a.parse_args(sys.argv[sys.argv.index("--") + 1:]); out = Path(o.out); out.mkdir(parents=True, exist_ok=True)
    for item in o.items:
        bpy.ops.wm.read_factory_settings(use_empty=True); scene.engine(32)
        chunks, vanes = load(Path(o.dump), item)
        big = item.startswith("turntable"); size = pack(chunks, 1536 if big else 768 if item in GRIPS else 1344, 1920 if big else 1024)
        body, skins, d = build(chunks, item)
        if not o.only_look:
            write(out / f"kit_{item}.bin", body, d, vanes); bake(body, skins, out, item, size, o.scale, [c["slot"]["box"] for c in chunks if c["slot"].get("crowd")])
        if o.look or o.only_look: look(body, out / f"look_{item}.png", 700)
        print("好了", item)


if __name__ == "__main__": main()
