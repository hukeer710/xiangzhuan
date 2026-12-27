import IncenseGeometry
import Testing
import simd

struct ChopTests {
    @Test("篆字的笔画都在格子里，并且撑满格子", arguments: Array("七日三旬百桂月元旦初香六合氣長不息工巧神無滅圓重燃曉四時天青寒夜千"))
    func glyphsFillTheirCell(_ character: Character) throws {
        let strokes = try #require(ChopGlyph.strokes(character))
        #expect(strokes.allSatisfy { $0.count >= 2 })
        let points = strokes.flatMap { $0 }
        #expect(points.allSatisfy { $0.x >= 0 && $0.x <= 1 && $0.y >= 0 && $0.y <= 1 })
        for axis in 0..<2 {
            let values = points.map { $0[axis] }
            #expect(values.max()! - values.min()! > 0.8)
        }
    }

    @Test("笔画密的字量得出最窄的间隔")
    func tightest() {
        // 三的三横隔开将近半格；日的两竖比横隔得更开。
        #expect(abs(ChopGlyph.tightest("三", in: [10, 20]) - 9) < 0.01)
        #expect(ChopGlyph.tightest("無", in: [10, 20]) < 2.8)
        #expect(ChopGlyph.tightest("一", in: [10, 20]) == .infinity)
    }

    @Test("圆章和葫芦章的轮廓离中心多远")
    func reach() {
        let round = ChopSolid(.round, half: [12, 12]), gourd = ChopSolid(.gourd, half: [11, 17])
        #expect(abs(round.reach(1) - 12) < 0.01)
        #expect(abs(gourd.reach(.pi / 2) - 17) < 0.1)
        #expect(abs(gourd.reach(-.pi / 2) - 17) < 0.1)
    }

    @Test("随形石的底边和刻字的轮廓对得上")
    func boulderFootMatchesFace() {
        for i in 0..<36 {
            let a = Float(i) / 36 * 2 * .pi, p = ChopBoulder.point(angle: a, t: 0)
            #expect(abs(simd_length(SIMD2(p.x, p.z)) - ChopBoulder.reach(a)) < 1e-6)
        }
    }
}

@Suite("印身")
struct ChopSolidTests {
    static let solids = [
        ChopSolid(.tile, half: [13, 13]), ChopSolid(.blossom, half: [9.5, 16]), ChopSolid(.boulder, half: [17, 14]),
        ChopSolid(.plain, half: [11, 11]), ChopSolid(.round, half: [12, 12]), ChopSolid(.gourd, half: [11, 17]),
        ChopSolid(.beast, half: [15.5, 15.5]), ChopSolid(.casket, half: ChopSolid.casketHalf),
    ]

    @Test("网格贴着表面，法线朝外，三角形朝外", arguments: 0..<8)
    func hugsTheSurface(_ i: Int) {
        let solid = Self.solids[i]
        for surface in solid.surfaces(.jade, lump: ChopLump("days/2"), note: nil, detail: 0.05) {
            let m = surface.mesh
            var off = 0, bad = 0, flipped = 0
            for (p, n) in zip(m.positions, m.normals) {
                if !(p.x.isFinite && p.y.isFinite && p.z.isFinite && n.x.isFinite) { bad += 1 }
                // 印钮脚底下的那一小块埋在里面，不算。
                if solid.distance(p * 1000) > 0.12, solid.form != .boulder { off += 1 }
            }
            for t in stride(from: 0, to: m.indices.count, by: 3) {
                let (a, b, c) = (Int(m.indices[t]), Int(m.indices[t + 1]), Int(m.indices[t + 2]))
                let face = simd_cross(m.positions[b] - m.positions[a], m.positions[c] - m.positions[a])
                if simd_length(face) > 1e-12, simd_dot(simd_normalize(face), m.normals[a]) < -0.3 { flipped += 1 }
            }
            #expect(bad == 0)
            #expect(off < m.positions.count / 100, "浮在外面的顶点：\(off) / \(m.positions.count)")
            #expect(flipped < m.indices.count / 3 / 100, "朝里的三角形：\(flipped)")
        }
    }

    @Test("每种印材换哪一块料，颜色都不越界，也不是一片死色", arguments: ChopSkin.allCases)
    func skinsVary(_ skin: ChopSkin) {
        for name in ["first/0", "unbroken/0", "moon/0", "days/2"] {
            let greens = Self.greens(skin, name)
            #expect(greens.max()! - greens.min()! > 40, "\(name)")
            #expect(greens.reduce(0, +) / greens.count < 245, "\(name)")
        }
    }

    @Test("同一种印材，名字不同花纹就不同，同一个名字每次都一样", arguments: ChopSkin.allCases.filter { $0 != .brocade })
    func everyLumpIsItsOwn(_ skin: ChopSkin) {
        let names = ["first/0", "six/0", "breath/0", "hands/0"], all = names.map { Self.greens(skin, $0) }
        #expect(Self.greens(skin, names[0]) == all[0])
        for i in 0..<all.count {
            for j in 0..<i {
                let apart = zip(all[i], all[j]).reduce(0) { $0 + abs($1.0 - $1.1) } / all[i].count
                #expect(apart >= 5, "\(names[i]) 和 \(names[j]) 只差 \(apart)")
            }
        }
    }

    @Test("同一类的几枚，整体颜色也分得开", arguments: [
        (ChopSkin.jiangyou, ["first/0", "six/0", "breath/0", "hands/0"]), (.qingtian, ["days/0", "unbroken/0", "moon/0", "rekindle/0"]),
        (.baifurong, ["dawn/0", "seasons/0"]), (.zitan, ["rain/0", "study/0"]), (.niujiao, ["hours.100/0", "hours.300/0", "hours.1000/0"]),
    ])
    func siblingsDiffer(_ skin: ChopSkin, _ names: [String]) {
        let means = names.map { name -> SIMD3<Float> in
            let pixels = Self.solids[0].surfaces(skin, lump: ChopLump(name), note: nil, detail: 0.08)[0].color.pixels
            var sum = SIMD3<Float>()
            for k in stride(from: 0, to: pixels.count, by: 4) { sum += [Float(pixels[k]), Float(pixels[k + 1]), Float(pixels[k + 2])] }
            return sum / Float(pixels.count / 4)
        }
        for i in 0..<means.count {
            for j in 0..<i {
                let apart = simd_distance(means[i], means[j])
                #expect(apart > 8, "\(names[i]) 和 \(names[j]) 只差 \(apart)")
            }
        }
    }

    @Test("没盖过印的石料，底边不沾印泥")
    func blankIsClean() {
        func reds(_ isUsed: Bool) -> Int {
            let pixels = Self.solids[0].surfaces(.qingtian, lump: ChopLump("days/0"), note: nil, isUsed: isUsed, detail: 0.2)[0].color.pixels
            return stride(from: 0, to: pixels.count, by: 4).filter { Int(pixels[$0]) > Int(pixels[$0 + 1]) * 2 }.count
        }
        #expect(reds(true) > 0)
        #expect(reds(false) == 0)
    }

    private static func greens(_ skin: ChopSkin, _ name: String) -> [Int] {
        let pixels = solids[0].surfaces(skin, lump: ChopLump(name), note: nil, detail: 0.08)[0].color.pixels
        return stride(from: 1, to: pixels.count, by: 4).map { Int(pixels[$0]) }
    }
}
