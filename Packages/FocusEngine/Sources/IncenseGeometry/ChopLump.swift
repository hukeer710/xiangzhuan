import simd

/// 一块石料：从大石头的哪里、朝哪个方向切下来的，里面有几道石筋和裂、杂色多不多。
/// 全由名字决定：名字不同花纹就不同，同一个名字每次都一样。
public struct ChopLump: Sendable {
    /// 整块料偏向哪种颜色：同一种石头也有本色、偏浅、偏深、偏暖的。
    enum Lean: Int { case plain, light, deep, warm }
    let lean: Lean, leaning: Float
    /// 印章里的位置换成大石头里的位置。
    let turn: simd_float3x3, shift: SIMD3<Float>
    /// 石筋和裂的平面：法线，和离原点多远（毫米，印章的坐标）。
    let veins: [SIMD4<Float>], cracks: [SIMD4<Float>]
    /// 比平常通透多少、杂色多多少、锈或血多多少。
    let clear: Float, warm: Float, spread: Float
    /// 砂点的多少，花纹的疏密，1 是平常。
    let flecks: Float, scale: Float
    /// 花纹顺着一个方向拉长：接近 1 是一团团的云，大了是一条条的。
    let bed: SIMD3<Float>, stretch: Float
    /// 整块的颜色偏一点点。
    let tint: SIMD3<Float>

    /// 系统的哈希每次启动都不一样，所以自己算。
    private static func hash(_ name: String) -> UInt64 {
        name.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01B3 }
    }
    /// 把花纹顺着 `bed` 拉长。
    func stretched(_ r: SIMD3<Float>) -> SIMD3<Float> { r - bed * simd_dot(r, bed) * (1 - 1 / stretch) }

    /// 给噪声用的种子，也由名字决定。
    public static func seed(_ name: String) -> Int { Int(hash(name) % 100_000) }

    public init(_ name: String) {
        // 开头的数是挑出来的：让印谱里同一类的几枚偏的颜色都不一样。改了它，所有印章的花纹都会变，照片要重拍。
        var state = Self.hash("4121:" + name)
        func next(_ range: ClosedRange<Float>) -> Float {
            state &+= 0x9E37_79B9_7F4A_7C15
            var h = state
            h = (h ^ (h >> 30)) &* 0xBF58_476D_1CE4_E5B9
            h = (h ^ (h >> 27)) &* 0x94D0_49BB_1331_11EB
            h ^= h >> 31
            return range.lowerBound + (range.upperBound - range.lowerBound) * Float(h >> 40) / Float(1 << 24)
        }
        lean = Lean(rawValue: Int(next(0...3.999))) ?? .plain
        leaning = next(0.55...0.75)
        func direction() -> SIMD3<Float> {
            let y = next(-1...1), a = next(0...(2 * .pi)), r = (1 - y * y).squareRoot()
            return [cos(a) * r, y, sin(a) * r]
        }
        /// 穿过印身里随便一点的平面。
        func plane(_ normal: SIMD3<Float>) -> SIMD4<Float> {
            let n = simd_normalize(normal), p = SIMD3(next(-9...9), next(4...27), next(-9...9))
            return SIMD4(n, simd_dot(n, p))
        }
        turn = simd_float3x3(simd_quatf(angle: next(0...(2 * .pi)), axis: direction()))
        shift = [next(-300...300), next(-300...300), next(-300...300)]
        // 石筋大多顺着一个方向，像一层层的；裂就没有准。
        bed = direction()
        let layer = turn.transpose * bed
        veins = (0..<Int(next(2...5.99))).map { _ in plane(layer + direction() * 0.22) } + [plane(direction())]
        cracks = (0..<Int(next(1...3.99))).map { _ in plane(direction()) }
        clear = next(-0.24...0.22)
        warm = next(-0.20...0.30)
        spread = next(-1...1)
        flecks = next(0.2...1.7)
        scale = next(0.70...1.35)
        stretch = next(1...3.4)
        let light = next(0.80...1.12), hue = next(-0.10...0.12)
        tint = SIMD3(1 + hue, 1, 1 - hue) * light
    }
}
