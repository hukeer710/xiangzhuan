import FocusEngine
import IncenseGeometry
import RealityKit
import SwiftUI
import UIKit

/// 收藏柜里的小展台：一次摆一件收藏品，用的就是桌上那个模型，可以转着看。
@MainActor
final class ItemStage: RenderedStage {
    let root = Entity()
    let camera = PerspectiveCamera()

    /// 外层定姿势和大小，里层绕自己的轴转。
    private let pose = Entity()
    private let spinner = Entity()
    private let ibl = Entity()
    /// 照金属用的，见 `BlenderTrial.bright`。
    private let shine = Entity()
    private let lamp = Entity()
    private var desk = Entity()
    private var assets: SceneAssets?
    /// 做一件要一会儿，同一类里来回看时不重做。
    private var built: [String: Entity] = [:]
    private var shown: (item: CollectionItem, loadout: Loadout)?
    private var angle: Float = 0
    /// 翻过来多少。
    private var tip: Float = 0
    /// 怎么翻：平放的一块对着人翻，长工具绕着柄翻，炉和盘不翻。
    private enum Flip { case none, over, along }
    private var flip = Flip.none
    /// 一半的长宽高，翻的时候要抬起来多少按它算。
    private var half = SIMD3<Float>()
    /// 刚摆上来时还差多少角度没转到位。
    private var settling: Float = 0
    /// 换了一件，还没摆上来。
    private var isNew = false
    var reducesMotion = false
    /// 画面有变化、需要重画时调用。
    var onChange: () -> Void = {}
    /// 转到位就不用再画了。
    var pace: RenderPace { settling != 0 ? .lively : .still }

    private var aspect: Float = 0.46 { didSet { if aspect != oldValue { fit() } } }
    func resized(aspect: Float) { self.aspect = aspect }
    /// 画面里没被文字挡住的那一段。
    var clear: ClosedRange<CGFloat> = 0.12...0.55 { didSet { if clear != oldValue { fit() } } }

    init() {
        camera.camera.fieldOfViewOrientation = .vertical
        camera.camera.fieldOfViewInDegrees = 22
        camera.camera.near = 0.05
        pose.addChild(spinner)
        root.addChild(pose)
    }

    func setUp(_ assets: SceneAssets) {
        guard self.assets == nil else { return }
        self.assets = assets
        if let environment = assets.environment {
            var around = ImageBasedLightComponent(source: .single(environment), intensityExponent: 0.3)
            around.inheritsRotation = true
            ibl.components.set(around)
        }
        root.addChild(ibl)
        if let trial = assets.trial {
            var around = ImageBasedLightComponent(source: .single(trial.bright), intensityExponent: 0.2)
            around.inheritsRotation = true
            shine.components.set(around)
            ibl.addChild(shine)
        }
        var light = SpotLightComponent(
            color: UIColor(red: 1, green: 0.90, blue: 0.78, alpha: 1),
            intensity: 6200, innerAngleInDegrees: 16, outerAngleInDegrees: 40, attenuationRadius: 4
        )
        light.attenuationFalloffExponent = 2
        lamp.components.set(light)
        lamp.components.set(SpotLightComponent.Shadow())
        root.addChild(lamp)
        desk = Studio.tabletop(assets)
        root.addChild(desk)
        // 桌面的反光不跟着镜头转。
        if let environment = assets.environment {
            desk.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: 0.3))
        }
        Studio.receiveEnvironment(desk, from: desk)
        if let shown { place(shown.item, shown.loadout) }
    }

    /// 摆上一件。香粉要配着现在用的炉和篆模看，所以也要知道装备。
    func show(_ item: CollectionItem, loadout: Loadout) {
        if let shown, shown.item == item, item.category != .incense || shown.loadout == loadout { return }
        if shown?.item.category != item.category || item.category == .incense { built = [:] }
        shown = (item, loadout)
        isNew = true
        place(item, loadout)
    }

    /// 手指拖了多远（屏幕点数）：横着转，竖着翻。
    func turn(by move: CGSize) {
        angle += Float(move.width) * 0.011
        if flip != .none { tip += Float(move.height) * 0.011 }
        orient()
    }

    /// 每帧调用：新摆上的那件缓缓转到正面。
    func step(_ dt: Float) {
        guard settling != 0 else { return }
        settling *= exp(-min(dt, 0.1) * 6)
        if abs(settling) < 0.002 { settling = 0 }
        orient()
    }

    private func orient() {
        let turn = simd_quatf(angle: base + angle + settling, axis: [0, 1, 0]), over = simd_quatf(angle: tip, axis: [1, 0, 0])
        let pose = flip == .over ? over * turn : turn * over
        spinner.orientation = pose
        // 翻的时候要拿起来，最低的一点刚好挨着桌面。镜头跟着它走，所以动的是桌子，东西一直在画面正中。
        let up = pose.inverse.act([0, 1, 0])
        let reach = flip == .along ? simd_dot(abs(up), half) : abs(up.y) * half.y + simd_length(SIMD2(up.x, up.z)) * half.x
        spinner.position.y = half.y
        desk.position.y = (half.y - reach) * self.pose.scale.y
        onChange()
    }

    /// 彩香的贴图试着画过了；没画成也照样摆上来。
    private var triedPaints: Set<PowderStyle> = []

    private func place(_ item: CollectionItem, _ loadout: Loadout) {
        guard let assets else { return }
        // 篆模先在后台算好再摆上来，期间留着上一件。
        if item.category == .mold, case let mold = Appearance.mold(item), !MoldModel.isReady(mold) {
            Task {
                await MoldModel.prepare(mold)
                if let shown, shown.item == item { place(item, shown.loadout) }
            }
            return
        }
        if let trial = assets.trial, item.category == .censer || item.category == .incense {
            var worn = loadout
            worn.equip(item)
            let look = SceneLook(worn)
            if !trial.isReady(look.censer) || !trial.isReady(look.powder) && !triedPaints.contains(look.powder) {
                Task {
                    await trial.prepare(look.censer)
                    await trial.prepare(look.powder)
                    triedPaints.insert(look.powder)
                    if let shown, shown.item == item { place(item, shown.loadout) }
                }
                return
            }
        }
        if let kit = assets.trial?.kit, case let ids = BlenderKit.ids(item), !kit.isReady(ids) {
            Task {
                await kit.prepare(ids)
                if let shown, shown.item == item { place(item, shown.loadout) }
            }
            return
        }
        let model = built[item.id] ?? Self.make(item, loadout, assets)
        built[item.id] = model
        for old in Array(spinner.children) { old.removeFromParent() }
        spinner.addChild(model)
        Studio.receiveEnvironment(model, from: ibl)
        if assets.trial != nil { BlenderKit.receiveEnvironment(model, from: shine) }
        // 真的摆上来了才开始转：东西要是还在准备，转的就是上一件。
        if isNew { (isNew, angle, tip, settling) = (false, 0, 0, reducesMotion ? 0 : -0.5) }
        fit()
    }

    // MARK: - 做模型

    private static func make(_ item: CollectionItem, _ loadout: Loadout, _ assets: SceneAssets) -> Entity {
        let look = SceneLook({ var l = loadout; l.equip(item); return l }())
        let model = Entity()
        switch item.category {
        case .mold:
            model.addChild(MoldModel.make(look.mold, assets: assets).mold)
        case .censer:
            model.addChild(CenserModels.make(look.censer, assets: assets))
            model.addChild(ash(assets))
        case .incense:
            model.addChild(CenserModels.make(look.censer, assets: assets))
            model.addChild(ash(assets))
            let tint = look.powder.tint.uiColor
            if let trial = assets.trial {
                let shape = RidgeMesh.Shape(width: look.mold.strokeWidth, height: 0.0025, roughness: 1, crumbs: 0.34, seed: 1, isFine: true)
                model.addChild(IncenseStrip(path: look.mold.path, shape: shape, step: 0.0004, material: trial.ridge(look.powder),
                                            skirts: [trial.shadeSkirt(), trial.dustSkirt(tint, opacity: look.powder.isPainted ? 0.5 : 1)],
                                            spread: trial[look.powder] != nil ? FestivePaint.half : nil).entity)
                break
            }
            let shape = RidgeMesh.Shape(width: look.mold.strokeWidth, height: 0.0029, roughness: 1, crumbs: 0.34, seed: 1)
            if let mesh = RidgeMesh(path: look.mold.path, shape: shape).surface.resource(name: "powder") {
                model.addChild(ModelEntity(mesh: mesh, materials: [assets.dust("powder", tint: tint)]))
            }
        case .turntable:
            let made = TurntableModel.make(look.tools.turntable, assets: assets)
            model.addChild(made.plate)
            model.addChild(made.base)
        case .chopsticks: model.addChild(ToolKit.chopsticks(look.tools.chopsticks, assets: assets))
        case .tamper: model.addChild(TamperModel.make(look.tools.tamper, assets: assets))
        case .feather: model.addChild(ToolKit.feather(look.tools.feather, assets: assets))
        case .shovel: model.addChild(ToolKit.shovel(look.tools.shovel, assets: assets))
        case .spoon:
            let made = ToolKit.spoon(look.tools.spoon, assets: assets)
            made.heap.isEnabled = false
            model.addChild(made.tool)
        }
        return model
    }

    private static func ash(_ assets: SceneAssets, radius: Float = AshBed.radius) -> Entity {
        let flat = SurfaceMesh.disc(radius: radius, rings: 48, segments: 160) { radius < AshBed.radius ? 0 : AshBed.creep($0) }
        guard let mesh = flat.resource(name: "ash") else { return Entity() }
        return ModelEntity(mesh: mesh, materials: [assets.trial?.ash ?? assets.dust("ash")])
    }

    // MARK: - 摆姿势

    /// 东西平放在桌上，绕竖轴转；镜头从上方看。长工具斜着放，干活的那一头在中间。
    private func fit() {
        guard let item = shown?.item, let model = spinner.children.first else { return }
        spinner.transform = .identity
        pose.transform = .identity
        model.transform = .identity
        // 放大到差不多一样大，影子才不会糊。
        let size: Float = 0.34
        let degrees: Float
        var points: [SIMD3<Float>]
        let rest: Float = 0.0004
        base = 0
        switch item.category {
        case .mold, .censer, .incense, .turntable:
            degrees = switch item.category {
            case .mold: 64
            case .incense: 58
            case .turntable: 40
            default: 34
            }
            let box = model.visualBounds(relativeTo: spinner)
            (flip, half) = (item.category == .mold ? .over : .none, box.extents / 2)
            // 看香粉时炉子可以出画一点，粉才够大。
            let across = item.category == .incense ? AshBed.radius * 1.9 : max(box.extents.x, box.extents.z)
            let scale = size / across
            pose.scale = SIMD3(repeating: scale)
            model.position = -box.center
            points = switch item.category {
            case .incense: Studio.rim(size / 2, -box.min.y * scale)
            // 篆模的钮在正中，不影响外圈。
            case .mold: Studio.rim(size / 2, 0.01)
            default: Studio.rim(size / 2, box.extents.y * scale) + Studio.rim(size / 2 * 0.72, 0)
            }
        case .chopsticks, .feather, .tamper, .spoon, .shovel:
            degrees = 56
            // 有的沿 y 做，有的沿 x 做，都放倒成沿 x。
            let isUpright = item.category == .chopsticks || item.category == .feather
            if isUpright { model.orientation = simd_quatf(simd_float3x3([0, 0, 1], [1, 0, 0], [0, 1, 0])) }
            let box = model.visualBounds(relativeTo: spinner)
            (flip, half) = (.along, box.extents / 2)
            let scale = 0.56 / box.extents.x
            pose.scale = SIMD3(repeating: scale)
            model.position = -box.center
            base = 1.0
            let turn = simd_quatf(angle: base, axis: [0, 1, 0]), h = box.extents * scale / 2
            // 柄是翘起来的，高处离镜头近，也要算进去。
            points = [-h.x, h.x].flatMap { x in [-h.z, h.z].flatMap { z in [0, 2 * h.y].map { turn.act([x, $0, z]) } } }
        }
        // 灯和四周的反光都跟着镜头走：不管从多高看，金属上的光都落在同样的地方。
        let tilt = simd_quatf(angle: -degrees * .pi / 180, axis: [1, 0, 0])
        ibl.orientation = tilt
        lamp.look(at: [0, 0.02, 0], from: tilt.act([-0.55, 0.75, 0.62]), relativeTo: nil)
        Studio.aim(camera, elevation: degrees * .pi / 180, points: points, clear: clear, aspect: aspect)
        pose.position = [0, rest, 0]
        orient()
    }
    /// 平时摆成什么角度。
    private var base: Float = 0
}

/// 展台的画面。横着拖动可以转，竖着拖动可以翻过来。
struct ItemStageView: View {
    var item: CollectionItem
    var loadout: Loadout
    var clear: ClosedRange<CGFloat>
    let scene: IncenseScene

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = ItemStage()
    @State private var isReady = false
    @State private var last: CGSize?

    var body: some View {
        StageCanvas(stage: stage, item: item, loadout: loadout, reducesMotion: reduceMotion, clear: clear)
            .task {
                // 篆模先算好，桌子和它一起亮出来。
                if item.category == .mold { await MoldModel.prepare(Appearance.mold(item)) }
                stage.setUp(await scene.loadAssets())
                withAnimation(.easeOut(duration: 0.3)) { isReady = true }
            }
            .opacity(isReady ? 1 : 0)
            .overlay { if !isReady { StageLoading(clear: clear) } }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        let now = value.translation, last = last ?? now
                        stage.turn(by: CGSize(width: now.width - last.width, height: now.height - last.height))
                        self.last = now
                    }
                    .onEnded { _ in last = nil }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(item.name)的样子")
            .accessibilityAddTraits(.isImage)
    }
}

private struct StageCanvas: UIViewRepresentable {
    let stage: ItemStage
    var item: CollectionItem
    var loadout: Loadout
    var reducesMotion: Bool
    var clear: ClosedRange<CGFloat>

    func makeUIView(context: Context) -> RenderView { RenderView(stage: stage, isOpaque: true) }

    func updateUIView(_ view: RenderView, context: Context) {
        stage.reducesMotion = reducesMotion
        stage.clear = clear
        stage.show(item, loadout: loadout)
    }
}
