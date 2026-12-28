"""在 Blender 里搭出和 App 一样的书案，渲染目标图，或者渲染炉子四周的全景图。

    Blender -b --python Tools/blender/scene.py -- 场景.json 输出.png [选项]

`场景.json` 由调试版 App 的 `-sceneDump` 导出，形状和贴图坐标与 App 完全一样。
    --censer bo|li|…        场景里是哪只炉子，名字和 CenserStyle 一样
    --shot rest|work|burn   镜头，和 Studio.swift 里的 Shot 相同
    --probe                 不拍炉子，从炉心往四周拍一张全景图（.exr）
    --bake                  把炉子的颜色、粗糙度、金属、起伏、遮蔽烘成贴图，输出是一个目录
    --ware                  配合 --bake：只烘香瓶、香盒，不烘炉子和桌面
    --studio                只留炉子，换成博物馆拍照的灰底和柔光，和馆藏照片并排比材质用
    --gloss                 烘桌面的反光，每个镜头一张，输出是一个目录
    --bounce                烘香灰映在内壁上的光，输出是一个目录
    --scatter               瓷炉：烘釉里散出来、槽里弹出来的光，输出是一个目录
    --scale .25             配合 --bake：贴图缩小几倍，试的时候用
    --samples 128  --width 660
"""
import argparse, base64, json, math, sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
TEX = ROOT / "XiangZhuan" / "Textures"
SHOTS = dict(rest=(33, .66, .088), work=(58, .63, .060), burn=(46, .60, .034), done=(46, .60, .050))
DESK = -0.096


def at(x, y, z):
    """App 的坐标（y 朝上）换成 Blender 的（z 朝上）。"""
    return Vector((x, -z, y))


# ---------- 材质 ----------

class Nodes:
    def __init__(self, name):
        self.mat = bpy.data.materials.new(name)
        self.mat.use_nodes = True
        self.t = self.mat.node_tree
        self.bsdf = next(n for n in self.t.nodes if n.type == "BSDF_PRINCIPLED")
        self.out = next(n for n in self.t.nodes if n.type == "OUTPUT_MATERIAL")

    def add(self, kind, **values):
        n = self.t.nodes.new(kind)
        for k, v in values.items():
            if k in n.bl_rna.properties: setattr(n, k, v)
            else: n.inputs[k.replace("_", " ")].default_value = v
        return n

    def link(self, a, b): self.t.links.new(a, b)

    def set(self, name, value):
        i = self.bsdf.inputs[name]
        if hasattr(value, "links") or isinstance(value, bpy.types.NodeSocket): self.link(value, i)
        else: i.default_value = value

    def math(self, op, a, b=None, clamp=False):
        n = self.t.nodes.new("ShaderNodeMath"); n.operation = op; n.use_clamp = clamp
        for i, v in enumerate((a, b)):
            if v is None: continue
            if isinstance(v, bpy.types.NodeSocket): self.link(v, n.inputs[i])
            else: n.inputs[i].default_value = v
        return n.outputs[0]

    def ramp(self, x, lo, hi, a=0.0, b=1.0):
        n = self.t.nodes.new("ShaderNodeMapRange"); n.interpolation_type = "SMOOTHSTEP"
        self.link(x, n.inputs["Value"])
        for k, v in zip(("From Min", "From Max", "To Min", "To Max"), (lo, hi, a, b)): n.inputs[k].default_value = v
        return n.outputs["Result"]

    def mix(self, a, b, f):
        n = self.t.nodes.new("ShaderNodeMix"); n.data_type = "RGBA"
        for i, v in ((0, f), (6, a), (7, b)):
            if isinstance(v, bpy.types.NodeSocket): self.link(v, n.inputs[i])
            else: n.inputs[i].default_value = v if i == 0 else (*v, 1)
        return n.outputs[2]

    def noise(self, scale, detail=6, rough=.55, stretch=(1, 1, 1), where=None):
        """按实物的位置取，1 = 一米。"""
        c = self.t.nodes.new("ShaderNodeTexCoord")
        m = self.t.nodes.new("ShaderNodeMapping"); m.inputs["Scale"].default_value = stretch
        self.link(where or c.outputs["Object"], m.inputs["Vector"])
        n = self.t.nodes.new("ShaderNodeTexNoise")
        self.link(m.outputs[0], n.inputs["Vector"])
        n.inputs["Scale"].default_value, n.inputs["Detail"].default_value, n.inputs["Roughness"].default_value = scale, detail, rough
        return n.outputs[0]

    def place(self):
        """这一点的高度、离炉心多远。"""
        p = self.add("ShaderNodeSeparateXYZ"); self.link(self.add("ShaderNodeTexCoord").outputs["Object"], p.inputs[0])
        far = self.math("SQRT", self.math("ADD", self.math("MULTIPLY", p.outputs[0], p.outputs[0]), self.math("MULTIPLY", p.outputs[1], p.outputs[1])))
        return p.outputs, p.outputs[2], far

    def shelter(self, distance, inside):
        """朝外看是遮蔽：越小越凹。朝里看是厚薄：越小越尖、越薄。"""
        a = self.t.nodes.new("ShaderNodeAmbientOcclusion"); a.samples = 16; a.inside = inside; a.only_local = inside; a.inputs["Distance"].default_value = distance
        return a.outputs["AO"]

    def image(self, name, tile=(1, 1), color=True):
        path = next((p for e in ("jpg", "png") if (p := TEX / f"{name}.{e}").exists()), None)
        if not path: return None
        c = self.t.nodes.new("ShaderNodeTexCoord")
        m = self.t.nodes.new("ShaderNodeMapping"); m.inputs["Scale"].default_value = (*tile, 1)
        self.link(c.outputs["UV"], m.inputs["Vector"])
        n = self.t.nodes.new("ShaderNodeTexImage"); n.image = bpy.data.images.load(str(path), check_existing=True)
        if not color: n.image.colorspace_settings.name = "Non-Color"
        self.link(m.outputs[0], n.inputs["Vector"])
        return n.outputs[0]

    def bump(self, height, distance, over=None):
        n = self.t.nodes.new("ShaderNodeBump"); n.inputs["Distance"].default_value = distance
        if over: self.link(over, n.inputs["Normal"])
        self.link(height, n.inputs["Height"])
        return n.outputs[0]


def lin(*c): return tuple(v ** 2.2 for v in c)


def bronze(role="body"):
    """素铜炉的皮：养出来的褐皮，口沿和鼓腹摸得多，磨出了铜；弦线里、底下积垢。

    亮的地方和暗的地方差别主要在粗糙度，交界是清楚的，不是一片晕开的喷漆。
    """
    n = Nodes("bronze")
    geo = n.add("ShaderNodeNewGeometry")
    point = geo.outputs["Pointiness"]
    hollow = n.ramp(point, .492, .45)
    pos = n.add("ShaderNodeSeparateXYZ"); n.link(n.add("ShaderNodeTexCoord").outputs["Object"], pos.inputs[0])
    height = pos.outputs[2]
    # 口沿：手最常碰的地方。圆唇的顶上和外侧最亮，里侧往下慢慢暗。
    ridge = n.ramp(height, .0088, .0150)
    belly = n.math("MULTIPLY", n.ramp(height, -.050, -.022), n.ramp(height, .006, -.012))
    low = n.ramp(height, -.040, -.074)
    cloud, spots, fine = n.noise(17, 8, .62), n.noise(70, 10, .68), n.noise(900, 4, .6)
    # 磨损：棱最重，肚子其次，被斑驳咬出清楚的边。
    rub = n.math("ADD", n.math("MULTIPLY", ridge, .62), n.math("MULTIPLY", belly, .34))
    rub = n.math("ADD", rub, n.math("MULTIPLY", n.math("SUBTRACT", cloud, .5), 1.25))
    rub = n.math("ADD", rub, n.math("MULTIPLY", n.math("SUBTRACT", spots, .5), .75))
    bare = n.ramp(rub, .30, .47)
    grime = n.math("MAXIMUM", hollow, n.math("MULTIPLY", low, n.ramp(spots, .35, .62)), clamp=True)
    # 皮色两层：红褐和近黑。
    skin = n.mix(lin(.66, .47, .31), lin(.43, .29, .20), n.ramp(n.noise(28, 9, .66), .40, .60))
    color = n.mix(skin, lin(.93, .76, .50), bare)
    color = n.mix(color, lin(.13, .095, .075), n.math("MULTIPLY", grime, .85))
    # 擦布带不走的黑点。
    pit = n.ramp(n.noise(310, 3, .5), .70, .76)
    color = n.mix(color, lin(.14, .12, .095), n.math("MULTIPLY", pit, .8))
    # 细划痕：绕着炉身走的多，横七竖八的少。长长的噪声取一条细线。
    uv = n.add("ShaderNodeTexCoord").outputs["UV"]
    lines = n.noise(1, 3, .5, (9, 520, 1), uv)
    cross = n.noise(1, 3, .5, (260, 26, 1), uv)
    scratch = n.math("MAXIMUM", n.ramp(lines, .635, .68), n.math("MULTIPLY", n.ramp(cross, .67, .71), .7))
    smudge = n.ramp(n.noise(38, 5, .6, (1, 1, 2.2)), .42, .66)
    rough = n.ramp(bare, 0, 1, .185, .075)
    rough = n.math("ADD", rough, n.math("MULTIPLY", smudge, .13))
    rough = n.math("ADD", rough, n.math("MULTIPLY", scratch, .10))
    rough = n.math("ADD", rough, n.math("MULTIPLY", grime, .26))
    rough = n.math("ADD", rough, n.math("MULTIPLY", pit, .25), clamp=True)
    n.set("Base Color", color)
    n.set("Metallic", n.math("SUBTRACT", 1, n.math("MULTIPLY", n.math("MAXIMUM", grime, pit), .75)))
    n.set("Roughness", rough)
    # 起伏：铸坯磨光后留下的缓慢不平，让倒影微微扭动；划痕和坑是浅的。
    wave = n.math("MULTIPLY", n.noise(60, 2, .4), .10)
    h = n.math("ADD", wave, n.math("MULTIPLY", fine, .010))
    h = n.math("SUBTRACT", h, n.math("MULTIPLY", scratch, .008))
    h = n.math("SUBTRACT", h, n.math("MULTIPLY", pit, .05))
    h = n.math("ADD", h, n.math("MULTIPLY", bare, -.012))
    n.set("Normal", n.bump(h, .001))
    n.maps = dict(color=color, rough=rough, metal=n.bsdf.inputs["Metallic"].links[0].from_socket)
    return n


def glaze(role, body, pooled_color, thin, bubble, crackle, clay, gloss, ribs=False, strings=None, petals=False):
    """厚釉：积在凹处的深，棱上流薄了，透出胎色；足底没有釉。厚薄用遮蔽算，几块拼起来的地方也连得上。

    body、clay 是两种颜色，中间慢慢过渡；crackle 是几层开片，每层 (疏密, 线宽, 从哪到哪算有, 颜色, 深浅, 弯多少)；
    ribs 是三足出筋；strings 是直筒的半径，比它鼓出来的就是弦纹；petals 是十二瓣，瓣沟里积釉。
    """
    n = Nodes("glaze")
    ground = -.082 if role != "ware" else DESK      # 炉子站在转盘上，瓶和盒站在桌上
    pos, height, far = n.place()
    cloud, mist, fine = n.noise(13, 5, .55), n.noise(60, 6, .6), n.noise(1500, 3, .6)
    wander = n.math("MULTIPLY", n.math("SUBTRACT", cloud, .5), .22)
    # 凹处积釉。越往下釉越厚，流到足根停住。
    hollow = n.ramp(n.math("ADD", n.shelter(.022, False), wander), .78, .36)
    drip = n.math("MULTIPLY", n.ramp(height, .004, -.056), .34)
    pooled = n.math("ADD", n.math("MULTIPLY", hollow, .85), n.math("ADD", drip, n.math("MULTIPLY", n.math("SUBTRACT", mist, .5), .30)), clamp=True)
    # 棱上流薄：从里往外看，近处就是另一面，说明这里又窄又尖。
    # 瓶和盒壁薄，看得太远会把整面壁都当成棱。
    edge = n.ramp(n.math("ADD", n.shelter(.0042 if role != "ware" else .0013, True), n.math("MULTIPLY", wander, .5)), .46, .10)
    # 足根埋在炉腹里，那里的边不是真的棱。
    if role in ("leg", "foot"): edge = n.math("MULTIPLY", edge, n.ramp(height, -.062, -.070))
    rib = None
    if strings and role == "body":
        # 弦纹：釉从棱上淌下去，露出一线胎色，正好积在下边。
        ring = n.math("MULTIPLY", n.ramp(n.math("ADD", far, n.math("MULTIPLY", n.math("SUBTRACT", mist, .5), .0005)), strings + .0004, strings + .0012), n.ramp(height, .0128, .0118))
        edge = n.math("MAXIMUM", edge, n.math("MULTIPLY", ring, .72))
    if ribs and role != "ware":
        # 出筋：胎上起一道细棱，从肩走到足尖，釉流薄了，正中透白。三只足各一道，对着足的正中。
        turn = n.math("ARCTAN2", n.math("MULTIPLY", pos[1], -1), pos[0])
        off = n.t.nodes.new("ShaderNodeMath"); off.operation = "WRAP"
        n.link(n.math("SUBTRACT", turn, math.pi / 2), off.inputs[0]); off.inputs[1].default_value, off.inputs[2].default_value = math.pi / 3, -math.pi / 3
        side = n.math("ABSOLUTE", n.math("MULTIPLY", far, n.math("SINE", off.outputs[0])))
        side = n.math("ADD", side, n.math("MULTIPLY", n.math("SUBTRACT", mist, .5), .0007))
        reach = n.math("MULTIPLY", n.math("MULTIPLY", n.ramp(height, -.007, -.024), n.ramp(height, -.0785, -.070)), n.ramp(far, .076, .081))
        rib = n.math("MULTIPLY", n.ramp(side, .0036, .0002), reach)
        edge = n.math("MAXIMUM", edge, n.math("MULTIPLY", n.ramp(side, .0021, .0003), n.math("MULTIPLY", reach, .92)))
    if petals and role == "body":
        # 瓣沟里釉流得慢，积得厚；瓣的正中鼓起来，釉薄发白。圈足和盛灰的内壁是正圆的，没有瓣。
        turn = n.math("ARCTAN2", pos[1], pos[0])
        crest = n.math("ABSOLUTE", n.math("COSINE", n.math("MULTIPLY", turn, 6)))
        crest = n.math("ADD", crest, n.math("MULTIPLY", n.math("SUBTRACT", mist, .5), .22))
        reach = n.math("MULTIPLY", n.ramp(far, .072, .100), n.ramp(height, .0200, .0150))
        pooled = n.math("MAXIMUM", pooled, n.math("MULTIPLY", n.math("MULTIPLY", n.ramp(crest, .46, .02), reach), .92))
        edge = n.math("MAXIMUM", edge, n.math("MULTIPLY", n.math("MULTIPLY", n.ramp(crest, .80, 1.04), reach), .34))
    color = n.mix(n.mix(*body, n.ramp(cloud, .36, .64)), pooled_color, pooled)
    color = n.mix(color, thin, n.math("MULTIPLY", edge, .88))
    # 釉里的小气泡：细细一层亮点，看着才是乳浊的，不是透明的漆。
    color = n.mix(color, bubble, n.math("MULTIPLY", n.ramp(fine, .56, .70), .20))
    # 开片：细得要凑近才看得见。
    crack = None
    for scale, line, (few, many), stain, depth, bend in crackle:
        # 裂纹要弯，但不能抖：扭的幅度得比一片小得多。
        warp = n.t.nodes.new("ShaderNodeMix"); warp.data_type = "VECTOR"; warp.inputs[0].default_value = bend
        n.link(n.add("ShaderNodeTexCoord").outputs["Object"], warp.inputs[4])
        jitter = n.t.nodes.new("ShaderNodeTexNoise"); jitter.inputs["Scale"].default_value = 55; n.link(jitter.outputs["Color"], warp.inputs[5])
        net = n.t.nodes.new("ShaderNodeTexVoronoi"); net.feature = "DISTANCE_TO_EDGE"; net.inputs["Scale"].default_value = scale
        n.link(warp.outputs[1], net.inputs["Vector"])
        one = n.math("MULTIPLY", n.ramp(net.outputs["Distance"], line, line * .25), n.ramp(n.noise(16, 3, .5), few, many))
        color = n.mix(color, stain, n.math("MULTIPLY", one, depth))
        crack = n.math("MAXIMUM", crack, one) if crack else one
    # 针眼和铁点。
    pin = n.ramp(n.noise(270, 2, .45), .755, .785)
    color = n.mix(color, lin(.36, .30, .22), n.math("MULTIPLY", pin, .65))
    # 足底刮了釉，露出胎。
    ragged = n.math("MULTIPLY", n.math("SUBTRACT", mist, .5), .0016)
    bare = n.ramp(n.math("ADD", height, ragged), ground + .0028, ground + .0021)
    halo = n.math("MULTIPLY", n.ramp(n.math("ADD", height, ragged), ground + .0044, ground + .0028), .55)
    color = n.mix(color, lin(.70, .60, .46), halo)
    color = n.mix(color, n.mix(*clay, n.ramp(mist, .4, .62)), bare)
    # 釉面亮，摸得多的地方有一点点雾。
    smudge = n.ramp(n.noise(30, 5, .6, (1, 1, 2.0)), .42, .68)
    rough = n.math("ADD", n.math("MULTIPLY", smudge, .10), gloss)
    rough = n.math("ADD", rough, n.math("MULTIPLY", crack, .10))
    rough = n.math("ADD", rough, n.math("MULTIPLY", n.math("MAXIMUM", bare, pin), .62), clamp=True)
    n.set("Base Color", color); n.set("Metallic", 0); n.set("Roughness", rough); n.set("Specular IOR Level", .55)
    n.set("Subsurface Weight", .55); n.set("Subsurface Radius", (.8, 1.0, .85)); n.set("Subsurface Scale", .0035)
    # 厚釉像一层凝住的水，倒影微微地扭；针眼是小坑。
    h = n.math("ADD", n.math("MULTIPLY", n.noise(42, 2, .4), .16), n.math("MULTIPLY", n.noise(170, 2, .5), .016))
    h = n.math("SUBTRACT", h, n.math("MULTIPLY", pin, .05))
    h = n.math("SUBTRACT", h, n.math("MULTIPLY", crack, .006))
    h = n.math("ADD", h, n.math("MULTIPLY", n.math("MULTIPLY", bare, fine), .03))
    if rib: h = n.math("ADD", h, n.math("MULTIPLY", rib, 1.0))
    n.set("Normal", n.bump(h, .001))
    n.maps = dict(color=color, rough=rough)
    return n


def celadon(role="body"):
    """龙泉粉青釉，照大都会 51046 那类南宋鬲式炉调的：棱上、筋上透出白胎，足底胎里的铁烧成了朱红。"""
    return glaze(role, (lin(.610, .710, .625), lin(.555, .680, .605)), lin(.345, .505, .420), lin(.86, .855, .775), lin(.76, .82, .76),
                 [(62, .016, (.54, .66), lin(.42, .47, .38), .20, .012)], (lin(.50, .27, .17), lin(.36, .19, .13)), .115, ribs=True)


def ruyao(role="body"):
    """汝窑天青釉，照克利夫兰 1957.40 那件调的：釉不透，光润而不刺眼，满身细开片；弦纹上釉薄，泛一线粉胎色。"""
    return glaze(role, (lin(.625, .695, .690), lin(.575, .655, .665)), lin(.445, .540, .560), lin(.775, .735, .675), lin(.74, .785, .775),
                 [(72, .020, (.22, .44), lin(.38, .42, .41), .42, .0028), (170, .034, (.40, .60), lin(.46, .54, .54), .30, .0016)], (lin(.66, .58, .47), lin(.55, .47, .37)), .165, strings=.1090)


def moonwhite(role="body"):
    """钧窑月白釉：乳浊的白里透天蓝，光是从釉里头散出来的；厚处发蓝，口沿和瓣脊上流薄了泛米白，足底露出芝酱色的胎。"""
    return glaze(role, (lin(.795, .855, .880), lin(.735, .815, .860)), lin(.535, .680, .785), lin(.915, .895, .835), lin(.905, .930, .935),
                 [(84, .012, (.66, .80), lin(.62, .71, .76), .14, .010)], (lin(.47, .34, .24), lin(.36, .25, .175)), .135, petals=True)


def patina(role, skin, thin, bare, metal, gloss, ear, wear=0.0, mottle=1.0):
    """宣炉的皮：一层匀净的养色，油润，不是喷漆。棱上、耳上、口沿摸得多，先透出底下的暖色，再露出铜。

    skin 是深浅两种皮色，thin 是快磨穿时的颜色，bare 是铜。metal 是皮本身有多像金属，ear 是耳朵从多高往上算常摸到的。
    """
    n = Nodes("patina")
    pos, height, far = n.place()
    cloud, spots, fine = n.noise(15, 7, .6), n.noise(85, 9, .66), n.noise(900, 4, .6)
    hollow = n.ramp(n.math("ADD", n.shelter(.014, False), n.math("MULTIPLY", n.math("SUBTRACT", spots, .5), .3)), .58, .22)
    if role in ("body", "neck"): touch = n.math("MAXIMUM", n.ramp(height, .0130, .0176), n.math("MULTIPLY", n.math("MULTIPLY", n.ramp(height, -.046, -.026), n.ramp(height, .002, -.014)), .22))
    elif role == "ear": touch = n.ramp(height, *ear)
    elif role == "leg": touch = n.math("MULTIPLY", n.ramp(height, -.070, -.0805), .7)
    else: touch = n.math("MULTIPLY", cloud, .12)
    edge = n.ramp(n.shelter(.0030 if role != "ware" else .0011, True), .46, .16)
    if role == "leg": edge = n.math("MULTIPLY", edge, n.ramp(height, -.066, -.076))
    if role == "ear": edge = n.math("MULTIPLY", edge, .3)
    rub = n.math("ADD", n.math("MULTIPLY", edge, .34), n.math("MULTIPLY", touch, .47))
    rub = n.math("ADD", rub, n.math("MULTIPLY", n.math("SUBTRACT", cloud, .5), .55))
    rub = n.math("ADD", rub, n.math("MULTIPLY", n.math("SUBTRACT", spots, .5), .42 * mottle))
    rub = n.math("ADD", rub, wear)
    warm, worn = n.ramp(rub, .16, .50), n.ramp(rub, .46, .60)
    grime = n.math("MULTIPLY", hollow, n.ramp(spots, .30, .56, .55, 1))
    color = n.mix(*skin, n.ramp(n.math("ADD", n.math("MULTIPLY", n.noise(24, 8, .64), .75), n.math("MULTIPLY", spots, .25)), .40, .60))
    color = n.mix(color, thin, n.math("MULTIPLY", warm, .75))
    color = n.mix(color, bare, worn)
    color = n.mix(color, tuple(v * .22 for v in skin[1]), n.math("MULTIPLY", grime, .8))
    pit = n.ramp(n.noise(330, 3, .5), .71, .77)
    color = n.mix(color, tuple(v * .25 for v in skin[1]), n.math("MULTIPLY", pit, .7))
    uv = n.add("ShaderNodeTexCoord").outputs["UV"]
    scratch = n.math("MAXIMUM", n.ramp(n.noise(1, 3, .5, (9, 520, 1), uv), .645, .69), n.math("MULTIPLY", n.ramp(n.noise(1, 3, .5, (260, 26, 1), uv), .68, .72), .6))
    smudge = n.ramp(n.noise(34, 5, .6, (1, 1, 2.2)), .42, .68)
    rough = n.math("ADD", n.math("MULTIPLY", smudge, .12), n.math("ADD", n.math("MULTIPLY", worn, -.03), gloss))
    rough = n.math("ADD", rough, n.math("MULTIPLY", scratch, .07))
    rough = n.math("ADD", rough, n.math("MULTIPLY", n.math("MAXIMUM", grime, pit), .30), clamp=True)
    metallic = n.math("MULTIPLY", n.ramp(worn, 0, 1, metal, 1), n.math("SUBTRACT", 1, n.math("MULTIPLY", n.math("MAXIMUM", grime, pit), .7)))
    n.set("Base Color", color); n.set("Metallic", metallic); n.set("Roughness", rough)
    h = n.math("ADD", n.math("MULTIPLY", n.noise(55, 2, .4), .10), n.math("MULTIPLY", fine, .007))
    h = n.math("SUBTRACT", h, n.math("MULTIPLY", scratch, .006))
    h = n.math("SUBTRACT", h, n.math("MULTIPLY", pit, .05))
    h = n.math("ADD", h, n.math("MULTIPLY", worn, -.010))
    n.set("Normal", n.bump(h, .001))
    n.maps = dict(color=color, rough=rough, metal=metallic)
    return n


def chestnut(role="body"):
    """桥耳宣炉：栗壳色，沉着，暗处近黑，亮处透红。"""
    return patina(role, (lin(.43, .295, .215), lin(.285, .195, .145)), lin(.60, .40, .26), lin(.92, .74, .48), .80, .18, (.012, .034), wear=.03)


def date(role="body"):
    """蚰耳宣炉：枣红皮，像上过一层薄漆，比栗壳色亮；底下的原座还是栗壳色。"""
    if role == "seat": return chestnut(role)
    return patina(role, (lin(.525, .245, .165), lin(.385, .165, .115)), lin(.70, .40, .24), lin(.92, .73, .47), .60, .145, (-.008, .006), wear=.03, mottle=.8)


def gilded(role="body"):
    """鎏金：火镀的金，缎面一样的光，深浅不匀。凹处积着百年的黑垢，凸处的金磨薄了，透出红铜。"""
    n = Nodes("gilded")
    pos, height, far = n.place()
    cloud, spots, fine = n.noise(18, 7, .6), n.noise(90, 9, .66), n.noise(1100, 4, .6)
    hollow = n.ramp(n.math("ADD", n.shelter(.012, False), n.math("MULTIPLY", n.math("SUBTRACT", spots, .5), .35)), .60, .22)
    edge = n.ramp(n.shelter(.0026 if role != "ware" else .0011, True), .44, .16)
    if role == "leg": edge = n.math("MULTIPLY", edge, n.ramp(height, -.066, -.076))
    if role == "ear": edge = n.math("MULTIPLY", n.ramp(height, .022, .048), .7)
    over = None
    if role == "body":
        # 錾花：地子上密密的珍珠点，花叶凸起。贴图和 App 里原来那张一样，铺法也一样。
        tile = (7, 1.4)
        shine = n.t.nodes.new("ShaderNodeRGBToBW"); n.link(n.image("gilt_color", tile), shine.inputs[0])
        relief = n.ramp(shine.outputs[0], .10, .42)
        hollow = n.math("MAXIMUM", hollow, n.math("MULTIPLY", n.math("SUBTRACT", 1, relief), .92))
        edge = n.math("MULTIPLY", n.ramp(shine.outputs[0], .46, .66), .55)
        nm = n.t.nodes.new("ShaderNodeNormalMap"); nm.inputs["Strength"].default_value = 1.0
        n.link(n.image("gilt_normal", tile, False), nm.inputs["Color"]); over = nm.outputs[0]
    rub = n.math("ADD", n.math("MULTIPLY", edge, .40), n.math("MULTIPLY", n.math("SUBTRACT", cloud, .5), .60))
    rub = n.math("ADD", rub, n.math("MULTIPLY", n.math("SUBTRACT", spots, .5), .60))
    worn = n.ramp(rub, .36, .52)
    color = n.mix(lin(.965, .785, .475), lin(.905, .690, .385), n.ramp(n.noise(26, 8, .64), .40, .62))
    color = n.mix(color, lin(.70, .435, .29), n.math("MULTIPLY", worn, .75))
    color = n.mix(color, lin(.27, .175, .105), n.math("MULTIPLY", hollow, .78))
    pit = n.ramp(n.noise(340, 3, .5), .70, .76)
    color = n.mix(color, lin(.22, .15, .10), n.math("MULTIPLY", pit, .8))
    uv = n.add("ShaderNodeTexCoord").outputs["UV"]
    # 磨光时顺着一个方向压过，留下一缕缕的亮痕。
    burnish = n.noise(1, 4, .6, (14, 260, 1), uv)
    smudge = n.ramp(n.noise(30, 5, .6, (1, 1, 2.2)), .42, .68)
    rough = n.math("ADD", n.math("MULTIPLY", smudge, .10), n.math("ADD", n.math("MULTIPLY", burnish, .14), .115))
    rough = n.math("ADD", rough, n.math("MULTIPLY", n.math("MAXIMUM", hollow, pit), .28), clamp=True)
    metallic = n.math("SUBTRACT", 1, n.math("MULTIPLY", n.math("MAXIMUM", hollow, pit), .55))
    n.set("Base Color", color); n.set("Metallic", metallic); n.set("Roughness", rough)
    h = n.math("ADD", n.math("MULTIPLY", n.noise(70, 3, .45), .11), n.math("MULTIPLY", fine, .010))
    h = n.math("ADD", h, n.math("MULTIPLY", burnish, .012))
    h = n.math("SUBTRACT", h, n.math("MULTIPLY", pit, .05))
    n.set("Normal", n.bump(h, .001, over))
    n.maps = dict(color=color, rough=rough, metal=metallic)
    return n


# 一只炉子由哪几块拼成，照 CenserModels.swift 里的顺序；同名的共用一套图。
ROLES = dict(bo=["body"], li=["body"] + ["leg"] * 3, qiaoer=["body"] + ["leg"] * 3 + ["ear"] * 2, ru=["body"] + ["foot"] * 3,
             youer=["seat", "body"] + ["ear"] * 2, gilt=["base", "body", "neck"] + ["leg"] * 3 + ["ear"] * 2, jun=["body"])
# 每只炉子的材质。名字和 App 里的 CenserStyle 一样。
SKINS = dict(bo=bronze, li=celadon, qiaoer=chestnut, ru=ruyao, youer=date, gilt=gilded, jun=moonwhite)
GLAZED = {"li", "ru", "jun"}
# 香瓶、香盒、盒盖在场景里的位置，照 Workbench.swift。素铜炉那套没有烘。
WARE = {"/1/7": "vase", "/1/8": "box", "/1/9": "lid"}
# 皮色深的几只，香灰映在内壁上的光要压多少。
DARK = dict(qiaoer=.45, youer=.5)
# 釉里散出来的光 App 不算，看着偏暗，底色提亮多少补回来。
LIFT = dict(ru=1.095)
# 炉口内壁在哪一块上。
INNER = dict(gilt="neck")
# 贴图多大。没列的是一千见方。
SIZES = dict(body=(4096, 1536), neck=(4096, 1024), seat=(4096, 512), base=(1024, 256), ear=(512, 1024), foot=(512, 1024), vase=(1024, 512), box=(1024, 512), lid=(1024, 512))


def powdery(name, tint, texture, tile, grain):
    """灰和粉：哑的，近看是一粒粒的。"""
    n = Nodes(name)
    speck, clump = n.noise(5200, 3, .7), n.noise(420, 6, .65)
    def times(a, b):
        m = n.t.nodes.new("ShaderNodeMix"); m.data_type = "RGBA"; m.blend_type = "MULTIPLY"; m.inputs[0].default_value = 1
        n.link(a, m.inputs[6])
        if isinstance(b, tuple): m.inputs[7].default_value = (*b, 1)
        else: n.link(b, m.inputs[7])
        return m.outputs[2]
    n.set("Base Color", times(times(n.image(texture, tile), tint), n.math("ADD", n.math("MULTIPLY", speck, .55), .72)))
    n.set("Roughness", 1.0); n.set("Specular IOR Level", .12)
    n.set("Normal", n.bump(n.math("ADD", n.math("MULTIPLY", speck, grain), n.math("MULTIPLY", clump, grain * 2.2)), .001))
    return n


def ash():
    """压平的香灰：极细的干粉。压得实的地方平，松的地方有小坑和细粒；灰押转着压过，留下很淡的弧。"""
    n = Nodes("ash")
    where = n.add("ShaderNodeTexCoord").outputs["Object"]
    def grains(scale):
        v = n.t.nodes.new("ShaderNodeTexVoronoi"); n.link(where, v.inputs["Vector"]); v.inputs["Scale"].default_value = scale
        return v
    sep = n.add("ShaderNodeSeparateXYZ"); n.link(where, sep.inputs[0])
    reach = n.math("SQRT", n.math("ADD", n.math("MULTIPLY", sep.outputs[0], sep.outputs[0]), n.math("MULTIPLY", sep.outputs[1], sep.outputs[1])))
    patch = n.noise(34, 6, .62)
    loose = n.ramp(patch, .46, .62)                       # 没压实的地方
    dust, crumb = n.noise(3600, 4, .75), grains(620)
    lump = n.ramp(crumb.outputs["Distance"], .42, .10)     # 细粒
    some = n.t.nodes.new("ShaderNodeSeparateColor"); n.link(crumb.outputs["Color"], some.inputs[0])
    lump = n.math("MULTIPLY", lump, n.ramp(some.outputs[0], .80, .96))
    pits = n.ramp(n.noise(520, 5, .7), .60, .74)
    ring = n.t.nodes.new("ShaderNodeCombineXYZ"); n.link(n.math("MULTIPLY", reach, 210), ring.inputs[0]); n.link(n.math("MULTIPLY", patch, 1.2), ring.inputs[1])
    arc = n.noise(1, 3, .5, (1, 1, 1), ring.outputs[0])
    # 新灰又白又细：几乎没有色斑，只有很淡的冷暖。
    color = n.mix(lin(.905, .90, .89), lin(.885, .878, .865), n.ramp(n.noise(21, 8, .6), .36, .66))
    color = n.mix(color, lin(.95, .945, .935), n.math("MULTIPLY", lump, .3))
    color = n.mix(color, lin(.47, .44, .41), n.math("MULTIPLY", n.ramp(n.noise(1500, 2, .5), .71, .77), .45))   # 没烧尽的黑点
    color = n.mix(color, lin(.74, .73, .715), n.math("MULTIPLY", pits, .35))
    n.set("Base Color", color); n.set("Roughness", 1.0); n.set("Specular IOR Level", .06)
    h = n.math("MULTIPLY", dust, .10)
    h = n.math("ADD", h, n.math("MULTIPLY", lump, .10))
    h = n.math("SUBTRACT", h, n.math("MULTIPLY", n.math("MULTIPLY", pits, n.math("ADD", loose, .3)), .22))
    h = n.math("ADD", h, n.math("MULTIPLY", n.noise(170, 6, .62), .30))
    h = n.math("ADD", h, n.math("MULTIPLY", arc, .22))
    n.set("Normal", n.bump(h, .002))
    n.maps = dict(color=color)
    return n


def wood(tint=(1, 1, 1), tile=(5, 5), coat=.0, rough=1.0):
    n = Nodes("wood")
    base = n.image("wood_color", tile)
    m = n.t.nodes.new("ShaderNodeMix"); m.data_type = "RGBA"; m.blend_type = "MULTIPLY"; m.inputs[0].default_value = 1
    n.link(base, m.inputs[6]); m.inputs[7].default_value = (*tint, 1)
    n.set("Base Color", m.outputs[2])
    r = n.t.nodes.new("ShaderNodeSeparateColor"); n.link(n.image("wood_rough", tile, False), r.inputs[0])
    # 上过蜡、用旧了：手擦过的地方亮，落灰的地方哑，所以倒影断断续续。
    wax = n.ramp(n.noise(6.5, 6, .6, (1, 1.6, 1)), .38, .64)
    dust = n.ramp(n.noise(2600, 2, .6), .70, .76)
    q = n.math("ADD", n.math("MULTIPLY", r.outputs[0], .62 * rough), n.math("MULTIPLY", wax, .20))
    n.set("Roughness", n.math("ADD", q, n.math("MULTIPLY", dust, .3), clamp=True))
    n.set("Specular IOR Level", .5)
    n.set("Coat Weight", coat); n.set("Coat Roughness", .16)
    nm = n.t.nodes.new("ShaderNodeNormalMap"); nm.inputs["Strength"].default_value = .7
    n.link(n.image("wood_normal", tile, False), nm.inputs["Color"])
    n.set("Normal", nm.outputs[0])
    return n


def ember(texture):
    """火线那一小段：贴图里已经有灰、焦和粉，外加自己发的光。"""
    n = Nodes(texture)
    n.set("Base Color", n.image(texture)); n.set("Roughness", 1.0); n.set("Specular IOR Level", .1)
    n.set("Emission Color", n.image("ember_glow")); n.set("Emission Strength", 9.0)
    n.set("Normal", n.bump(n.noise(5200, 3, .7), .0002))
    return n


def feather(texture):
    n = Nodes(texture)
    n.set("Base Color", n.image(texture)); n.set("Roughness", .85)
    a = n.t.nodes.new("ShaderNodeSeparateColor"); n.link(n.image(texture.replace("color", "alpha"), color=False), a.inputs[0])
    n.set("Alpha", n.ramp(a.outputs[0], .4, .5))
    return n


def plain(part):
    """其他小件：照 App 里的数值来，金属的加一点细节。"""
    n = Nodes("plain")
    aged = part["metallic"] > .5 and not part.get("texture") and min(part["tint"]) > .99
    tint = lin(.80, .63, .40) if aged else lin(*part["tint"])
    base = n.image(part["texture"], part["tile"]) if part.get("texture") else None
    if base:
        m = n.t.nodes.new("ShaderNodeMix"); m.data_type = "RGBA"; m.blend_type = "MULTIPLY"; m.inputs[0].default_value = 1
        n.link(base, m.inputs[6]); m.inputs[7].default_value = (*tint, 1)
        n.set("Base Color", m.outputs[2])
    else:
        n.set("Base Color", (*tint, 1))
    n.set("Metallic", min(part["metallic"], 1))
    r = .33 if part["metallic"] > .5 else min(part["roughness"], 1)
    n.set("Roughness", n.math("ADD", r - .10, n.math("MULTIPLY", n.noise(300, 5, .6), .20)))
    n.set("Coat Weight", part["clearcoat"]); n.set("Coat Roughness", part["clearcoatRoughness"])
    return n


# ---------- 场景 ----------

def mesh(name, part, material):
    p = np.frombuffer(base64.b64decode(part["positions"]), "<f4").reshape(-1, 3)
    nrm = np.frombuffer(base64.b64decode(part["normals"]), "<f4").reshape(-1, 3)
    uv = np.frombuffer(base64.b64decode(part["uvs"]), "<f4").reshape(-1, 2)
    tri = np.frombuffer(base64.b64decode(part["indices"]), "<u4").reshape(-1, 3)
    p = np.stack([p[:, 0], -p[:, 2], p[:, 1]], 1)
    m = bpy.data.meshes.new(name)
    m.from_pydata(p.tolist(), [], tri.tolist())
    if len(uv):
        layer = m.uv_layers.new(name="UVMap")
        layer.data.foreach_set("uv", uv[tri.reshape(-1)].astype("f4").reshape(-1))
    m.polygons.foreach_set("use_smooth", np.ones(len(tri), bool))
    if len(nrm):
        nn = np.stack([nrm[:, 0], -nrm[:, 2], nrm[:, 1]], 1)
        m.normals_split_custom_set_from_vertices(nn.tolist())
    m.materials.append(material)
    o = bpy.data.objects.new(name, m)
    bpy.context.collection.objects.link(o)
    return o


def room():
    """暗屋子、左后方一盏纸灯、右边一扇冷窗、身后一面被照亮的墙。方位和 RoomLight 一致。"""
    def glow(name, color, power):
        n = Nodes(name); e = n.add("ShaderNodeEmission", Color=(*color, 1), Strength=power)
        n.link(e.outputs[0], n.out.inputs["Surface"]); return n
    def panel(name, az, el, dist, w, h, mat, spin=0):
        a, e = math.radians(az), math.radians(el)
        d = Vector((math.sin(a) * math.cos(e), math.cos(a) * math.cos(e), math.sin(e)))
        me = bpy.data.meshes.new(name)
        me.from_pydata([(-w/2, -h/2, 0), (w/2, -h/2, 0), (w/2, h/2, 0), (-w/2, h/2, 0)], [], [(0, 1, 2, 3)])
        me.materials.append(mat)
        o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o)
        o.matrix_world = Matrix.Translation(d * dist) @ d.to_track_quat("-Z", "Y").to_matrix().to_4x4() @ Matrix.Rotation(math.pi, 4, "Y")
        return o
    # 纸灯：圆筒形，竹骨隔成一格格，中间最亮。
    lamp = glow("lamp", (1, .76, .50), 1)
    z = lamp.noise(1, 0); sep = lamp.add("ShaderNodeSeparateXYZ"); lamp.link(lamp.add("ShaderNodeTexCoord").outputs["Object"], sep.inputs[0])
    rib = lamp.ramp(lamp.math("ABSOLUTE", lamp.math("SUBTRACT", lamp.math("FRACT", lamp.math("MULTIPLY", sep.outputs[2], 26)), .5)), .40, .47, 1, .35)
    core = lamp.ramp(lamp.math("ABSOLUTE", sep.outputs[2]), .13, .02, .45, 1.0)
    e = next(x for x in lamp.t.nodes if x.type == "EMISSION")
    lamp.link(lamp.math("MULTIPLY", lamp.math("MULTIPLY", rib, core), 230), e.inputs["Strength"])
    bpy.ops.mesh.primitive_cylinder_add(radius=.085, depth=.25, vertices=64, location=at(-.90, .68, -.22), end_fill_type="TRIFAN")
    bpy.context.object.data.materials.append(lamp.mat); bpy.ops.object.shade_smooth_by_angle(angle=.7)
    # 冷窗：两扇三格，窗棂留缝。
    cold = glow("window", (.50, .70, 1), 4.2).mat
    for i in range(2):
        for k in range(3): panel("pane", 89 + 22 * i, 12 + 17 * k, 2.4, .72, .60, cold)
    # 身后的墙和门框，头顶一片柔光。
    warm = glow("wall", (1, .80, .58), 1.7).mat
    # 身后是一面书架，被灯照亮：一格格的，倒影才有东西可看。
    for i in range(4):
        for k in range(3): panel("shelf", 146 + 19 * i, 10 + 14 * k, 2.6, .74, .52, warm)
    panel("ceiling", 0, 84, 2.2, 3.0, 1.4, glow("ceiling", (1, .82, .66), .30).mat)
    world = bpy.data.worlds.new("room"); bpy.context.scene.world = world; world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = (.055, .042, .034, 1); bg.inputs[1].default_value = .55


def build(path, style="bo", bake_only=False):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    parts = json.loads(Path(path).read_text())
    skins, censer = {}, []
    build.skin, build.ware = {}, {}
    for i, part in enumerate(parts):
        if "Unlit" in part["kind"]: continue      # 影子、光晕是画出来的假光，这里真的算。
        tex = part.get("texture") or ""
        if part["path"].startswith("/0/4/"):
            role = ROLES[style][len(censer)]
            if role not in build.skin: build.skin[role] = SKINS[style](role)
            censer.append(mesh(f"censer{len(censer)}", part, build.skin[role].mat)); censer[-1]["role"] = role; continue
        if style != "bo" and part["path"] in WARE:
            # 香瓶、香盒、盒盖和炉子是一套，也烘。
            skin = SKINS[style]("ware"); o = mesh(f"part{i}", part, skin.mat)
            build.ware[WARE[part["path"]]] = (o, skin); continue
        if bake_only: continue
        if tex == "wood_color" and part["tile"][0] == 5: continue    # 桌面另外做
        key = (tex, *part["tint"], *part["tile"], part["metallic"], part["roughness"])
        if key not in skins:
            if tex == "ash_color": build.ash = ash(); m = build.ash
            elif tex in ("burnt_color", "loose_color", "burnt_fine_color", "loose_fine_color"): m = powdery(tex, lin(*part["tint"]), tex, part["tile"], .10)
            elif tex in ("powder_color", "powder_fine_color"): m = powdery(tex, lin(*part["tint"]), tex, part["tile"], .26)
            elif tex.startswith("ember_"): m = ember(tex)
            elif tex.endswith("feather_color"): m = feather(tex)
            elif tex == "wood_color": m = wood(lin(*part["tint"]), part["tile"], .5, .8)
            else: m = plain(part)
            skins[key] = m.mat
        o = mesh(f"part{i}", part, skins[key])
        if tex == "ash_color": build.ashes = o
    if not bake_only:
        me = bpy.data.meshes.new("desk")
        me.from_pydata([at(-1.7, DESK, 1.93), at(1.9, DESK, 1.93), at(1.9, DESK, -1.67), at(-1.7, DESK, -1.67)], [], [(0, 1, 2, 3)])
        layer = me.uv_layers.new(name="UVMap")
        for l, c in zip(layer.data, ((0, 0), (1, 0), (1, 1), (0, 1))): l.uv = c
        me.materials.append(wood().mat)
        bpy.context.collection.objects.link(bpy.data.objects.new("desk", me))
        room()
    return censer


def engine(samples):
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    p = bpy.context.preferences.addons["cycles"].preferences
    p.compute_device_type = "METAL"; p.get_devices()
    for d in p.devices: d.use = d.type == "METAL"
    s.cycles.device = "GPU"; s.cycles.samples = samples; s.cycles.use_adaptive_sampling = True
    s.cycles.use_denoising = True; s.cycles.sample_clamp_indirect = 6
    return s


def bake(style, censer, out, scale, only_ware=False, only_ash=False):
    """贴图坐标用 App 自己的，所以烘好的图直接包得上去。"""
    out.mkdir(parents=True, exist_ok=True)
    s = bpy.context.scene
    s.cycles.use_denoising = False
    s.world.light_settings.distance = .12
    turning = [o for o in bpy.data.objects if o in censer or o.type == "MESH" and max(math.hypot(v.co.x, v.co.y) for v in o.data.vertices) < .125]
    movable = [o for o in bpy.data.objects if o.name.startswith("part") and o not in turning and not is_still(o)]
    # 工具会被拿走，它们挡住的光不能烘进去。
    for o in movable: o.hide_render = True

    def one(obj, nodes, name, size, samples, kind, socket=None, linear=True, value=None):
        for o in bpy.data.objects: o.select_set(o is obj)
        bpy.context.view_layer.objects.active = obj
        image = bpy.data.images.new(name, *size, float_buffer=value is not None)
        if linear: image.colorspace_settings.name = "Non-Color"
        target = nodes.add("ShaderNodeTexImage"); target.image = image; nodes.t.nodes.active = target
        if socket:
            glow = nodes.add("ShaderNodeEmission"); nodes.link(socket, glow.inputs[0]); nodes.link(glow.outputs[0], nodes.out.inputs[0])
        else:
            nodes.link(nodes.bsdf.outputs[0], nodes.out.inputs[0])
        s.cycles.samples = samples
        bpy.ops.object.bake(type=kind, margin=8, use_clear=True, **(value or {}))
        if value is not None: return np.array(image.pixels[:], "f4").reshape(size[1], size[0], 4)[..., :3]
        if not linear and style in LIFT:
            px = np.array(image.pixels[:], "f4").reshape(-1, 4); px[:, :3] = np.minimum(px[:, :3] * LIFT[style], 1)
            image.pixels = px.reshape(-1)
        image.filepath_raw = str(out / f"{name}.png"); image.file_format = "PNG"; image.save()

    def maps(o, skin, role):
        w, h = (round(v * scale) for v in SIZES.get(role, (1024, 1024)))
        name = f"{style}_{role}"
        one(o, skin, f"{name}_ao", (w // 4, h // 4) if w > 1024 else (w // 2, h // 2), 256, "AO")
        one(o, skin, f"{name}_normal", (w, h), 4, "NORMAL")
        # 厚薄、磨损是按遮蔽算的，采样少了有噪点。
        few = 4 if style == "bo" else 32
        one(o, skin, f"{name}_color", (w, h), few, "EMIT", skin.maps["color"], linear=False)
        one(o, skin, f"{name}_rough", (w, h), few, "EMIT", skin.maps["rough"])
        if "metal" in skin.maps: one(o, skin, f"{name}_metal", (w // 2, h // 2), few, "EMIT", skin.maps["metal"])

    if not only_ware and not only_ash:
        # 桌面：屋里的柔光被炉子、瓶子挡掉多少。灯的直射影子由 App 实时画，所以只算差的那一份：
        # 真正的亮度 ÷ （有影子的灯光 + 没被挡的柔光）。
        size = (1024, 1024)
        lamp = next(o for o in bpy.data.objects if o.name.startswith("Cylinder"))
        blockers = [o for o in bpy.data.objects if o.name.startswith("part") or o in censer]
        diffuse = dict(pass_filter={"DIRECT", "INDIRECT"})
        me = bpy.data.meshes.new("patch"); h = PATCH / 2
        me.from_pydata([at(-h, DESK, h), at(h, DESK, h), at(h, DESK, -h), at(-h, DESK, -h)], [], [(0, 1, 2, 3)])
        for l, c in zip(me.uv_layers.new(name="UVMap").data, ((0, 0), (1, 0), (1, 1), (0, 1))): l.uv = c
        white = Nodes("white"); white.set("Base Color", (.5, .5, .5, 1)); white.set("Roughness", 1); white.set("Specular IOR Level", 0); me.materials.append(white.mat)
        patch = bpy.data.objects.new("patch", me); bpy.context.collection.objects.link(patch)
        bpy.data.objects["desk"].hide_render = True
        # 炉子和转盘会转，但都是圆的，转了影子也不变。
        full = one(patch, white, "full", size, 256, "DIFFUSE", value=diffuse)
        lamp.hide_render = True
        dim = one(patch, white, "dim", size, 256, "DIFFUSE", value=diffuse)
        for o in blockers: o.hide_render = True
        free = one(patch, white, "free", size, 64, "DIFFUSE", value=diffuse)
        lamp.hide_render = False
        for o in blockers: o.hide_render = o in movable
        bpy.data.objects.remove(patch); bpy.data.objects["desk"].hide_render = False
        keep = np.clip(full.mean(2) / np.maximum((full - dim).clip(0).mean(2) + free.mean(2), 1e-6), 0, 1)
        k = np.array([1, 4, 6, 4, 1]) / 16        # 抹掉一点噪点
        for ax in (0, 1):
            for _ in range(3): keep = np.apply_along_axis(lambda r: np.convolve(np.pad(r, 2, "edge"), k, "valid"), ax, keep)
        # 边上收到 1，接得上外面没烘的桌面。
        y, x = np.mgrid[0:size[1], 0:size[0]] / size[0] * 2 - 1
        f = np.clip((1 - np.hypot(x, y)) / .25, 0, 1); f = f * f * (3 - 2 * f)
        keep = 1 - (1 - keep) * f
        print("桌面最暗", keep.min(), "边上", keep[0].mean())
        image = bpy.data.images.new("shade", *size, alpha=True); image.colorspace_settings.name = "Non-Color"; image.alpha_mode = "STRAIGHT"
        px = np.ones((*size[::-1], 4), "f4"); px[..., :3] = 1; px[..., 3] = 1 - keep
        image.pixels = px.reshape(-1); image.filepath_raw = str(out / f"{style}_shade.png"); image.file_format = "PNG"; image.save()

        # 香瓶、香盒不跟着炉子转，它们挡住的光不能烘进炉身。
        for o in bpy.data.objects:
            if o.name.startswith("part") and o not in turning: o.hide_render = True
        for role, skin in build.skin.items():
            # 同名的几块共用一套图，烘第一块。
            maps(next(o for o in censer if o["role"] == role), skin, role)
    for role, (o, skin) in () if only_ash else build.ware.items():
        # 盒盖会拿开，各烘各的，只算桌面挡住的。
        for x in bpy.data.objects:
            if x.name.startswith("part") or x in censer: x.hide_render = x is not o
        maps(o, skin, role)
    if style != "bo": return       # 香灰几只炉子共用，烘一次就够
    # 香灰：香篆是后来才打上去的，不算它。
    for o in turning: o.hide_render = o not in (*censer, build.ashes)
    one(build.ashes, build.ash, "ash_fine_ao", (512, 512), 256, "AO")
    one(build.ashes, build.ash, "ash_fine_normal", (2048, 2048), 4, "NORMAL")
    one(build.ashes, build.ash, "ash_fine_color", (2048, 2048), 4, "EMIT", build.ash.maps["color"], linear=False)


# 桌面烘影子的那一块有多大，米。
PATCH = 1.0


def is_still(o):
    """香瓶和香盒：矮、圆、底贴着桌子。其他都是会拿起来的工具。"""
    z = [v.co.z for v in o.data.vertices]
    return min(z) < DESK + .018 and max(z) < -.018 and len(z) > 6000


def aim(eye, cam, shot):
    el, dist, drop = SHOTS[shot]; e = math.radians(el)
    up, d = Vector((0, math.sin(e), math.cos(e))), Vector((0, -math.cos(e), math.sin(e)))
    eye.location = d * dist - up * drop
    eye.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    cam.sensor_fit = "HORIZONTAL"; cam.angle = math.radians(25)


# 桌面反光那一块多大；存图时除以多少，免得亮处截断。和 BlenderTrial.swift 里的一样。
GLOSS, GLOSS_TOP = 1.6, .5


def gloss(style, out, shots, samples):
    """桌面照出来的炉子、窗和书架。倒影跟着人眼走，所以每个镜头烘一张，App 里再叠到桌面上。"""
    s = bpy.context.scene; out.mkdir(parents=True, exist_ok=True)
    for o in bpy.data.objects:
        if o.name.startswith("part") and max(math.hypot(v.co.x, v.co.y) for v in o.data.vertices) >= .125 and not is_still(o): o.hide_render = True
    desk = bpy.data.objects["desk"]; mat = desk.data.materials[0]; desk.hide_render = True
    h, n = GLOSS / 2, 1024
    me = bpy.data.meshes.new("gloss")
    me.from_pydata([at(-h, DESK, h), at(h, DESK, h), at(h, DESK, -h), at(-h, DESK, -h)], [], [(0, 1, 2, 3)])
    wide, own = me.uv_layers.new(name="UVMap"), me.uv_layers.new(name="Bake")
    for l, (x, z) in zip(wide.data, ((-h, h), (h, h), (h, -h), (-h, -h))): l.uv = ((x + 1.7) / 3.6, (1.93 - z) / 3.6)
    for l, c in zip(own.data, ((0, 0), (1, 0), (1, 1), (0, 1))): l.uv = c
    wide.active_render = True; me.uv_layers.active = own; me.materials.append(mat)
    o = bpy.data.objects.new("gloss", me); bpy.context.collection.objects.link(o)
    for x in bpy.data.objects: x.select_set(x is o)
    bpy.context.view_layer.objects.active = o
    image = bpy.data.images.new("gloss", n, n, float_buffer=True); image.colorspace_settings.name = "Non-Color"
    t = mat.node_tree.nodes.new("ShaderNodeTexImage"); t.image = image; mat.node_tree.nodes.active = t
    s.cycles.samples = samples; s.cycles.use_denoising = False
    s.render.bake.view_from = "ACTIVE_CAMERA"
    y, x = np.mgrid[0:n, 0:n] / n * 2 - 1
    f = np.clip((1 - np.hypot(x, y)) / .35, 0, 1); f = f * f * (3 - 2 * f)
    for shot in shots:
        aim(s.camera, s.camera.data, shot); bpy.context.view_layer.update()
        bpy.ops.object.bake(type="GLOSSY", pass_filter={"DIRECT", "INDIRECT", "COLOR"}, margin=0, use_clear=True)
        px = np.array(image.pixels[:], "f4").reshape(n, n, 4)[..., :3]
        print("反光", shot, "平均", px.mean(), "亮处", np.percentile(px, [90, 99, 99.9]))
        # 蜡面上零星几粒反着灯的亮点，动起来会闪：压掉，再抹匀一点。
        px = np.minimum(px, np.percentile(px, 99.5))
        k = np.array([1, 4, 6, 4, 1]) / 16
        for ax in (0, 1):
            for _ in range(1): px = np.apply_along_axis(lambda r: np.convolve(np.pad(r, 2, "edge"), k, "valid"), ax, px)
        px = np.clip(px * f[..., None] / GLOSS_TOP, 0, 1)
        px = np.where(px <= .0031308, px * 12.92, 1.055 * px ** (1 / 2.4) - .055)
        keep = bpy.data.images.new("keep", n, n); keep.colorspace_settings.name = "Non-Color"
        keep.pixels = np.concatenate([px, np.ones((n, n, 1))], 2).astype("f4").reshape(-1)
        keep.filepath_raw = str(out / f"{style}_gloss_{shot}.png"); keep.file_format = "PNG"; keep.save()


def scatter(style, censer, out, samples):
    """釉里散出来、凹槽里来回弹的光：没有它，瓷就像实心的石头，槽里只剩一道黑影。

    真正的漫射光，减去 App 自己会算的直射光（不散射、不反弹），剩下的绕一圈取平均，当成自发光贴回去。
    """
    s = bpy.context.scene; out.mkdir(parents=True, exist_ok=True)
    s.cycles.samples = samples; s.cycles.use_denoising = False
    tools = [o for o in bpy.data.objects if o.name.startswith("part") and o not in censer and not is_still(o)
             and max(math.hypot(v.co.x, v.co.y) for v in o.data.vertices) >= .125]
    for o in tools: o.hide_render = True
    parts = [(role, next(o for o in censer if o["role"] == role), skin) for role, skin in build.skin.items()]
    parts += [(role, o, skin) for role, (o, skin) in build.ware.items()]
    for role, o, skin in parts:
        w, h = (1024, 384) if role == "body" else (512, 256)
        for x in bpy.data.objects: x.select_set(x is o)
        bpy.context.view_layer.objects.active = o
        def one(kind, **more):
            image = bpy.data.images.new("scatter", w, h, float_buffer=True); image.colorspace_settings.name = "Non-Color"
            t = skin.t.nodes.new("ShaderNodeTexImage"); t.image = image; skin.t.nodes.active = t
            bpy.ops.object.bake(type=kind, margin=0, use_clear=True, **more)
            px = np.array(image.pixels[:], "f4").reshape(h, w, 4)
            return px[..., :3], px[..., 3] > 0
        true, there = one("DIFFUSE", pass_filter={"DIRECT", "INDIRECT", "COLOR"})
        skin.set("Subsurface Weight", 0)
        flat, _ = one("DIFFUSE", pass_filter={"DIRECT", "COLOR"})
        glow = skin.add("ShaderNodeEmission"); skin.link(skin.maps["color"], glow.inputs[0]); skin.link(glow.outputs[0], skin.out.inputs[0])
        color, _ = one("EMIT")
        skin.link(skin.bsdf.outputs[0], skin.out.inputs[0]); skin.set("Subsurface Weight", .55)
        n = np.maximum(there.sum(1, keepdims=True), 1)
        rows = np.clip(((true - flat) * there[..., None]).sum(1) / n, 0, 4)
        mean = (color * there[..., None]).sum(1) / n
        k = np.array([1, 2, 1]) / 4
        rows = np.stack([np.convolve(np.pad(rows[:, c], 1, "edge"), k, "valid") for c in range(3)], 1)
        px = rows[:, None] * color / np.maximum(mean[:, None], 1e-3)
        print("散出来的光", role, "平均", rows.mean(0).round(3).tolist(), "最亮", rows.max(0).round(3).tolist(), "直射", flat[there].mean(0).round(3).tolist())
        px = np.clip(px, 0, 1)
        px = np.where(px <= .0031308, px * 12.92, 1.055 * px ** (1 / 2.4) - .055)
        keep = bpy.data.images.new("keep", w, h); keep.colorspace_settings.name = "Non-Color"
        keep.pixels = np.concatenate([px, np.ones((h, w, 1))], 2).astype("f4").reshape(-1)
        keep.filepath_raw = str(out / f"{style}_{role}_scatter.png"); keep.file_format = "PNG"; keep.save()


def bounce(style, censer, out, samples):
    """香灰映在炉子内壁上的光。炉子会转，光不跟着转，所以绕一圈取平均，再乘上底色的斑驳。

    白灰和黑灰各算一次，差的就是香灰给的光。
    """
    s = bpy.context.scene; out.mkdir(parents=True, exist_ok=True)
    s.cycles.samples = samples; s.cycles.use_denoising = False; s.render.bake.view_from = "ACTIVE_CAMERA"
    aim(s.camera, s.camera.data, "burn"); bpy.context.view_layer.update()
    role = INNER.get(style, "body")
    body, skin, w, h = next(o for o in censer if o["role"] == role), build.skin[role], 1024, 384
    for o in bpy.data.objects: o.select_set(o is body)
    bpy.context.view_layer.objects.active = body
    def one(kind, **o):
        image = bpy.data.images.new("bounce", w, h, float_buffer=True); image.colorspace_settings.name = "Non-Color"
        t = skin.t.nodes.new("ShaderNodeTexImage"); t.image = image; skin.t.nodes.active = t
        bpy.ops.object.bake(type=kind, margin=0, use_clear=True, **o)
        return np.array(image.pixels[:], "f4").reshape(h, w, 4)[..., :3]
    kinds = ("GLOSSY", "DIFFUSE") if style in GLAZED else ("GLOSSY",)
    lit = lambda: [one(k, pass_filter={"DIRECT", "INDIRECT", "COLOR"}) for k in kinds]
    white = lit()
    black = Nodes("black"); black.set("Base Color", (0, 0, 0, 1)); black.set("Specular IOR Level", 0)
    build.ashes.data.materials[0] = black.mat
    more = [np.clip(a - b, 0, 4) for a, b in zip(white, lit())]
    glow = skin.add("ShaderNodeEmission"); skin.link(skin.maps["color"], glow.inputs[0]); skin.link(glow.outputs[0], skin.out.inputs[0])
    color = one("EMIT")
    # 倒影只有对着镜头的那半圈照得到，取亮的那三成；散开的光不挑方向，取全部。
    top = np.sort(more[0], 1)[:, int(w * .7):].mean(1) + sum(m.mean(1) for m in more[1:])
    k = np.ones(9) / 9
    top = np.stack([np.convolve(np.pad(top[:, c], 4, "edge"), k, "valid") for c in range(3)], 1)
    # 只算内壁：面朝炉心、在灰面上下的那一段。
    facing = np.zeros(h); me = body.data; uv = me.uv_layers.active.data
    for l in me.loops:
        v = me.vertices[l.vertex_index]; n = l.normal
        if v.co.z > -.012 and n.x * v.co.x + n.y * v.co.y < -.3 * math.hypot(v.co.x, v.co.y): facing[min(int(uv[l.index].uv.y * h), h - 1)] = 1
    rows = np.flatnonzero(facing); inside = np.zeros(h); inside[rows.min():rows.max() + 1] = 1
    top *= np.convolve(np.pad(inside, 5, "edge"), np.ones(11) / 11, "valid")[:, None]
    print("内壁的光", rows.min() / h, rows.max() / h, top[rows.min():rows.max():8].round(3).tolist())
    if style in DARK:
        # 暗皮的炉子：镜头斜着看时表面那层白光，App 自己会算。这里只留被皮色染过的，不然内壁像蒙了雾。
        hue = color.mean((0, 1)); top = top.mean(1, keepdims=True) * hue / hue.mean() * DARK[style]
    px = np.clip(top[:, None] * color / np.maximum(color.mean(1, keepdims=True), 1e-4), 0, 1)
    px = np.where(px <= .0031308, px * 12.92, 1.055 * px ** (1 / 2.4) - .055)
    keep = bpy.data.images.new("keep", w, h); keep.colorspace_settings.name = "Non-Color"
    keep.pixels = np.concatenate([px, np.ones((h, w, 1))], 2).astype("f4").reshape(-1)
    keep.filepath_raw = str(out / f"{style}_bounce.png"); keep.file_format = "PNG"; keep.save()


def studio(censer, eye, cam, s, width):
    """博物馆拍铜器的打法：左上一块大柔光箱，右边一块弱的，灰色无缝纸从亮到暗。"""
    for x in list(bpy.data.objects):
        if x is not eye and x not in censer: bpy.data.objects.remove(x)
    s.world = bpy.data.worlds.new("dark"); s.world.color = (.02, .02, .02)
    paper = Nodes("paper"); paper.set("Base Color", (.30, .295, .29, 1)); paper.set("Roughness", .9)
    base = -.0819
    bpy.ops.mesh.primitive_plane_add(size=6, location=(0, 0, base)); bpy.context.object.data.materials.append(paper.mat)
    bpy.ops.mesh.primitive_plane_add(size=20, location=(0, 2.4, 0), rotation=(math.pi / 2, 0, 0)); bpy.context.object.data.materials.append(paper.mat)
    for place, size, power in (((-.75, -.55, .75), .75, 13), ((.95, -.35, .45), .45, 3.0), ((0, .1, 1.3), .8, 5)):
        light = bpy.data.lights.new("box", "AREA"); light.shape = "SQUARE"; light.size = size; light.energy = power
        o = bpy.data.objects.new("box", light); bpy.context.collection.objects.link(o); o.location = place
        o.rotation_euler = (Vector((0, 0, -.03)) - Vector(place)).to_track_quat("-Z", "Y").to_euler()
    e = math.radians(11); d = Vector((0, -math.cos(e), math.sin(e)))
    eye.location = d * 1.5 + Vector((0, 0, -.022)); eye.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    cam.sensor_fit = "HORIZONTAL"; cam.angle = math.radians(17)
    s.render.resolution_x, s.render.resolution_y = width, width * 3 // 4
    s.view_settings.view_transform = "AgX"; s.view_settings.look = "AgX - Medium High Contrast"


def main():
    a = argparse.ArgumentParser()
    a.add_argument("dump"); a.add_argument("out")
    a.add_argument("--censer", default="bo", choices=SKINS); a.add_argument("--shot", default="burn"); a.add_argument("--probe", action="store_true"); a.add_argument("--bake", action="store_true"); a.add_argument("--ware", action="store_true"); a.add_argument("--ash", action="store_true"); a.add_argument("--studio", action="store_true"); a.add_argument("--gloss", action="store_true"); a.add_argument("--bounce", action="store_true"); a.add_argument("--scatter", action="store_true")
    a.add_argument("--samples", type=int, default=128); a.add_argument("--width", type=int, default=660)
    a.add_argument("--scale", type=float, default=1); a.add_argument("--exposure", type=float, default=0)
    o = a.parse_args(sys.argv[sys.argv.index("--") + 1:])
    censer = build(o.dump, o.censer)
    s = engine(o.samples)
    if o.bake: return bake(o.censer, censer, Path(o.out), o.scale, o.ware, o.ash)
    cam = bpy.data.cameras.new("camera"); eye = bpy.data.objects.new("camera", cam); bpy.context.collection.objects.link(eye); s.camera = eye
    cam.clip_start = .005
    if o.scatter: return scatter(o.censer, censer, Path(o.out), o.samples)
    if o.bounce: return bounce(o.censer, censer, Path(o.out), o.samples)
    if o.gloss: return gloss(o.censer, Path(o.out), ("rest", "work", "burn"), o.samples)
    if o.studio:
        studio(censer, eye, cam, s, o.width)
    elif o.probe:
        # 站在炉口上方一点往四周看：上面是屋子，下面是桌子和转盘。炉子自己藏起来。
        for x in list(bpy.data.objects):
            if x.type == "MESH" and x not in censer and max((x.matrix_world @ v.co).z for v in x.data.vertices) > -.03 and \
               max(math.hypot(*(x.matrix_world @ v.co).xy) for v in x.data.vertices) < .125: x.hide_render = True
        for x in censer: x.hide_render = True
        cam.type = "PANO"; cam.panorama_type = "EQUIRECTANGULAR"
        eye.location = at(0, -.02, 0); eye.rotation_euler = (math.pi / 2, 0, 0)
        s.render.resolution_x, s.render.resolution_y = o.width, o.width // 2
        s.render.image_settings.file_format = "OPEN_EXR"; s.render.image_settings.color_depth = "16"
    else:
        aim(eye, cam, o.shot)
        s.render.resolution_x, s.render.resolution_y = o.width, round(o.width * 2868 / 1320)
        s.view_settings.view_transform = "AgX"; s.view_settings.look = "AgX - Medium High Contrast"; s.view_settings.exposure = o.exposure
    s.render.filepath = o.out
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__": main()
