import IncenseGeometry
import Metal
import RealityKit
import UIKit

/// 一缕细烟：从火点拉起的一条飘带，下段笔直，越往上越散、越卷。
///
/// 做法是每隔一小会儿从火点放出一个点，让它随气流上升、被扰动，
/// 再把这些点连成一条始终朝向镜头的带子。
@MainActor
final class SmokeRibbon {
    let entity = Entity()
    /// 停止放烟后，已经升起的烟会继续飘完。
    var isEmitting = false
    /// 还看得见烟。
    var isVisible: Bool { isEmitting || !puffs.isEmpty }

    private struct Puff {
        var position: SIMD3<Float>
        var age: Float
    }

    private struct Vertex {
        var position: (Float, Float, Float)
        var uv: (Float, Float)
    }

    private let capacity = 120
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
    private let mesh: LowLevelMesh?

    init(material: UnlitMaterial, lifetime: Float, width: Float, seed: Float) {
        self.lifetime = lifetime
        self.width = width
        self.seed = seed
        let descriptor = LowLevelMesh.Descriptor(
            vertexCapacity: capacity * 2,
            vertexAttributes: [
                .init(semantic: .position, format: .float3, offset: 0),
                .init(semantic: .uv0, format: .float2, offset: MemoryLayout<Vertex>.offset(of: \.uv)!),
            ],
            vertexLayouts: [.init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride)],
            indexCapacity: (capacity - 1) * 6,
            indexType: .uint32
        )
        mesh = try? LowLevelMesh(descriptor: descriptor)
        guard let mesh, let resource = try? MeshResource(from: mesh) else { return }
        let count = capacity
        mesh.withUnsafeMutableIndices { raw in
            let out = raw.bindMemory(to: UInt32.self)
            for i in 0..<(count - 1) {
                let a = UInt32(i * 2)
                for (k, v) in [a, a + 1, a + 2, a + 1, a + 3, a + 2].enumerated() { out[i * 6 + k] = v }
            }
        }
        entity.components.set(ModelComponent(mesh: resource, materials: [material]))
        entity.isEnabled = false
    }

    /// - Parameters:
    ///   - source: 火点的位置。
    ///   - eye: 镜头位置，带子要正对着它。
    func step(_ dt: Float, source: SIMD3<Float>, eye: SIMD3<Float>) {
        // 烟的动作总按每秒 60 步算，画得慢时形状也一样。
        let steps = max(Int((dt * 60).rounded()), 1)
        for _ in 0..<steps { advance(dt / Float(steps), source: source) }
        draw(source: source, eye: eye)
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
            if puffs.count > capacity - 1 { puffs.removeLast() }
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
        entity.isEnabled = false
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

    private func draw(source: SIMD3<Float>, eye: SIMD3<Float>) {
        guard let mesh, puffs.count >= 3 else { entity.isEnabled = false; return }
        entity.isEnabled = true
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
        var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
        mesh.replaceUnsafeMutableBytes(bufferIndex: 0) { raw in
            let out = raw.bindMemory(to: Vertex.self)
            for i in 0..<capacity {
                let k = min(i, line.count - 1)
                let p = line[k].position
                let t = min(line[k].age / lifetime, 1)
                let side = sides[k]
                // 刚点燃时烟还没升到头，最前面这一截要变淡、收细，不能是平口。
                let toHead = max(head - line[k].age, 0) / 1.2
                var taper = simd_mix(min(max(toHead * 1.6, 0), 1).squareRoot(), 1, settled)
                // 香灭了、烧完了：最后一缕离开火点，下端也收细。
                if !isEmitting { taper *= min(max(line[k].age - sinceStopped, 0) / 0.8, 1).squareRoot() }
                // 飘带会自己翻转：宽度时宽时窄，才有烟的层次。
                let twist = 0.62 + 0.38 * sin(p.y * 58 - clock * 0.8 + seed * 3)
                let spread = 0.0011 + width * pow(t, 0.85) * (t < 0.12 ? 1 : simd_mix(1, twist, min((t - 0.12) * 4, 1)))
                let half = min(spread * taper, room[k])
                let a = p - side * half, b = p + side * half
                let v = (1 - max(t, 1 - toHead * toHead)) * remains
                out[i * 2] = Vertex(position: (a.x, a.y, a.z), uv: (0, v))
                out[i * 2 + 1] = Vertex(position: (b.x, b.y, b.z), uv: (1, v))
                lo = simd_min(lo, simd_min(a, b))
                hi = simd_max(hi, simd_max(a, b))
            }
        }
        mesh.parts.replaceAll([.init(indexCount: (line.count - 1) * 6, bounds: BoundingBox(min: lo, max: hi))])
    }
}

/// 偶尔迸出的小火星。
enum SceneEffects {
    @MainActor static func sparks() -> Entity {
        var e = ParticleEmitterComponent()
        e.emitterShape = .point
        e.emissionDirection = [0, 1, 0]
        e.speed = 0.022
        e.speedVariation = 0.010
        e.particlesInheritTransform = false
        e.mainEmitter.birthRate = 0.8
        e.mainEmitter.lifeSpan = 0.6
        e.mainEmitter.lifeSpanVariation = 0.3
        e.mainEmitter.size = 0.00045
        e.mainEmitter.spreadingAngle = 0.7
        e.mainEmitter.acceleration = [0, -0.05, 0]
        e.mainEmitter.color = .evolving(
            start: .single(UIColor(red: 1, green: 0.72, blue: 0.3, alpha: 1)),
            end: .single(UIColor(red: 1, green: 0.22, blue: 0.04, alpha: 0))
        )
        e.mainEmitter.blendMode = .additive
        e.mainEmitter.isLightingEnabled = false
        let entity = Entity()
        entity.components.set(e)
        return entity
    }
}
