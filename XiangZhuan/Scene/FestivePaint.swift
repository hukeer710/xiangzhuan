import CoreGraphics
import Foundation
import ImageIO
import IncenseGeometry
import simd

/// 节日篆模的彩香：颜色只看落在哪里，所以撒在模具上的粉、起模后的粉脊，拼起来是同一幅。
/// 画成一张俯视的图。
enum FestivePaint: Sendable {
    /// 中间一颗红星，外面一道光一个颜色。
    case fireworks
    /// 年画上的小羊：身上偏粉的白，一团团的毛当中浅、凹处深，刘海和小脚是珊瑚红化到橙。
    case lamb

    /// 图盖住的那一块，从正中到边（米）。比模具大一圈，洒在边上的粉也有颜色。
    static let half: Float = 0.0665
    private static let pixels = 1536
    /// 颗粒贴图一格铺多大（米），和普通香粉一样。
    private static let grain: Float = 0.04
    /// 颗粒的明暗用几成。用足了，淡的颜色会压深。
    private static let grainDepth: CGFloat = 0.45

    // 和 `SealPattern.yanhua` 的走线对得上：烟花的中心、歪的角度、往下坠的弧度、二十道光从哪里数起。
    private static let scale: Float = 1.073 / 0.0602
    private static let shift = SIMD2<Float>(0.07, 0.05), center = SIMD2<Float>(0, 0.19)
    private static let tilt: Float = 15 * .pi / 180, fall: Float = 0.30, first: Float = 99 * .pi / 180
    private static let rays = 20

    private static let red = SIMD3<Float>(1.00, 0.57, 0.55), apricot = SIMD3<Float>(1.00, 0.80, 0.62)
    /// 每道光一个颜色，轮着来，像蜡笔画的烟花：红、天蓝、粉、橙、紫。相邻的两道总不一样。
    private static let colors: [SIMD3<Float>] = [red, [0.61, 0.88, 1.00], [1.00, 0.69, 0.87], [1.00, 0.81, 0.54], [0.80, 0.73, 1.00]]

    // 小羊的颜色照着年画来：身上是偏粉的白，刘海和小脚从珊瑚红化到橙、再化到金黄。
    private static let coral = SIMD3<Float>(1.00, 0.55, 0.46), orange = SIMD3<Float>(1.00, 0.70, 0.44), gold = SIMD3<Float>(1.00, 0.88, 0.60)
    private static let shell = SIMD3<Float>(1.00, 0.95, 0.94), blush = SIMD3<Float>(1.00, 0.85, 0.83), rosy = SIMD3<Float>(1.00, 0.70, 0.69), lilac = SIMD3<Float>(0.91, 0.78, 0.94)

    /// 小羊的走线上，走到全长的几成是什么颜色，中间匀着化开。分段和 `SealPattern.yang` 的走线对得上。
    private static let lambStops: [(at: Float, color: SIMD3<Float>)] = {
        // 刘海、左耳、脸（鼻头深一点）、右耳。
        var stops: [(at: Float, color: SIMD3<Float>)] = [
            (0, gold), (0.030, orange), (0.066, coral), (0.092, rosy), (0.115, blush), (0.145, shell), (0.165, blush), (0.190, rosy), (0.216, blush), (0.236, shell), (0.262, blush), (0.284, rosy),
        ]
        /// 一团毛：当中最白，往两边一点点变粉，凹处最深。
        func puff(_ a: Float, _ b: Float, from deep: SIMD3<Float> = rosy) {
            let w = b - a
            stops += [(a, deep), (a + 0.20 * w, blush), (a + 0.42 * w, shell), (a + 0.62 * w, shell), (a + 0.82 * w, blush)]
        }
        func foot(_ a: Float, _ b: Float) {
            let w = b - a
            stops += [(a, blush), (a + 0.22 * w, orange), (a + 0.42 * w, coral), (a + 0.58 * w, coral), (a + 0.78 * w, orange)]
        }
        puff(0.302, 0.395)
        puff(0.395, 0.460)
        puff(0.460, 0.527, from: lilac)
        foot(0.527, 0.594)
        stops += [(0.594, blush), (0.611, shell)]   // 肚子
        foot(0.628, 0.697)
        puff(0.697, 0.747, from: blush)
        puff(0.747, 0.799, from: lilac)
        puff(0.799, 0.847)
        puff(0.847, 0.899)
        puff(0.899, 0.950)
        puff(0.950, 1.010)
        return stops
    }()

    private static func lamb(at t: Float) -> SIMD3<Float> {
        guard let next = lambStops.firstIndex(where: { $0.at > t }), next > 0 else { return lambStops[lambStops.count - 1].color }
        let a = lambStops[next - 1], b = lambStops[next], k = (t - a.at) / (b.at - a.at)
        return simd_mix(a.color, b.color, SIMD3(repeating: k))
    }

    /// 用到的几种颜色。
    private var palette: [SIMD3<Float>] {
        switch self {
        case .fireworks: Self.colors
        case .lamb: [Self.shell, Self.blush, Self.shell, Self.rosy, Self.blush, Self.coral, Self.gold]
        }
    }

    /// 撒下来的粉粒，在这两种颜色之间。
    var grains: (SIMD3<Float>, SIMD3<Float>) {
        switch self {
        case .fireworks: ([1.00, 0.62, 0.36], [0.60, 0.60, 1.00])
        case .lamb: (Self.shell, Self.rosy)
        }
    }

    /// 灰面上一点（米）的颜色，sRGB。
    private var color: (SIMD2<Float>) -> SIMD3<Float> {
        switch self {
        case .fireworks: return Self.fireworks(at:)
        case .lamb:
            // 离走线的哪一处最近，就是那一处的颜色。
            let path = SealPattern.yang.path, count = 420
            let line = (0...count).map { i in
                let t = Float(i) / Float(count)
                return (path.point(at: t), Self.lamb(at: t))
            }
            return { p in
                var nearest = Float.infinity, color = Self.coral
                for (q, c) in line {
                    let d = simd_distance_squared(p, q)
                    if d < nearest { (nearest, color) = (d, c) }
                }
                return color
            }
        }
    }

    private static func fireworks(at p: SIMD2<Float>) -> SIMD3<Float> {
        // 图样里 y 朝上，灰面上 z 朝着人。
        let q = SIMD2(p.x, -p.y) * scale - shift
        let v = SIMD2(q.x * cos(tilt) - q.y * sin(tilt), q.x * sin(tilt) + q.y * cos(tilt)) - center
        // 光是往下弯的，先把它扳直，才知道落在哪一道上。
        var r = simd_length(v)
        for _ in 0..<6 { r = simd_length(SIMD2(v.x, v.y + fall * r * r)) }
        let angle = atan2(v.y + fall * r * r, v.x)
        func rise(_ a: Float, _ b: Float) -> Float { let t = min(max((r - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
        // 中间的星：角尖是红的，往里化成杏色。
        let star = simd_mix(apricot, red, SIMD3(repeating: rise(0.20, 0.36)))
        if r < 0.39 { return star }
        var turn = (first - angle) / (2 * .pi)
        turn -= turn.rounded(.down)
        // 两道光挨着的地方，颜色慢慢化过去：根上化得宽，越往外越是自己的颜色。
        let place = turn * Float(rays), k = min(Int(place), rays - 1), along = place - Float(k)
        let edge = 0.5 - 0.44 * rise(0.44, 0.72)
        let toNext = max((along - (1 - edge)) / (2 * edge), 0), toLast = max((edge - along) / (2 * edge), 0)
        func ray(_ k: Int) -> SIMD3<Float> { colors[(k + rays) % rays % colors.count] }
        let light = ray(k) * (1 - toNext - toLast) + ray(k + 1) * toNext + ray(k - 1) * toLast
        // 根上浅，尖上深。
        let shaded = simd_mix(light, SIMD3(repeating: 1), SIMD3(repeating: 0.22 * (1 - rise(0.46, 0.90))))
        return simd_mix(star, shaded, SIMD3(repeating: rise(0.39, 0.45)))
    }

    /// 上好颜色、铺好颗粒的一张。
    func colorImage() -> CGImage? {
        guard let speckle = Self.image("powder_fine_color") else { return nil }
        let n = 384, color = color, half = Self.half
        // 贴到灰面上时，图的下边朝着书案里面，所以上下要倒着画。
        guard let flat = Self.image(n, color: { x, y in color((SIMD2(Float(x) + 0.5, Float(n - 1 - y) + 0.5) / Float(n) * 2 - 1) * half) }) else { return nil }
        return Self.draw { context, whole in
            context.interpolationQuality = .high
            context.draw(flat, in: whole)
            context.setBlendMode(.multiply)
            context.setAlpha(Self.grainDepth)
            Self.tile(speckle, in: context)
        }
    }

    /// 粉盒里、匙子上的：几种颜色混在一起，还没有分开。
    func mixedImage() -> CGImage? {
        guard let speckle = Self.image("powder_fine_color") else { return nil }
        let n = 512, all = palette
        let mean = all.reduce(.zero, +) / Float(all.count)
        guard let flat = Self.image(n, color: { x, y in
            // 一小撮一个颜色，边上参差不齐。
            let p = SIMD2(Float(x), Float(y)) / Float(n) * 60
            let bent = p + SIMD2(Noise.value(p * 1.7, seed: 5), Noise.value(p * 1.7, seed: 6)) * 0.8
            let pinch = Noise.hash(Int(bent.x.rounded(.down)) + 500, Int(bent.y.rounded(.down)) + 500, seed: 7)
            return simd_mix(all[min(Int(pinch * Float(all.count)), all.count - 1)], mean, SIMD3(repeating: 0.15))
        }) else { return nil }
        return Self.draw { context, whole in
            context.draw(flat, in: whole)
            context.setBlendMode(.multiply)
            context.setAlpha(Self.grainDepth)
            context.draw(speckle, in: whole)
        }
    }

    private static func image(_ n: Int, color: (Int, Int) -> SIMD3<Float>) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: n * n * 4)
        for y in 0..<n {
            for x in 0..<n {
                let c = simd_clamp(color(x, y), .zero, .one) * 255, i = (y * n + x) * 4
                (bytes[i], bytes[i + 1], bytes[i + 2]) = (UInt8(c.x), UInt8(c.y), UInt8(c.z))
            }
        }
        return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: space, bitmapInfo: info,
                       provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// 颗粒的起伏，铺得和颜色一样密。
    static func normalImage() -> CGImage? {
        guard let bumps = image("powder_fine_normal") else { return nil }
        return draw { context, _ in tile(bumps, in: context) }
    }

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)

    private static func image(_ name: String) -> CGImage? {
        Bundle.main.url(forResource: name, withExtension: "jpg")
            .flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    private static func tile(_ image: CGImage, in context: CGContext) {
        let side = CGFloat(grain / (2 * half)) * CGFloat(pixels)
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side), byTiling: true)
    }

    private static func draw(_ paint: (CGContext, CGRect) -> Void) -> CGImage? {
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info.rawValue) else { return nil }
        paint(context, CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return context.makeImage()
    }
}
