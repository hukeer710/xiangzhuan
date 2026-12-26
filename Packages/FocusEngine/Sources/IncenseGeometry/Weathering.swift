import Dispatch
import simd

/// 一张 8 位 RGBA 图，第一行是 v = 1。
public struct Raster: Sendable {
    public let width: Int, height: Int
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height * 4)
        (self.width, self.height, self.pixels) = (width, height, pixels)
    }
}

/// 沿着器物的轮廓，哪里是棱、哪里是凹。
///
/// 真东西的旧，是跟着形状走的：棱上总被摸到，磨得亮；凹处擦不着，颜色深。釉也一样，棱上流薄了发白，凹处积厚了发深。
public struct ShapeWear: Sendable {
    /// 沿轮廓从头到尾等距取样，0...1。
    public private(set) var ridge: [Float]
    public private(set) var hollow: [Float]
    /// 每个取样点的（半径, 高度），米。
    public private(set) var points: [SIMD2<Float>]
    /// 轮廓的总长，米。
    public let length: Float

    /// - Parameters:
    ///   - profile: 和 `SurfaceMesh.lathe` 用的同一条轮廓：外侧向上走，内侧向下走。
    ///   - reach: 往两边看多远（米）。越小，只认越尖的棱。
    public init(profile: [SIMD2<Float>], samples: Int = 512, reach: Float = 0.003) {
        precondition(profile.count >= 2 && samples >= 2)
        var arc: [Float] = [0]
        for i in 1..<profile.count { arc.append(arc[i - 1] + simd_distance(profile[i - 1], profile[i])) }
        let total = max(arc.last!, 1e-9)
        func at(_ s: Float) -> SIMD2<Float> {
            let s = min(max(s, 0), total)
            var i = 1
            while i < arc.count - 1, arc[i] < s { i += 1 }
            let span = arc[i] - arc[i - 1]
            return span < 1e-9 ? profile[i] : simd_mix(profile[i - 1], profile[i], SIMD2(repeating: (s - arc[i - 1]) / span))
        }
        points = (0..<samples).map { at(total * Float($0) / Float(samples - 1)) }
        length = total
        let bend = (0..<samples).map { i -> Float in
            let s = total * Float(i) / Float(samples - 1)
            // 两端没有另一半可看，不算棱也不算凹。
            guard s > reach * 0.5, s < total - reach * 0.5 else { return 0 }
            let here = at(s), back = here - at(s - reach), ahead = at(s + reach) - here
            guard simd_length(back) > 1e-7, simd_length(ahead) > 1e-7 else { return 0 }
            // 向左转是往外鼓，向右转是往里凹。
            return atan2(back.x * ahead.y - back.y * ahead.x, simd_dot(back, ahead))
        }
        ridge = bend.map { Self.smooth(0.22, 1.0, $0) }
        hollow = bend.map { Self.smooth(0.12, 0.9, -$0) }
    }

    /// 一头埋在别的东西里：离那一头 `reach` 米以内算凹处。
    public mutating func bury(start: Bool = false, end: Bool = false, reach: Float) {
        for i in hollow.indices {
            let s = length * Float(i) / Float(hollow.count - 1)
            let near = min(start ? s : .infinity, end ? length - s : .infinity)
            hollow[i] = max(hollow[i], 1 - Self.smooth(0, reach, near))
            ridge[i] *= Self.smooth(0, reach, near)
        }
    }

    /// 整件都是棱：细耳、细柄，哪儿都常摸到。
    public mutating func raise(to level: Float) {
        for i in ridge.indices { ridge[i] = max(ridge[i], level) }
    }

    static func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// 按形状做旧的表面：给一件器物单独算一套贴图。
public struct Weathering: Sendable {
    public enum Finish: Sendable {
        /// 皮色铜：平处是养出来的皮，棱上和常摸的地方磨出底下的铜。颜色都是线性的。
        case bronze(skin: SIMD3<Float>, deep: SIMD3<Float>, bare: SIMD3<Float>, polish: Float)
        /// 釉：棱上薄，透出浅色的胎；凹处和下半截积得厚，颜色深。
        case glaze(body: SIMD3<Float>, thin: SIMD3<Float>, pooled: SIMD3<Float>)
    }

    /// 接在别处的零件（足、耳）：接缝周围积垢、积釉。`at` 是角度和高度，`size` 是半径，米。
    public struct Joint: Sendable {
        public var angle: Float, point: SIMD2<Float>, size: Float
        public init(angle: Float, point: SIMD2<Float>, size: Float) {
            (self.angle, self.point, self.size) = (angle, point, size)
        }
    }

    public struct Maps: Sendable {
        public var color: Raster, rough: Raster, normal: Raster
    }

    public var finish: Finish
    public var wear: ShapeWear
    public var joints: [Joint]
    /// 扁平的圆片：斑驳按俯视的位置取。绕着圈取的话，越靠中心挤得越紧，会拉成一道道放射的条纹。
    public var isFlat: Bool

    public init(_ finish: Finish, wear: ShapeWear, joints: [Joint] = [], isFlat: Bool = false) {
        (self.finish, self.wear, self.joints, self.isFlat) = (finish, wear, joints, isFlat)
    }

    /// - Parameters:
    ///   - grain: 循环的细节图：红 = 大块的云，绿 = 细纹，蓝 = 小坑。
    ///   - tile: 循环的底色图，没有就用纯色。
    ///   - repeats: 底色图绕一圈、沿轮廓各重复几次。
    public func bake(width: Int, height: Int, grain: Raster, tile: Raster? = nil, repeats: SIMD2<Float> = [1, 1]) -> Maps {
        // 细节图一格约 12 厘米见方，按实际大小铺，绕一圈取整才接得上。
        let around = 2 * Float.pi * (wear.points.map(\.x).max() ?? 0.1)
        let grainRepeats = SIMD2<Float>(max((around / 0.12).rounded(), 1), wear.length / 0.12)
        var color = [UInt8](repeating: 255, count: width * height * 4), rough = color, normal = color
        var relief = [Float](repeating: 0, count: width * height)
        let samples = wear.ridge.count

        color.withUnsafeMutableBufferPointer { color in
            rough.withUnsafeMutableBufferPointer { rough in
                relief.withUnsafeMutableBufferPointer { relief in
                    nonisolated(unsafe) let (color, rough, relief) = (color, rough, relief)
                    DispatchQueue.concurrentPerform(iterations: height) { y in
                        let v = 1 - (Float(y) + 0.5) / Float(height)
                        let k = min(max(v * Float(samples - 1), 0), Float(samples) - 1.001), i = Int(k), f = k - Float(i)
                        let ridge = wear.ridge[i] * (1 - f) + wear.ridge[i + 1] * f
                        let hollow = wear.hollow[i] * (1 - f) + wear.hollow[i + 1] * f
                        let point = simd_mix(wear.points[i], wear.points[i + 1], SIMD2(repeating: f))
                        // 离这一行近的接缝才算。
                        let near = joints.filter { simd_distance($0.point, point) < $0.size * 2.2 }
                        for x in 0..<width {
                            let u = (Float(x) + 0.5) / Float(width)
                            let g: SIMD3<Float>, far: Float
                            if isFlat {
                                let angle = u * 2 * .pi, spot = SIMD2(cos(angle), sin(angle)) * point.x / 0.12
                                g = Self.sample(grain, spot)
                                far = Self.sample(grain, spot * 0.41 + SIMD2(0.37, 0.19)).x
                            } else {
                                g = Self.sample(grain, [u, v] * grainRepeats)
                                far = Self.sample(grain, [u * max((grainRepeats.x * 0.4).rounded(), 1) + 0.37, v * grainRepeats.y * 0.41 + 0.19]).x
                            }
                            var seam: Float = 0
                            for joint in near {
                                var turn = abs(u * 2 * .pi - joint.angle).truncatingRemainder(dividingBy: 2 * .pi)
                                if turn > .pi { turn = 2 * .pi - turn }
                                let d = simd_length(SIMD2(turn * point.x, simd_distance(joint.point, point)))
                                seam = max(seam, 1 - ShapeWear.smooth(joint.size * 0.9, joint.size * (1.5 + 0.7 * g.x), d))
                            }
                            let base = tile.map { Self.linear(Self.sample($0, [u, v] * repeats)) }
                            let (c, r, h) = shade(ridge, max(hollow, seam), v, g, far, base)
                            let p = (y * width + x) * 4
                            color[p] = Self.encode(c.x); color[p + 1] = Self.encode(c.y); color[p + 2] = Self.encode(c.z)
                            let byte = UInt8(min(max(r, 0.02), 1) * 255 + 0.5)
                            rough[p] = byte; rough[p + 1] = byte; rough[p + 2] = byte
                            relief[y * width + x] = h
                        }
                    }
                }
            }
        }
        // 高度换算成法线。`relief` 的单位是毫米。
        let step = SIMD2<Float>(around / Float(width), wear.length / Float(height)) * 1000
        normal.withUnsafeMutableBufferPointer { normal in
            nonisolated(unsafe) let normal = normal
            let relief = relief
            DispatchQueue.concurrentPerform(iterations: height) { y in
                let up = max(y - 1, 0) * width, down = min(y + 1, height - 1) * width, row = y * width
                for x in 0..<width {
                    let dx = (relief[row + (x + 1) % width] - relief[row + (x + width - 1) % width]) / (2 * step.x)
                    let dy = (relief[up + x] - relief[down + x]) / (2 * step.y)
                    let n = simd_normalize(SIMD3<Float>(-dx, -dy, 1)) * 0.5 + 0.5
                    let p = (row + x) * 4
                    normal[p] = UInt8(n.x * 255 + 0.5); normal[p + 1] = UInt8(n.y * 255 + 0.5); normal[p + 2] = UInt8(n.z * 255 + 0.5)
                }
            }
        }
        return Maps(color: Raster(width: width, height: height, pixels: color),
                    rough: Raster(width: width, height: height, pixels: rough),
                    normal: Raster(width: width, height: height, pixels: normal))
    }

    /// 一个点的颜色、粗糙度、起伏（毫米）。
    private func shade(_ ridge: Float, _ hollow: Float, _ v: Float, _ g: SIMD3<Float>, _ far: Float, _ base: SIMD3<Float>?) -> (SIMD3<Float>, Float, Float) {
        let cloud = g.x * 2 - 1, fine = g.y * 2 - 1, pit = g.z, drift = far * 2 - 1
        switch finish {
        case let .bronze(skin, deep, bare, polish):
            // 皮色一块深一块浅，边界是洇开的。
            var c = simd_mix(skin, deep, SIMD3(repeating: ShapeWear.smooth(-0.35, 0.75, 0.75 * drift + 0.45 * cloud)))
            // 棱上磨出铜色。磨损不齐，所以掺进云和细纹。
            let rubbed = ShapeWear.smooth(0.34, 0.92, ridge * 1.05 + polish * 0.55 + 0.20 * cloud + 0.22 * drift + 0.10 * fine - 0.5 * hollow)
            c = simd_mix(c, bare, SIMD3(repeating: rubbed))
            let grime = min(hollow * (0.75 + 0.25 * cloud) + pit * 0.5 * (1 - rubbed), 1)
            c = simd_mix(c, deep * 0.35, SIMD3(repeating: grime * 0.8))
            c *= 1 + 0.05 * fine
            return (c, 0.34 + 0.07 * cloud + 0.04 * fine - 0.12 * rubbed + 0.26 * grime, 0.030 * cloud + 0.006 * fine - 0.035 * pit)
        case let .glaze(body, thin, pooled):
            var c = base ?? body
            // 釉往下淌：越靠下越厚。
            let thick = ShapeWear.smooth(0.15, 1.0, hollow + 0.35 * (1 - v) + 0.16 * drift)
            c = simd_mix(c, c * pooled / simd_max(body, SIMD3(repeating: 1e-3)), SIMD3(repeating: thick))
            c = simd_mix(c, thin, SIMD3(repeating: ShapeWear.smooth(0.25, 0.95, ridge + 0.10 * cloud) * 0.85))
            c *= 1 + 0.045 * drift + 0.025 * cloud
            // 零星的棕眼。
            c = simd_mix(c, c * 0.55, SIMD3(repeating: ShapeWear.smooth(0.75, 1, pit) * 0.35))
            return (c, 0.36 + 0.05 * cloud, 0.055 * drift + 0.012 * cloud)
        }
    }

    // MARK: 取样

    /// 循环取样，双线性，0...1。
    @inline(__always) static func sample(_ r: Raster, _ uv: SIMD2<Float>) -> SIMD3<Float> {
        let x = (uv.x - uv.x.rounded(.down)) * Float(r.width) - 0.5, y = (1 - (uv.y - uv.y.rounded(.down))) * Float(r.height) - 0.5
        let x0 = Int(x.rounded(.down)), y0 = Int(y.rounded(.down)), fx = x - Float(x0), fy = y - Float(y0)
        return r.pixels.withUnsafeBufferPointer { p in
            func texel(_ x: Int, _ y: Int) -> SIMD3<Float> {
                let i = ((y + r.height) % r.height * r.width + (x + r.width) % r.width) * 4
                return SIMD3(Float(p[i]), Float(p[i + 1]), Float(p[i + 2])) / 255
            }
            let top = texel(x0, y0) * (1 - fx) + texel(x0 + 1, y0) * fx
            let bottom = texel(x0, y0 + 1) * (1 - fx) + texel(x0 + 1, y0 + 1) * fx
            return top * (1 - fy) + bottom * fy
        }
    }

    /// sRGB → 线性，近似成 2.2 次方。
    private static func linear(_ c: SIMD3<Float>) -> SIMD3<Float> { SIMD3(pow(c.x, 2.2), pow(c.y, 2.2), pow(c.z, 2.2)) }

    private static let curve: [UInt8] = (0...4095).map { UInt8(pow(Float($0) / 4095, 1 / 2.2) * 255 + 0.5) }
    @inline(__always) private static func encode(_ x: Float) -> UInt8 { curve[Int(min(max(x, 0), 1) * 4095)] }
}
