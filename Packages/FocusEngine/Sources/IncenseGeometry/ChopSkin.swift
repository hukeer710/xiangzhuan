import Dispatch
import simd

/// 印材。颜色和纹理都按“这一点在石头里的位置”算，所以石筋会从正面一直走到侧面，像从一整块料上切下来的。
public enum ChopSkin: Int, Sendable, CaseIterable {
    /// 青田石、芙蓉石、鸡血石、铜、玉。
    case qingtian, furong, jixue, bronze, jade
    /// 酱油冻、白芙蓉、紫檀冻、牛角冻，也都是石头。
    case jiangyou, baifurong, zitan, niujiao
    /// 锦盒的织锦。
    case brocade
}

/// 印章的一块表面：网格和包着它的贴图。
public struct ChopSurface: Sendable {
    public var mesh: SurfaceMesh
    public var color: Raster, rough: Raster, normal: Raster
    /// 红是金属的程度。
    public var metal: Raster
    /// 光从石头里面透出来的颜色。
    public var glow: Raster
}

/// 刻在正面的边款：一张白底是 0、笔画是 1 的图，铺在印身正面的一块地方（毫米，左下角和右上角）。
public struct ChopNote: Sendable {
    public var image: Raster
    public var low: SIMD2<Float>, high: SIMD2<Float>
    public init(image: Raster, low: SIMD2<Float>, high: SIMD2<Float>) { (self.image, self.low, self.high) = (image, low, high) }

    /// 这一点刻了多深，0...1。
    func depth(_ p: SIMD3<Float>) -> Float {
        let q = (SIMD2(p.x, p.y) - low) / (high - low)
        guard q.x > 0.002, q.x < 0.998, q.y > 0.002, q.y < 0.998, p.z > 0 else { return 0 }
        return Weathering.sample(image, q).x
    }
}

extension ChopSolid {
    /// 给每一块表面算出网格和贴图。
    /// - Parameters:
    ///   - lump: 用哪一块料，决定花纹。
    ///   - isUsed: 盖过印的，底边沾着印泥。
    ///   - detail: 贴图边长的倍数，小图可以少算一些。
    public func surfaces(_ skin: ChopSkin, lump: ChopLump, note: ChopNote?, isUsed: Bool = true, detail: Float = 1) -> [ChopSurface] {
        charts().map { surface($0, skin, lump, note: $0.isFront ? note : nil, isUsed: isUsed, detail: detail) }
    }

    /// 直接从展开的公式量出朝向。随形石的距离公式只是大概，不能拿来算法线。
    private static func facing(_ chart: Chart, _ u: Float, _ v: Float) -> SIMD3<Float> {
        let e: Float = 0.002, w = min(max(v, e), 1 - 4 * e)
        let n = simd_cross(chart.point(u + e, w) - chart.point(u - e, w), chart.point(u, w + e) - chart.point(u, w - e))
        return simd_normalize(n)
    }

    private func surface(_ chart: Chart, _ skin: ChopSkin, _ lump: ChopLump, note: ChopNote?, isUsed: Bool, detail: Float) -> ChopSurface {
        // 先算网格的顶点，光影也在顶点上算好，贴图里插值。
        let columns = chart.columns, rows = chart.rows, stride = columns + 1
        struct Corner { var p = SIMD3<Float>(), n = SIMD3<Float>(0, 1, 0), wear = SIMD3<Float>() }
        var corners = [Corner](repeating: Corner(), count: stride * (rows + 1))
        corners.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let buffer = buffer
            DispatchQueue.concurrentPerform(iterations: rows + 1) { j in
                for i in 0...columns {
                    let u = Float(i) / Float(columns), v = Float(j) / Float(rows), p = chart.point(u, v)
                    let n = chart.isSculpted ? Self.facing(chart, u, v) : normal(p)
                    buffer[j * stride + i] = Corner(p: p, n: n, wear: [openness(p, n), bend(p, n), thinness(p, n)])
                }
            }
        }
        var mesh = SurfaceMesh()
        for j in 0...rows {
            for i in 0...columns {
                let c = corners[j * stride + i]
                let du = corners[j * stride + min(i + 1, columns)].p - corners[j * stride + max(i - 1, 0)].p
                let dv = corners[min(j + 1, rows) * stride + i].p - corners[max(j - 1, 0) * stride + i].p
                let flat = du - c.n * simd_dot(du, c.n)
                let t = simd_length(flat) > 1e-6 ? simd_normalize(flat) : simd_normalize(simd_cross(dv, c.n) + [1e-6, 0, 0])
                var b = simd_cross(c.n, t)
                if simd_dot(b, dv) < 0 { b = -b }
                mesh.positions.append(c.p / 1000)
                mesh.normals.append(c.n)
                mesh.tangents.append(t)
                mesh.bitangents.append(b)
                mesh.uvs.append([Float(i) / Float(columns), Float(j) / Float(rows)])
            }
        }
        let n = UInt32(stride)
        for j in 0..<UInt32(rows) {
            for i in 0..<UInt32(columns) { mesh.addQuad(j * n + i, j * n + i + 1, (j + 1) * n + i + 1, (j + 1) * n + i) }
        }

        let w = max(Int(Float(chart.width) * detail), 16), h = max(Int(Float(chart.height) * detail), 16)
        var color = [UInt8](repeating: 255, count: w * h * 4), rough = color, normals = color, metal = color, glow = color
        var relief = [Float](repeating: 0, count: w * h), places = [SIMD3<Float>](repeating: .zero, count: w * h)
        color.withUnsafeMutableBufferPointer { color in
            rough.withUnsafeMutableBufferPointer { rough in
                metal.withUnsafeMutableBufferPointer { metal in
                    glow.withUnsafeMutableBufferPointer { glow in
                        relief.withUnsafeMutableBufferPointer { relief in
                            places.withUnsafeMutableBufferPointer { places in
                                corners.withUnsafeBufferPointer { corners in
                                    nonisolated(unsafe) let (color, rough, metal, glow, relief, places, corners) = (color, rough, metal, glow, relief, places, corners)
                                    DispatchQueue.concurrentPerform(iterations: h) { y in
                                        let gy = (1 - (Float(y) + 0.5) / Float(h)) * Float(rows), j = min(Int(gy), rows - 1), fy = gy - Float(j)
                                        for x in 0..<w {
                                            let gx = (Float(x) + 0.5) / Float(w) * Float(columns), i = min(Int(gx), columns - 1), fx = gx - Float(i)
                                            let a = corners[j * stride + i], b = corners[j * stride + i + 1]
                                            let c = corners[(j + 1) * stride + i], d = corners[(j + 1) * stride + i + 1]
                                            let p = (a.p * (1 - fx) + b.p * fx) * (1 - fy) + (c.p * (1 - fx) + d.p * fx) * fy
                                            let wear = (a.wear * (1 - fx) + b.wear * fx) * (1 - fy) + (c.wear * (1 - fx) + d.wear * fx) * fy
                                            let spot = skin.shade(p, lump, open: wear.x, bend: wear.y, thin: wear.z, cut: note?.depth(p) ?? 0, isUsed: isUsed)
                                            let k = y * w + x, q = k * 4
                                            places[k] = p
                                            relief[k] = spot.height
                                            for (buffer, v) in [(color, spot.color), (glow, spot.glow)] {
                                                buffer[q] = Weathering.encode(v.x); buffer[q + 1] = Weathering.encode(v.y); buffer[q + 2] = Weathering.encode(v.z)
                                            }
                                            let r = UInt8(min(max(spot.rough, 0.03), 1) * 255 + 0.5), m = UInt8(min(max(spot.metal, 0), 1) * 255 + 0.5)
                                            rough[q] = r; rough[q + 1] = r; rough[q + 2] = r
                                            metal[q] = m; metal[q + 1] = m; metal[q + 2] = m
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        // 起伏换算成法线，按每个像素在表面上真正有多大来算。
        normals.withUnsafeMutableBufferPointer { normals in
            nonisolated(unsafe) let normals = normals
            let (relief, places) = (relief, places)
            DispatchQueue.concurrentPerform(iterations: h) { y in
                let up = max(y - 1, 0) * w, down = min(y + 1, h - 1) * w, row = y * w
                for x in 0..<w {
                    let l = row + max(x - 1, 0), r = row + min(x + 1, w - 1)
                    let dx = (relief[r] - relief[l]) / max(simd_distance(places[r], places[l]), 0.01)
                    let dy = (relief[up + x] - relief[down + x]) / max(simd_distance(places[up + x], places[down + x]), 0.01)
                    let n = simd_normalize(SIMD3<Float>(-dx, -dy, 1)) * 0.5 + 0.5, q = (row + x) * 4
                    normals[q] = UInt8(n.x * 255 + 0.5); normals[q + 1] = UInt8(n.y * 255 + 0.5); normals[q + 2] = UInt8(n.z * 255 + 0.5)
                }
            }
        }
        func raster(_ pixels: [UInt8]) -> Raster { Raster(width: w, height: h, pixels: pixels) }
        return ChopSurface(mesh: mesh, color: raster(color), rough: raster(rough), normal: raster(normals), metal: raster(metal), glow: raster(glow))
    }
}

extension ChopSkin {
    struct Spot { var color: SIMD3<Float>, rough: Float, metal: Float = 0, height: Float, glow: SIMD3<Float> = .zero }

    private static func rgb(_ hex: UInt32) -> SIMD3<Float> {
        let c = SIMD3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) / 255
        return SIMD3(pow(c.x, 2.2), pow(c.y, 2.2), pow(c.z, 2.2))
    }

    /// 石头是一层层裂开的：离几个略微起伏的斜面多近。用噪声的零线会绕成一个个圈，像地图。
    /// - Parameters:
    ///   - p: 印章里的位置；r: 大石头里的位置，起伏按它算。
    /// - Returns: x 是离最近的面多远（毫米），y 是那条裂在这里有多明显。
    private static func seam(_ p: SIMD3<Float>, _ r: SIMD3<Float>, _ planes: [SIMD4<Float>], bend: Float, seed: Int) -> SIMD2<Float> {
        var best = SIMD2<Float>(99, 0)
        for (i, plane) in planes.enumerated() {
            let sway = Noise.solidFractal(r * 0.14 + Float(i) * 17, octaves: 4, seed: seed) * bend + Noise.solid(r * 1.3, seed: seed + 9) * 0.10
            let d = abs(p.x * plane.x + p.y * plane.y + p.z * plane.z - plane.w + sway)
            guard d < best.x else { continue }
            best = [d, ChopSolid.smooth(-0.15, 0.45, Noise.solid(r * 0.10 + Float(i) * 7, seed: seed + 5))]
        }
        return best
    }

    private struct Tones {
        let ground = rgb(0xB5A78E), groundDark = rgb(0x6F665A), groundClear = rgb(0xD3C4A4), groundPale = rgb(0xD8CFC2), groundInk = rgb(0x4A4340), groundWarm = rgb(0xC79A54), blood = rgb(0xA81A12), bloodDeep = rgb(0x6E0D0B), crust = rgb(0x6E4E2E)
        let brown = rgb(0x9A7244), brownDeep = rgb(0x5A4028), bare = rgb(0xDDB475), verdigris = rgb(0x486B58), verdigrisPale = rgb(0x7E9C84)
        let jade = rgb(0xC3D2B4), jadeLight = rgb(0xE8EDDD), jadeDeep = rgb(0x8FB08A), stain = rgb(0x8A5426)
        /// 冻石：底色、通透处、深处、夹杂的颜色、填边款的颜色。
        let frozen: [ChopSkin: (base: SIMD3<Float>, light: SIMD3<Float>, deep: SIMD3<Float>, warm: SIMD3<Float>, fill: SIMD3<Float>)] = [
            .qingtian: (rgb(0xB2B78E), rgb(0xCDD0A8), rgb(0x8D9468), rgb(0xBFA56C), rgb(0x24543F)),
            .furong: (rgb(0xE3C08A), rgb(0xF6EAD2), rgb(0xBE7C46), rgb(0xCB6F58), rgb(0x6E3216)),
            .jiangyou: (rgb(0x9A6233), rgb(0xC98F4E), rgb(0x5E3218), rgb(0x7A3A1C), rgb(0xFFF6DC)),
            .baifurong: (rgb(0xE2DACB), rgb(0xF2ECDF), rgb(0xC9B7A2), rgb(0xDDB0A0), rgb(0x8E2A1C)),
            .zitan: (rgb(0x77505A), rgb(0xA07B80), rgb(0x472C38), rgb(0x93665A), rgb(0xE4D2B4)),
            .niujiao: (rgb(0x3B3530), rgb(0x6E6355), rgb(0x1F1B19), rgb(0x5E4732), rgb(0xDFB45C)),
        ]
        let silk = rgb(0x24364A), silkDeep = rgb(0x16222F), thread = rgb(0xB98F4A), bone = rgb(0xE6D8B8), ribbon = rgb(0x8C6A3A)
        let grime = rgb(0x4A3520), paste = rgb(0x9E2218), gold = rgb(0xF2C668)
        /// 鸡血石的边款填墨。
        let ink = rgb(0x231C17)
    }
    private static let tones = Tones()

    /// 表面上一点的样子。
    /// - Parameters:
    ///   - p: 位置，毫米；lump: 用哪一块料。
    ///   - open: 四周有多敞亮；bend: 正是棱、负是凹；thin: 薄得透光的程度。
    ///   - cut: 刻边款时刀挖掉了多少；isUsed: 盖过印没有。
    func shade(_ p: SIMD3<Float>, _ lump: ChopLump, open: Float, bend: Float, thin: Float, cut: Float, isUsed: Bool) -> Spot {
        @inline(__always) func s(_ a: Float, _ b: Float, _ x: Float) -> Float { ChopSolid.smooth(a, b, x) }
        @inline(__always) func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }
        let t = Self.tones
        // 花纹按大石头里的位置算；和印章的上下有关的（印泥、石皮）才用 p。
        let r = lump.turn * p + lump.shift
        // 先把位置揉一揉，纹理才会像流动过。
        let warp = SIMD3(Noise.solid(r * 0.11, seed: 1), Noise.solid(r * 0.11, seed: 2), Noise.solid(r * 0.11, seed: 3))
        let q = lump.stretched(r + warp * 5) * lump.scale
        let cloud = Noise.solidFractal(q * 0.10, octaves: 4, seed: 10) + lump.clear, mist = Noise.solidFractal(q * 0.27, octaves: 4, seed: 20)
        let grain = Noise.solidFractal(r * 3.1, octaves: 3, seed: 30)
        let ridge = s(0.25, 0.85, bend + 0.22 * mist), hollow = max(s(0.15, 0.75, -bend), s(0.80, 0.35, open))
        // 用久了的细划痕：几个方向，断断续续。
        let turned = SIMD3(r.x * 0.80 + r.y * 0.60, r.y * 0.80 - r.x * 0.60, r.z)
        let hair = 0.6 * s(0.80, 0.97, Noise.solid(turned * SIMD3(0.35, 13, 13), seed: 40)) + s(0.84, 0.98, Noise.solid(SIMD3(r.x * 11, r.y * 0.4, r.z * 11) + warp, seed: 41))
        // 沾过印泥的底边，洗不干净。
        let inked = !isUsed ? 0 : s(0.30, -0.45, p.y - 0.22 - 2.0 * mist - 0.9 * grain) * (0.75 + 0.5 * grain)

        var spot: Spot
        switch self {
        case .qingtian, .furong, .jiangyou, .baifurong, .zitan, .niujiao:
            let (own, light, deep, warm, _) = t.frozen[self]!, isQing = self != .furong
            let toward = switch lump.lean { case .plain: own; case .light: light; case .deep: deep; case .warm: warm }
            let base = mix(own, toward, lump.leaning)
            // 冻：一团团通透的地方，颜色浅而润。
            let clear = s(-0.10, 0.42, cloud + 0.35 * mist)
            var c = mix(base, light, clear * (lump.lean == .deep || lump.lean == .warm ? 0.6 : 1))
            c = mix(c, deep, s(0.05, 0.60, -cloud + 0.40 * mist) * (lump.lean == .light ? 0.45 : 0.75))
            c = mix(c, warm, s(0.12, 0.55, Noise.solidFractal(q * 0.16 + 40, octaves: 3, seed: 50) + lump.warm) * (lump.lean == .warm ? 0.8 : isQing ? 0.5 : 0.65))
            // 石筋：时粗时细，若隐若现。
            let vein = Self.seam(p, r, lump.veins, bend: 7, seed: 60), width = 0.16 + 0.5 * max(cloud + 0.2, 0)
            c = mix(c, light * 1.12, exp(-vein.x * vein.x / (width * width)) * vein.y * 0.5)
            // 格：石头里的细裂，颜色深。
            let crack = Self.seam(p, r, lump.cracks, bend: 3.5, seed: 66), split = exp(-crack.x * crack.x / 0.0030) * crack.y
            c = mix(c, deep * 0.45, split * 0.65)
            // 砂点。
            let fleck = s(0.66, 0.84, Noise.solid(r * 2.3, seed: 70)) * s(0.05, 0.5, Noise.solid(r * 0.33, seed: 71))
            c = mix(c, isQing ? deep * 0.5 : warm * 0.6, min(fleck * lump.flecks, 1) * 0.75)
            c *= lump.tint * (1 + 0.10 * grain)
            spot = Spot(color: c, rough: 0.33 + 0.10 * grain - 0.06 * clear + 0.10 * split, height: -0.030 * split + 0.010 * mist - 0.012 * fleck)
            spot.glow = c * c * (0.10 + 0.55 * thin) * (0.6 + 0.6 * clear)
        case .brocade:
            spot = brocade(p, grain: grain)
        case .jixue:
            // 地子也有好几种：藕粉的、灰白的、乌的、黄的。
            let toward = switch lump.lean { case .plain: t.ground; case .light: t.groundPale; case .deep: t.groundInk; case .warm: t.groundWarm }
            let ground = mix(t.ground, toward, min(lump.leaning * 1.3, 1))
            var c = mix(ground, lump.lean == .deep ? t.groundInk * 0.6 : ground * 0.55, s(-0.05, 0.45, cloud + 0.3 * mist))
            c = mix(c, lump.lean == .deep ? t.groundDark : t.groundClear, s(0.05, 0.5, -cloud + 0.4 * mist) * 0.8)
            // 血：成片的，边上散成星星点点。
            // 刻边款的那一面挑干净的地方：血和石皮都绕开正中一条，字才读得出来。
            let side = max(abs(p.x + 0.3) - 3.4, abs(p.y - 12.5) - 7.6)
            let plain = p.z > 0 ? s(3.0, 0.2, side + 1.6 * mist + 0.8 * grain) : 0
            let field = Noise.solidFractal(q * SIMD3(0.125, 0.19, 0.125) + 21, octaves: 5, seed: 80) + 0.09 * lump.spread - 0.45 * plain
            let body = s(0.085, 0.15, field), dust = s(-0.14, 0.14, field) * s(0.10, 0.30, Noise.solidFractal(r * 1.9, octaves: 3, seed: 85))
            let blood = max(body, dust * 0.9)
            c = mix(c, mix(t.blood, t.bloodDeep, s(-0.2, 0.4, mist + 0.4 * grain)), blood)
            let crack = Self.seam(p, r, lump.cracks, bend: 4.5, seed: 66), split = exp(-crack.x * crack.x / 0.0030) * crack.y
            c = mix(c, t.groundDark * 0.4, split * 0.6)
            // 石皮：背上一块没磨掉的粗皮。
            let skin = s(0.10, 0.26, Noise.solidFractal(r * 0.12 + 5, octaves: 4, seed: 90) + (p.y - 25) * 0.030 - p.z * 0.012 - 0.4 * plain)
            let rough = Noise.solidFractal(r * 1.1, octaves: 4, seed: 95)
            c = mix(c, t.crust * (0.85 + 0.9 * rough), skin * 0.92)
            c *= 1 + 0.09 * grain
            spot = Spot(color: c, rough: 0.30 + 0.09 * grain + 0.45 * skin, height: -0.03 * split + skin * (0.30 * rough + 0.10) + 0.012 * mist)
            spot.glow = c * c * (0.10 + 0.40 * thin) * (1 - skin)
        case .bronze:
            // 皮色从棕到黑，棱上磨出亮铜，凹处生绿锈。
            var c = mix(lump.lean == .deep ? mix(t.brown, t.brownDeep, 0.55) : lump.lean == .light ? mix(t.brown, t.bare, 0.25) : t.brown, t.brownDeep, s(-0.25, 0.45, cloud + 0.6 * mist))
            let rubbed = min(s(0.30, 0.95, bend * 0.95 + 0.30 * mist + 0.25 * grain + 0.12) + 0.20 * s(0.1, 0.5, cloud), 1)
            c = mix(c, t.bare, rubbed)
            let rust = s(0.10, 0.42, Noise.solidFractal(q * 0.22 + 33, octaves: 5, seed: 100) + 0.42 * hollow - 0.30 * ridge - 0.16 + 0.09 * lump.spread) * (1 - rubbed * 0.8)
            c = mix(c, mix(t.verdigris, t.verdigrisPale, s(-0.2, 0.4, grain)), rust * 0.85)
            let pit = s(0.60, 0.88, Noise.solid(r * 1.5, seed: 110)) * s(-0.1, 0.4, mist)
            c = mix(c, t.brownDeep * 0.5, pit * 0.7)
            spot = Spot(color: c, rough: 0.40 + 0.12 * grain + 0.10 * mist - 0.13 * rubbed + 0.40 * rust, metal: 1 - 0.92 * rust, height: 0.035 * mist + 0.012 * grain - 0.09 * pit + 0.05 * rust * (1 + grain))
        case .jade:
            var c = mix(lump.lean == .deep || lump.lean == .warm ? mix(t.jade, t.jadeDeep, 0.6) : t.jade, t.jadeLight, s(-0.15, 0.40, cloud + 0.3 * mist))
            c = mix(c, t.jadeDeep, s(0.10, 0.55, -cloud + 0.35 * mist) * 0.7)
            // 玉里的棉絮。
            let fluff = s(0.10, 0.45, Noise.solidFractal(q * 0.55, octaves: 4, seed: 120)) * s(-0.1, 0.4, mist)
            c = mix(c, t.jadeLight * 1.1, fluff * 0.6)
            // 沁色：从一道裂里往两边洇开的褐色。
            let crack = Self.seam(p, r, lump.cracks, bend: 5, seed: 130), near = exp(-crack.x * crack.x / 1.6), split = exp(-crack.x * crack.x / 0.0050)
            let soak = crack.y * (0.65 + 0.35 * lump.spread)
            c = mix(c, t.stain, min(near * 0.55 + split * 0.4, 0.8) * soak)
            c *= (0.5 + 0.5 * lump.tint) * (1 + 0.03 * grain)
            spot = Spot(color: c, rough: 0.20 + 0.05 * grain + 0.05 * mist, height: 0.010 * mist - 0.02 * split * soak)
            spot.glow = c * c * (0.16 + 0.85 * thin)
        }

        if self == .brocade {
            // 布不会包浆，也不沾印泥。
            spot.color *= 0.35 + 0.65 * open
            return spot
        }
        // 包浆：常摸的棱上亮，凹处积了灰和油。
        if self != .bronze {
            spot.color = mix(spot.color, spot.color * 1.10, ridge * 0.6)
            spot.rough -= 0.05 * ridge
        }
        let dirt = hollow * (0.55 + 0.45 * s(-0.3, 0.3, mist))
        spot.color = mix(spot.color, spot.color * t.grime * 5, dirt * (self == .jade ? 0.30 : 0.50))
        spot.rough += 0.18 * dirt + 0.10 * min(hair, 1)
        spot.height -= 0.006 * min(hair, 1)
        // 挡住的光直接画进颜色里：这里没有别的办法让缝里暗下来。
        let shade = 0.42 + 0.58 * open
        spot.color *= shade
        spot.glow *= shade

        if cut > 0.01 {
            let floor = s(0.35, 0.75, cut)
            switch self {
            // 石头颜色浅，刻完填一层颜料才看得清。
            case .qingtian, .furong, .jixue, .jiangyou, .baifurong, .zitan, .niujiao, .brocade:
                // 鸡血石浅地填墨，黑地填金。
                let fill = t.frozen[self]?.fill ?? (lump.lean == .deep ? t.gold : t.ink)
                spot.color = mix(spot.color, fill * (0.95 + 0.5 * grain), floor * 0.92)
                spot.rough += 0.35 * floor
            // 铜上错金，玉上填金。
            case .bronze, .jade:
                spot.color = mix(spot.color, t.gold * (0.95 + 0.25 * grain), floor)
                spot.metal += (0.35 - spot.metal) * floor
                spot.rough += (0.30 - spot.rough) * floor
            }
            spot.glow *= 1 - floor
            spot.height -= 0.16 * s(0.05, 0.95, cut)
        }
        spot.color = mix(spot.color, t.paste * (0.8 + 0.4 * grain), inked * 0.85)
        spot.metal *= 1 - inked
        spot.rough += (0.55 - spot.rough) * inked
        spot.glow *= 1 - inked
        return spot
    }

    /// 锦盒：藏青的底，织着金线的菱格和小团花；骨签是象牙白的，带子是金褐色的。
    private func brocade(_ p: SIMD3<Float>, grain: Float) -> Spot {
        let t = Self.tones, front = ChopSolid.casketHalf.y
        if ChopSolid.pin(p, front) < 0.22 {
            return Spot(color: t.bone * (0.95 + 0.12 * Noise.solid(p * SIMD3(0.5, 6, 6), seed: 200)), rough: 0.30, height: 0)
        }
        // 每一面都从正中往外排。
        let isTop = p.y > 20.6, isSide = abs(p.x) > ChopSolid.casketHalf.x - 0.35
        let q = isTop ? SIMD2(p.x, p.z) : SIMD2(isSide ? p.z : p.x, p.y - ChopSolid.seam)
        let weave = 0.5 + 0.5 * sin(q.x * 21) * sin(q.y * 21)
        if !isTop, !isSide, p.z > 0, ChopSolid.ribbon(p) > 0.4 {
            return Spot(color: t.ribbon * (0.8 + 0.35 * weave), rough: 0.75, height: 0.03 * weave)
        }
        let size: Float = 6, a = SIMD2(q.x + q.y, q.x - q.y) / size, cell = a - SIMD2(a.x.rounded(), a.y.rounded())
        let line = min(0.5 - abs(cell.x), 0.5 - abs(cell.y)), r = simd_length(cell), turn = atan2(cell.y, cell.x)
        let flower = ChopSolid.smooth(0.02, -0.02, r - 0.19 - 0.055 * cos(turn * 4)) * ChopSolid.smooth(0.035, 0.06, abs(r - 0.11))
        let gold = max(ChopSolid.smooth(0.055, 0.03, line), flower)
        let cloth = t.silk + (t.silkDeep - t.silk) * weave
        // 磨旧的地方线头断了，金色淡一点。
        let thread = t.thread * (0.75 + 0.4 * weave) * (1 + 0.35 * grain)
        return Spot(color: cloth + (thread - cloth) * gold * 0.92, rough: 0.78 - 0.28 * gold, metal: 0.35 * gold, height: 0.035 * gold + 0.03 * weave)
    }
}
