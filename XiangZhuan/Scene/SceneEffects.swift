import Metal
import MetalKit
import simd

/// 一缕细烟：从火点拉起的一条飘带，下段笔直，越往上越散、越卷。
///
/// 做法是每隔一小会儿从火点放出一个点，让它随气流上升、被扰动，
/// 再把这些点连成一条始终朝向镜头的带子。
@MainActor
final class SmokeRibbon {
    /// 停止放烟后，已经升起的烟会继续飘完。
    var isEmitting = false
    /// 还看得见烟。
    var isVisible: Bool { isEmitting || !puffs.isEmpty }

    private struct Puff {
        var position: SIMD3<Float>
        var age: Float
    }

    /// 一条带子最多由多少个点连成。
    static let capacity = 120
    /// 多浓。
    let opacity: Float
    private let interval: Float = 0.045
    private let lifetime: Float
    private let width: Float
    private let seed: Float
    private var puffs: [Puff] = []
    private var clock: Float = 0
    private var sinceLast: Float = 0
    /// 这一缕烧了多久。最前头那一截按它算，不按点数算：点数一格一格地跳，烟就一顿一顿的。
    private var sinceStarted: Float = 0
    /// 断烟以后过了多久。
    private var sinceStopped: Float = 0
    /// 断烟后，剩下的一缕在这么久里散尽。
    private let vanishing: Float = 2.6
    private var source = SIMD3<Float>()

    init(opacity: Float, lifetime: Float, width: Float, seed: Float) {
        self.opacity = opacity
        self.lifetime = lifetime
        self.width = width
        self.seed = seed
    }

    /// - Parameter source: 火点的位置。
    func step(_ dt: Float, source: SIMD3<Float>) {
        self.source = source
        // 烟的动作总按每秒 60 步算，画得慢时形状也一样。
        let steps = max(Int((dt * 60).rounded()), 1)
        for _ in 0..<steps { advance(dt / Float(steps), source: source) }
    }

    private func advance(_ dt: Float, source: SIMD3<Float>) {
        clock += dt
        for i in puffs.indices {
            puffs[i].age += dt
            let p = puffs[i].position, age = puffs[i].age
            // 刚离开火点时是平稳的层流，升高后才乱起来。
            let unrest = min(max((age - 0.5) / 2.2, 0), 1)
            let rise: Float = 0.050 - 0.010 * unrest
            let sway = SIMD3<Float>(
                sin(p.y * 46 - clock * 1.5 + seed) * 0.012 + sin(p.y * 97 + clock * 0.9 + seed * 2.3) * 0.009,
                0,
                cos(p.y * 39 - clock * 1.1 + seed * 1.7) * 0.010
            ) * unrest
            let draft = SIMD3<Float>(sin(clock * 0.37 + seed) * 0.0022 + 0.0014, 0, 0)
            puffs[i].position = p + (SIMD3(0, rise, 0) + sway + draft) * dt
        }
        relax(dt, source: source)
        puffs.removeAll { $0.age >= lifetime }
        sinceStopped = isEmitting ? 0 : sinceStopped + dt
        if sinceStopped >= vanishing { puffs = [] }

        sinceStarted = puffs.isEmpty && !isEmitting ? 0 : sinceStarted + dt
        sinceLast += dt
        if isEmitting, sinceLast >= interval {
            // 多等的零头留到下一个，点和点之间才一样远。
            sinceLast = sinceLast < interval * 2 ? sinceLast - interval : 0
            puffs.insert(Puff(position: source + [0, 0.050 * sinceLast, 0], age: sinceLast), at: 0)
            if puffs.count > Self.capacity - 2 { puffs.removeLast() }
        }
    }

    /// 空气有黏滞：火头一动，烟柱会被扯弯，但弯处很快就拉圆了，不会留着硬角。
    private func relax(_ dt: Float, source: SIMD3<Float>) {
        guard puffs.count > 2 else { return }
        let pull = min(dt * 22, 0.45)
        for _ in 0..<2 {
            var below = isEmitting ? source : puffs[0].position
            for i in 0..<(puffs.count - 1) {
                let p = puffs[i].position
                puffs[i].position += ((below + puffs[i + 1].position) / 2 - p) * SIMD3(pull, pull * 0.3, pull)
                below = p
            }
        }
    }

    func clear() {
        puffs = []
        sinceStarted = 0
    }

    /// 每一处最多能有多宽（半边）。比弯的半径还宽，内侧就会折过来盖住自己，画出一道道细纹。
    private static func room(_ points: [SIMD3<Float>], _ sides: [SIMD3<Float>], eye: SIMD3<Float>) -> [Float] {
        let last = points.count - 1
        let radius = points.indices.map { k -> Float in
            let a = max(k - 1, 0), b = min(k + 1, last), turn = simd_distance(sides[a], sides[b])
            guard turn > 0.002 else { return 1 }
            // 只算画面上看得见的那段路：朝着镜头走的不算，看上去弯得更急。
            let ahead = simd_normalize(simd_cross(eye - points[k], sides[k]))
            return abs(simd_dot(points[b] - points[a], ahead)) / turn
        }
        // 弯处前后一起收窄，再抹匀，看不出是在哪里收的。
        let narrow = points.indices.map { k in radius[max(k - 6, 0)...min(k + 6, last)].min()! * 0.7 }
        return points.indices.map { k in
            let near = narrow[max(k - 6, 0)...min(k + 6, last)]
            return near.reduce(0, +) / Float(near.count)
        }
    }

    /// 把带子写成一长条三角形，左右两边的点交替着排。
    /// - Parameter eye: 镜头位置，带子要正对着它。
    /// - Returns: 写了多少个点。
    func write(to out: UnsafeMutablePointer<Haze.Vertex>, eye: SIMD3<Float>) -> Int {
        guard puffs.count >= 3 else { return 0 }
        // 正在冒烟时，带子的下端始终接在火点上。刚放出的点还在火点上，就不用再接。
        var line = puffs
        if isEmitting, simd_distance(puffs[0].position, source) > 0.0004 { line.insert(Puff(position: source, age: 0), at: 0) }
        // 最老的一缕快到寿命时，贴图自己会淡到没有，收细也就慢慢不需要了。
        let head = min(sinceStarted, lifetime), settled = min(max((head - (lifetime - 1.6)) / 1.5, 0), 1)
        // 断了的烟整缕一起变淡，不会剩下一小截飘着。
        let left = 1 - min(sinceStopped / vanishing, 1), remains = left * left * (3 - 2 * left)
        // 方向取前后一小段的平均，再偏向竖直，急转弯处就不会折起来。
        let sides = line.indices.map { k in
            let along = line[min(k + 5, line.count - 1)].position - line[max(k - 5, 0)].position + [0, 0.012, 0]
            let side = simd_cross(along, eye - line[k].position)
            return simd_length(side) > 1e-9 ? simd_normalize(side) : SIMD3<Float>(1, 0, 0)
        }
        let room = Self.room(line.map(\.position), sides, eye: eye)
        for k in line.indices {
            let p = line[k].position
            let t = min(line[k].age / lifetime, 1)
            // 刚点燃时烟还没升到头，最前面这一截要变淡、收细，不能是平口。
            let toHead = max(head - line[k].age, 0) / 1.2
            var taper = simd_mix(min(max(toHead * 1.6, 0), 1).squareRoot(), 1, settled)
            // 香灭了、烧完了：最后一缕离开火点，下端也收细。
            if !isEmitting { taper *= min(max(line[k].age - sinceStopped, 0) / 0.8, 1).squareRoot() }
            // 飘带会自己翻转：宽度时宽时窄，才有烟的层次。
            let twist = 0.62 + 0.38 * sin(p.y * 58 - clock * 0.8 + seed * 3)
            let spread = 0.0011 + width * pow(t, 0.85) * (t < 0.12 ? 1 : simd_mix(1, twist, min((t - 0.12) * 4, 1)))
            let reach = min(spread * taper, room[k]), half = sides[k] * reach
            let v = (1 - max(t, 1 - toHead * toHead)) * remains
            out[k * 2] = .init(p - half, [0, v], width: reach)
            out[k * 2 + 1] = .init(p + half, [1, v], width: reach)
        }
        return line.count * 2
    }
}

/// 香烧着时一直在动的东西：烟、火点的光晕、偶尔迸出的小火星。
///
/// 不放进 RealityKit 的场景里，由 `HazeLayer` 直接画：只有几条带子，用一整套场景渲染来画，
/// 处理器要多忙一倍多，一炉香几十分钟烧下来，手机会发热。
@MainActor
final class Haze {
    /// 画的时候用的一个点。
    struct Vertex {
        var position: (Float, Float, Float)
        var uv: (Float, Float)
        /// 带子在这里有多宽。忽宽忽窄的地方，贴图要按宽度匀开，不然两个三角形接不上，边上一排锯齿。
        var width: Float
        init(_ p: SIMD3<Float>, _ uv: SIMD2<Float>, width: Float = 1) { (position, self.uv, self.width) = ((p.x, p.y, p.z), (uv.x, uv.y), max(width, 0.00001)) }
    }

    private struct Spark {
        var position: SIMD3<Float>, speed: SIMD3<Float>
        var age: Float = 0, life: Float
    }

    let smoke: [SmokeRibbon] = [
        .init(opacity: 0.62, lifetime: 4.6, width: 0.0125, seed: 0.3),
        .init(opacity: 0.46, lifetime: 4.0, width: 0.0080, seed: 4.1),
        // 最后一层又宽又淡，是散开的余烟，衬在两缕后面。
        .init(opacity: 0.20, lifetime: 5.2, width: 0.0230, seed: 7.7),
    ]
    /// 火点在哪里；没点着时没有。
    var fire: SIMD3<Float>?
    private var sparks: [Spark] = []
    private var clock: Float = 0

    var isVisible: Bool { fire != nil || smoke.contains(where: \.isVisible) }

    func clear() { for s in smoke { s.clear() } }

    func step(_ dt: Float) {
        clock += dt
        for i in sparks.indices {
            sparks[i].age += dt
            sparks[i].speed.y -= 0.05 * dt
            sparks[i].position += sparks[i].speed * dt
        }
        sparks.removeAll { $0.age >= $0.life }
        // 平均一秒多迸出一粒。
        if let fire, Float.random(in: 0..<1) < dt * 0.8 {
            let turn: Float = .random(in: 0...6.2832), lean: Float = .random(in: 0...0.7)
            let way = SIMD3(sin(lean) * cos(turn), cos(lean), sin(lean) * sin(turn))
            sparks.append(.init(position: fire, speed: way * Float.random(in: 0.012...0.032), life: .random(in: 0.3...0.9)))
        }
    }

    /// 光晕和火星：几张正对镜头的小方片，都是往上加的光。
    /// - Parameter turn: 镜头的朝向。
    func lights(turn: simd_quatf) -> [(corners: [Vertex], color: SIMD3<Float>)] {
        let right = turn.act([1, 0, 0]), up = turn.act([0, 1, 0])
        func square(_ p: SIMD3<Float>, _ half: Float) -> [Vertex] {
            [(-1, -1), (1, -1), (-1, 1), (1, 1)].map { (x: Float, y: Float) in .init(p + (right * x + up * y) * half, [(x + 1) / 2, (y + 1) / 2]) }
        }
        var all: [(corners: [Vertex], color: SIMD3<Float>)] = []
        if let fire {
            // 几个不同频率的正弦叠起来，看上去像不规则的呼吸。
            let wobble = 0.5 * sin(clock * 2.3) + 0.3 * sin(clock * 5.1 + 1.7) + 0.2 * sin(clock * 11.3 + 0.4)
            all.append((square(fire + [0, 0.0015, 0], 0.017 * (1 + 0.10 * wobble)), SIMD3(repeating: 0.263)))
        }
        for s in sparks {
            let left = 1 - s.age / s.life
            all.append((square(s.position, 0.0006), simd_mix([1, 0.04, 0.003], [1, 0.48, 0.07], SIMD3(repeating: left)) * left))
        }
        return all
    }
}
