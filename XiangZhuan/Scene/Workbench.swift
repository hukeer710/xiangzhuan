import FocusEngine
import IncenseGeometry
import RealityKit
import UIKit

/// 案上的器具，和"手"怎么拿它们。
///
/// 每一步用一件工具：从瓶里或案上拿起来，跟着手走，用完放回去。
/// 工具不是死死粘在手指上，而是带一点分量地跟过来。
@MainActor
final class Workbench {
    let root = Entity()

    private enum Kind: CaseIterable { case chopsticks, tamper, feather, spoon, shovel, stick }
    private var tools: [Kind: Entity] = [:]
    /// 灰押贴着桌子的一圈暗影，拿起来就没了。
    private let tamperShade = Entity()
    /// 托扇面一类灰押柄尾的搁子；圆片灰押自己就能斜立着，用不上。
    private let stand = Entity()
    private var kit = ToolSet()
    private var vase = Entity(), box = Entity(), lid = Entity()
    private let boxPowder = ModelEntity()
    private var heap = ModelEntity()
    private let grains = Entity()
    /// 香篆起头的一点微光，告诉你火该凑到哪里。
    private let mark = ModelEntity()
    private let markLight = Entity()
    private var stickLight: Entity?

    private var inUse: Kind?
    private var clock: Float = 0
    private var shovelFacing = SIMD2<Float>(0.62, 0.78)
    /// 铲子立起来多少：往柄这边拉时要立着，粉才不会从铲面底下冒出来。
    private var shovelPitch: Float = 0
    private var seenTaps = 0
    private var sinceTap: Float = 10

    @MainActor private enum Place {
        static let vase = SIMD3<Float>(-0.108, Studio.deskY, -0.178)
        static let box = SIMD3<Float>(0.088, Studio.deskY, -0.238)
        static let lidOff = SIMD3<Float>(0.024, Studio.deskY, -0.246)
        /// 灰押平时搁在炉子前面。怎么搁看是哪一种，见 `TamperModel.rest`。
        static let tamper = Transform(rotation: simd_quatf(angle: 0.20, axis: [0, 1, 0]), translation: [-0.006, Studio.deskY, 0.166])
    }

    // MARK: - 摆放

    func build(_ assets: SceneAssets) {
        func shade(_ entity: Entity, at p: SIMD3<Float>, width: Float, depth: Float, on parent: Entity) {
            entity.components.set(ModelComponent(
                mesh: .generatePlane(width: width, depth: depth),
                materials: [assets.overlay("contact", tint: .black, opacity: 0.85)]
            ))
            entity.position = p
            parent.addChild(entity)
        }
        let bed = Entity()
        bed.transform = Place.tamper
        root.addChild(bed)
        shade(tamperShade, at: [0.010, 0.0009, 0], width: 0.170, depth: 0.070, on: bed)
        bed.addChild(stand)
        stand.position.x = TamperModel.restX
        shade(Entity(), at: [0, 0.0009, 0], width: 0.040, depth: 0.040, on: stand)
        stand.addChild(TamperModel.stand(assets: assets))
        shade(Entity(), at: Place.vase + [0, 0.0009, 0], width: 0.068, depth: 0.068, on: root)
        shade(Entity(), at: Place.box + [0, 0.0009, 0], width: 0.096, depth: 0.096, on: root)

        if let mesh = ToolKit.boxPowder() { boxPowder.model = ModelComponent(mesh: mesh, materials: []) }
        boxPowder.position = Place.box + [0, 0.0112, 0]
        root.addChild(boxPowder)

        mark.model = ModelComponent(mesh: .generatePlane(width: 0.030, height: 0.030), materials: [assets.halo()])
        mark.components.set(BillboardComponent())
        mark.isEnabled = false
        markLight.position.y = 0.004
        mark.addChild(markLight)
        root.addChild(mark)
        root.addChild(grains)

        let stick = ToolKit.stick(assets: assets)
        stick.isEnabled = false
        stick.transform = resting(.stick)
        let light = Entity()
        light.position = [0, 0.001, 0]
        stick.addChild(light)
        stickLight = light
        tools[.stick] = stick
        root.addChild(stick)
    }

    /// 换工具。没换的几样原样留着。
    func setTools(_ new: ToolSet, assets: SceneAssets) {
        let old = tools[.tamper] == nil ? nil : kit
        kit = new
        var fresh: [Kind: Entity] = [:]
        if old?.chopsticks != new.chopsticks { fresh[.chopsticks] = ToolKit.chopsticks(new.chopsticks, assets: assets) }
        if old?.tamper != new.tamper { fresh[.tamper] = TamperModel.make(new.tamper, assets: assets) }
        if old?.feather != new.feather { fresh[.feather] = ToolKit.feather(new.feather, assets: assets) }
        if old?.shovel != new.shovel { fresh[.shovel] = ToolKit.shovel(new.shovel, assets: assets) }
        if old?.spoon != new.spoon {
            let made = ToolKit.spoon(new.spoon, assets: assets)
            fresh[.spoon] = made.tool
            heap = made.heap
        }
        stand.isEnabled = new.tamper.isFan
        for (kind, tool) in fresh {
            let old = tools[kind]
            tool.transform = resting(kind)
            old?.removeFromParent()
            tools[kind] = tool
            root.addChild(tool)
        }
    }

    func setWare(_ style: CenserStyle, assets: SceneAssets) {
        for old in [vase, box, lid] { old.removeFromParent() }
        vase = ToolKit.vase(style, assets: assets)
        vase.position = Place.vase
        (box, lid) = ToolKit.box(style, assets: assets)
        box.position = Place.box
        lid.position = Place.box + [0, ToolKit.boxMouth, 0]
        for new in [vase, box, lid] { root.addChild(new) }
    }

    func setPowder(_ style: PowderStyle, assets: SceneAssets) {
        let tint = style.tint.uiColor
        let mixed = assets.trial?[style]?.mixed
        heap.model?.materials = [mixed ?? assets.dust("powder", tint: tint, tile: [0.5, 0.5])]
        boxPowder.model?.materials = [mixed ?? assets.dust("powder", tint: tint, tile: [1.3, 1.3])]

        var e = ParticleEmitterComponent()
        e.emitterShape = .sphere
        e.emitterShapeSize = SIMD3(repeating: 0.0035)
        e.birthLocation = .volume
        e.emissionDirection = [0, -1, 0]
        e.speed = 0.10
        e.speedVariation = 0.03
        e.particlesInheritTransform = false
        e.mainEmitter.birthRate = 420
        e.mainEmitter.lifeSpan = 0.085
        e.mainEmitter.lifeSpanVariation = 0.02
        e.mainEmitter.size = 0.00042
        e.mainEmitter.sizeVariation = 0.0002
        e.mainEmitter.spreadingAngle = 0.22
        e.mainEmitter.acceleration = [0, -1.6, 0]
        // 彩香撒下来是几种颜色混着的。
        func shade(_ c: SIMD3<Float>) -> UIColor { UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1) }
        e.mainEmitter.color = style.paint.map { .constant(.random(a: shade($0.grains.0), b: shade($0.grains.1))) } ?? .constant(.single(tint))
        e.mainEmitter.blendMode = .alpha
        e.mainEmitter.isLightingEnabled = false
        e.isEmitting = false
        grains.components.set(e)
    }

    /// 工具不用时放在哪儿。
    private func resting(_ kind: Kind) -> Transform {
        /// 插在瓶里：`end` 是工具朝下的那一头，`along` 是从那一头指向另一头的方向。
        func inVase(end: SIMD3<Float>, along: SIMD3<Float>, lean: SIMD3<Float>, twist: Float) -> Transform {
            let up = simd_normalize(SIMD3(0, 1, 0) + lean)
            let q = simd_quatf(angle: twist, axis: up) * simd_quatf(from: simd_normalize(along), to: up)
            return Transform(rotation: q, translation: Place.vase + [0, 0.010, 0] - lean * 0.055 - q.act(end))
        }
        switch kind {
        case .chopsticks: return inVase(end: .zero, along: [0, 1, 0], lean: [-0.10, 0, 0.06], twist: 0.5)
        case .shovel: return inVase(end: ToolKit.shovelEnd, along: -ToolKit.shovelEnd, lean: [0.13, 0, 0.02], twist: 1.3)
        case .spoon: return inVase(end: [0.128, 0.062, 0], along: [-0.128, -0.062, 0], lean: [0.02, 0, -0.10], twist: 1.9)
        case .feather: return inVase(end: [0, ToolKit.featherLength(kit.feather), 0], along: [0, -1, 0], lean: [-0.02, 0, -0.03], twist: 0.35)
        case .tamper: return Transform(matrix: Place.tamper.matrix * TamperModel.rest(kit.tamper).matrix)
        // 线香从画面右下角外面递进来。
        case .stick: return Transform(rotation: Self.held(lean: [0.5, 0.6, 0.62]), translation: [0.19, 0.10, 0.24])
        }
    }

    private static func tool(for step: Ritual.Step?) -> Kind? {
        switch step {
        case .loosenAsh: .chopsticks
        case .pressAsh: .tamper
        case .sweepRim: .feather
        case .pourPowder: .spoon
        case .levelPowder, .tapMold: .shovel
        case .lightIncense: .stick
        case .placeMold, .liftMold, .ready, nil: nil
        }
    }

    // MARK: - 每帧

    /// 线香火头的位置，冒烟用。没在点香时为 nil。
    var stickTip: Entity? { inUse == .stick && isStickHere ? tools[.stick] : nil }
    /// 线香已经递到炉子上方，这时才开始看得见烟，免得从画面外拖进来一道。
    private var isStickHere = false

    func step(_ dt: Float, state: SceneState, table: RitualTable, eye: SIMD3<Float>) {
        clock += dt
        sinceTap += dt
        if table.taps != seenTaps { seenTaps = table.taps; sinceTap = 0 }
        inUse = Self.tool(for: state.step)
        if inUse == .stick { tools[.stick]?.isEnabled = true }

        for (kind, tool) in tools where tool.isEnabled {
            let isHeld = kind == inUse
            let target = isHeld ? held(kind, state: state, table: table, eye: eye) : resting(kind)
            let gap = simd_distance(tool.position, target.translation)
            if !isHeld, gap < 0.0003 {
                tool.transform = target
                if kind == .stick { tool.isEnabled = false }
                continue
            }
            // 干活时紧跟着手，从远处拿来放回时慢一点。
            let rate: Float = isHeld ? simd_mix(24, 7, min(max((gap - 0.015) / 0.05, 0), 1)) : 7
            let k = 1 - exp(-dt * rate)
            // 走远路时拱起来一点，别从炉壁里穿过去。
            let hop = min(max(gap - 0.03, 0) * 0.5, 0.03) * k
            tool.position += (target.translation - tool.position) * k + [0, hop, 0]
            tool.orientation = simd_slerp(tool.orientation, target.rotation, k)
        }
        if inUse != .stick {
            isStickHere = false
        } else if let stick = tools[.stick], simd_distance(stick.position, held(.stick, state: state, table: table, eye: eye).translation) < 0.012 {
            isStickHere = true
        }
        tamperShade.isEnabled = inUse != .tamper

        let isPouring = state.step == .pourPowder
        let lidTarget = isPouring ? Place.lidOff : Place.box + [0, ToolKit.boxMouth, 0]
        let away = simd_distance(lid.position, lidTarget)
        if away > 0.0002 { lid.position += (lidTarget - lid.position) * (1 - exp(-dt * 7)) + [0, min(away, 0.02) * 0.06, 0] }

        heap.scale = SIMD3(1, 1, 1) * (0.25 + 0.75 * table.spoonful.squareRoot())
        heap.isEnabled = isPouring && table.spoonful > 0.02
        let isFalling = isPouring && table.hand.isDown && table.spoonful > 0
        if var e = grains.components[ParticleEmitterComponent.self], e.isEmitting != isFalling {
            e.isEmitting = isFalling
            grains.components.set(e)
        }
        if let spoon = tools[.spoon] { grains.position = spoon.position + [0, 0.002, 0] }

        let isLighting = state.step == .lightIncense
        mark.isEnabled = isLighting
        if isLighting {
            let head = table.sealHead
            mark.position = [head.x, 0.0035, head.y]
            let pulse = 0.5 + 0.5 * sin(clock * 3.2)
            mark.scale = SIMD3(repeating: 0.8 + 0.2 * pulse + 0.4 * state.stepProgress)
            // 白灰上只有光照得出颜色。快点着时越来越亮，正好接上燃烧时的火光。
            Self.setGlow(on: markLight, intensity: simd_mix(3 + 4 * pulse, 14, state.stepProgress), radius: 0.045)
            if let light = stickLight { Self.setGlow(on: light, intensity: 6 + sin(clock * 7) * 0.8, radius: 0.040) }
        }
    }

    #if DEBUG
    /// 拍缩略图用：只留一件工具，斜着举在镜头前。
    func showcase(_ category: CollectionCategory, camera: Entity) {
        let kinds: [CollectionCategory: Kind] = [.chopsticks: .chopsticks, .tamper: .tamper, .feather: .feather, .spoon: .spoon, .shovel: .shovel]
        for child in root.children { child.isEnabled = false }
        guard let kind = kinds[category], let tool = tools[kind] else { return }
        tool.isEnabled = true
        tool.transform = .identity
        let box = tool.visualBounds(relativeTo: tool)
        let right = camera.orientation.act([1, 0, 0]), up = camera.orientation.act([0, 1, 0]), back = camera.orientation.act([0, 0, 1])
        let along = simd_normalize(right * 0.72 + up * 0.70)
        var q: simd_quatf
        if kind == .chopsticks || kind == .feather {
            q = simd_quatf(simd_float3x3(simd_cross(along, back), along, back))
        } else {
            q = simd_quatf(simd_float3x3(along, back, simd_cross(along, back)))
            // 俯看着略偏一点，看得出厚薄和弯度。
            q = simd_quatf(angle: kind == .shovel ? 0.12 : 0.45, axis: right) * q
        }
        let scale = 0.215 / max(box.extents.x, box.extents.y)
        // 干活的那一头放在画面中间，柄尾伸出去一点没关系。香箸看的是箸头。
        let atFarEnd = kind == .chopsticks || kit.tamper.isFan && kind == .tamper
        var focus = box.center
        let shift = max(box.extents.x, box.extents.y) * (atFarEnd ? 0.20 : -0.20)
        if box.extents.x > box.extents.y { focus.x += shift } else { focus.y += shift }
        let target = camera.position - back * 0.5 + up * 0.03
        tool.scale = SIMD3(repeating: scale)
        tool.orientation = q
        tool.position = target - q.act(focus * scale)
        heap.isEnabled = false
    }
    #endif

    private static func setGlow(on entity: Entity, intensity: Float, radius: Float) {
        var light = PointLightComponent(color: UIColor(red: 1, green: 0.46, blue: 0.15, alpha: 1), intensity: intensity)
        light.attenuationRadius = radius
        entity.components.set(light)
    }

    /// 杆身朝向 `lean`（从尖端指向手）的姿势，工具的杆沿 +y。
    private static func held(lean: SIMD3<Float>) -> simd_quatf {
        let up = simd_normalize(lean)
        let across = simd_normalize(SIMD3<Float>(1, 0, -0.28) - up * simd_dot([1, 0, -0.28], up))
        return simd_quatf(simd_float3x3(across, up, simd_cross(across, up)))
    }

    /// 手里的工具该在哪儿、怎么拿。
    private func held(_ kind: Kind, state: SceneState, table: RitualTable, eye: SIMD3<Float>) -> Transform {
        let hand = table.hand
        let p = SIMD3<Float>(hand.point.x, 0, hand.point.y)
        // 走得快时，杆身会落在后面一点。
        let drag = SIMD3(hand.heading.x, 0, hand.heading.y) * -min(hand.speed * 0.9, 0.22)
        let lift: Float = hand.isDown ? 0 : 1

        switch kind {
        case .chopsticks:
            // 拨灰时箸尖一挑一挑的。
            let flick = hand.isDown ? abs(sin(clock * 9)) * min(hand.speed * 12, 1) * 0.0016 : 0
            return Transform(rotation: Self.held(lean: SIMD3(0.42, 0.74, 0.52) - drag), translation: p + [0, 0.0012 + flick + 0.024 * lift, 0])

        case .tamper:
            // 手停在原处，炉子在底下转；架在灰上：灰还松就高一点，压实了就贴到底。
            let angle = table.bladeAngle, axis = SIMD3(cos(angle), 0, sin(angle))
            let isDown = table.isToolDown
            let ride = isDown ? table.ashUnderBlade : 0.024
            let bob = isDown ? sin(clock * 21) * table.effort * 0.0004 : sin(clock * 1.7) * 0.0006
            return Transform(rotation: simd_quatf(angle: -angle, axis: [0, 1, 0]), translation: axis * table.pressing.reach + [0, 0.0006 + ride + bob, 0])

        case .feather:
            // 搭在炉沿上不动，等炉沿自己转过来；盘子一转，羽尖就被带着往后弯。
            let a = RitualTable.featherAngle, out = SIMD3<Float>(cos(a), 0, sin(a)), along = SIMD3<Float>(-sin(a), 0, cos(a))
            let isDown = table.isToolDown
            let bend = along * table.turntable.speed * (isDown ? 0.035 : 0)
            let up = simd_normalize(SIMD3<Float>(0.62, 0.66, 0.10) + bend)
            // 羽面始终朝着镜头，才看得出是一片羽毛。
            var face = simd_normalize(eye - out * 0.1)
            face = simd_normalize(face - up * simd_dot(face, up))
            let q = simd_quatf(simd_float3x3(simd_cross(up, face), up, face))
            let tremble = isDown ? sin(clock * 24) * table.effort * 0.0008 : sin(clock * 1.5) * 0.001
            return Transform(rotation: q, translation: out * 0.0995 + [0, (isDown ? 0.009 : 0.032) + tremble, 0])

        case .spoon:
            guard hand.isDown else {
                // 抬手：回香盒再舀一勺。
                let q = simd_quatf(angle: -0.95, axis: [0, 1, 0])
                return Transform(rotation: q, translation: Place.box + [0.004, 0.022, 0.006])
            }
            let hasPowder = table.spoonful > 0
            // 手腕轻轻抖，一秒不到两下；再快就像机器在震。
            let shake = hasPowder ? sin(clock * 11) * (0.05 + 0.05 * min(hand.speed * 12, 1)) : 0
            let roll = hasPowder ? 0.50 + shake : 0
            let q = simd_quatf(angle: -0.80, axis: [0, 1, 0]) * simd_quatf(angle: roll, axis: [1, 0, 0])
            return Transform(rotation: q, translation: p + [0, MoldModel.borderHeight + 0.0065, 0])

        case .shovel:
            if state.step == .tapMold {
                // 倒过来，用柄尾敲模具。
                let grip = simd_normalize(SIMD3<Float>(0.52, 0.66, 0.55))
                let q = simd_quatf(from: simd_normalize(-ToolKit.shovelEnd), to: grip)
                // 刚敲下去那一刻贴着模具，随后弹起来。
                let height = 0.014 * min(sinceTap / 0.22, 1)
                return Transform(rotation: q, translation: p + [0, MoldModel.borderHeight + 0.0025 + height, 0] - q.act(ToolKit.shovelEnd))
            }
            // 铲口始终和推的方向垂直，柄在两边里挑顺手的一边。
            if hand.isDown {
                var facing = hand.heading
                if simd_dot(facing, shovelFacing) < 0 { facing = -facing }
                shovelFacing = simd_normalize(simd_mix(shovelFacing, facing, SIMD2(repeating: 0.25)))
                let pull = min(max(simd_dot(hand.heading, shovelFacing), 0), 1)
                shovelPitch += (0.12 + 0.80 * pull - shovelPitch) * 0.2
            }
            let q = simd_quatf(angle: -atan2(shovelFacing.y, shovelFacing.x), axis: [0, 1, 0]) * simd_quatf(angle: shovelPitch, axis: [0, 0, 1])
            return Transform(rotation: q, translation: p + [0, MoldModel.thickness + 0.0003 + 0.020 * lift, 0])

        case .stick:
            let sway = SIMD3<Float>(sin(clock * 1.3) * 0.0003, 0, cos(clock * 1.7) * 0.0003)
            return Transform(rotation: Self.held(lean: SIMD3(0.46, 0.62, 0.58) - drag * 0.5), translation: p + sway + [0, 0.0046 + 0.020 * lift, 0])
        }
    }
}
