import FocusEngine
import IncenseGeometry
import RealityKit
import SwiftUI
import UIKit

/// 收藏柜里的小展台：一次摆一件收藏品，用的就是桌上那个模型，可以转着看。
@MainActor
final class ItemStage {
    let root = Entity()
    let camera = PerspectiveCamera()

    /// 外层定姿势和大小，里层绕自己的轴转。
    private let pose = Entity()
    private let spinner = Entity()
    private let ibl = Entity()
    private var assets: SceneAssets?
    /// 做一件要一会儿，同一类里来回看时不重做。
    private var built: [String: Entity] = [:]
    private var shown: (item: CollectionItem, loadout: Loadout)?
    private var axis = SIMD3<Float>(0, 1, 0)
    private var angle: Float = 0
    /// 刚摆上来时还差多少角度没转到位。
    private var settling: Float = 0
    var reducesMotion = false
    /// 画面有变化、需要重画时调用。
    var onChange: () -> Void = {}
    /// 还在自己动，要接着画下一帧。
    var isSettling: Bool { settling != 0 }

    /// 展台的宽高比。
    var aspect: Float = 1.6 { didSet { if aspect != oldValue { fit() } } }

    private static let distance: Float = 1
    private static let fieldOfView: Float = 24

    init() {
        camera.camera.fieldOfViewOrientation = .vertical
        camera.camera.fieldOfViewInDegrees = Self.fieldOfView
        camera.camera.near = 0.05
        camera.position = [0, 0, Self.distance]
        pose.addChild(spinner)
        root.addChild(pose)
    }

    func setUp(_ assets: SceneAssets) {
        guard self.assets == nil else { return }
        self.assets = assets
        if let environment = assets.environment {
            ibl.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: 0.3))
        }
        root.addChild(ibl)
        let lamp = Entity()
        var light = SpotLightComponent(
            color: UIColor(red: 1, green: 0.90, blue: 0.78, alpha: 1),
            intensity: 6200, innerAngleInDegrees: 16, outerAngleInDegrees: 40, attenuationRadius: 4
        )
        light.attenuationFalloffExponent = 2
        lamp.components.set(light)
        lamp.components.set(SpotLightComponent.Shadow())
        lamp.look(at: .zero, from: [-0.55, 0.75, 0.62], relativeTo: nil)
        root.addChild(lamp)
        if let shown { place(shown.item, shown.loadout) }
    }

    /// 摆上一件。香粉要配着现在用的炉和篆模看，所以也要知道装备。
    func show(_ item: CollectionItem, loadout: Loadout) {
        if let shown, shown.item == item, item.category != .incense || shown.loadout == loadout { return }
        if shown?.item.category != item.category || item.category == .incense { built = [:] }
        shown = (item, loadout)
        angle = 0
        settling = reducesMotion ? 0 : -0.5
        place(item, loadout)
    }

    /// 手指横着拖了多远（屏幕点数）。
    func turn(by points: CGFloat) {
        angle += Float(points) * 0.011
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
        spinner.orientation = simd_quatf(angle: angle + settling, axis: axis)
        onChange()
    }

    private func place(_ item: CollectionItem, _ loadout: Loadout) {
        guard let assets else { return }
        let model = built[item.id] ?? Self.make(item, loadout, assets)
        built[item.id] = model
        for old in Array(spinner.children) { old.removeFromParent() }
        spinner.addChild(model)
        Studio.receiveEnvironment(model, from: ibl)
        fit()
    }

    // MARK: - 做模型

    private static func make(_ item: CollectionItem, _ loadout: Loadout, _ assets: SceneAssets) -> Entity {
        let look = SceneLook({ var l = loadout; l.equip(item); return l }())
        let model = Entity()
        switch item.category {
        case .mold:
            model.addChild(MoldModel.make(look.mold, path: look.mold.path, assets: assets).mold)
            // 底下垫一层灰，镂空的图案才显得出来。
            model.addChild(ash(assets, radius: look.mold.diameter / 2 - 0.001))
        case .censer:
            model.addChild(CenserModels.make(look.censer, assets: assets))
            model.addChild(ash(assets))
        case .incense:
            model.addChild(CenserModels.make(look.censer, assets: assets))
            model.addChild(ash(assets))
            let t = look.powder.tint
            let tint = UIColor(red: CGFloat(t.r), green: CGFloat(t.g), blue: CGFloat(t.b), alpha: 1)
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
        return ModelEntity(mesh: mesh, materials: [assets.dust("ash")])
    }

    // MARK: - 摆姿势

    /// 炉、盘、模具绕竖轴转，镜头从上方看；工具斜着拿，绕着柄转。
    private func fit() {
        guard let item = shown?.item, let model = spinner.children.first else { return }
        spinner.orientation = simd_quatf()
        pose.transform = .identity
        model.position = .zero
        let box = model.visualBounds(relativeTo: spinner)
        let height = 2 * Self.distance * tan(Self.fieldOfView / 2 * .pi / 180), width = height * aspect

        let slope: Float = 0.62
        let along = SIMD3<Float>(cos(slope), sin(slope), 0), back = SIMD3<Float>(0, 0, 1)
        var center = box.center
        let turn: simd_quatf
        var scale: Float
        switch item.category {
        case .mold, .censer, .incense, .turntable:
            axis = [0, 1, 0]
            let elevation: Float = switch item.category {
            case .mold: 64
            case .incense: 58
            case .turntable: 40
            default: 27
            }
            let e = elevation * .pi / 180
            turn = simd_quatf(angle: e, axis: [1, 0, 0])
            // 转起来也不能出画，所以宽度按转一圈扫过的圆算。
            var across = max(box.extents.x, box.extents.z), tall = box.extents.y
            if item.category == .incense {
                // 看的是香粉，炉子只露出口沿。
                (across, tall, center) = (AshBed.radius * 2.05, 0, .zero)
            }
            scale = min(0.92 * width / across, 0.84 * height / (across * sin(e) + tall * cos(e)))
        case .chopsticks, .feather, .tamper, .spoon, .shovel:
            let isUpright = item.category == .chopsticks || item.category == .feather
            axis = isUpright ? [0, 1, 0] : [1, 0, 0]
            let long = isUpright ? box.extents.y : box.extents.x
            if isUpright {
                turn = simd_quatf(simd_float3x3(simd_cross(along, back), along, back))
            } else {
                // 略偏一点，看得出厚薄和弯度。
                turn = simd_quatf(angle: 0.35, axis: [1, 0, 0]) * simd_quatf(simd_float3x3(along, back, simd_cross(along, back)))
            }
            // 干活的那一头放在中间，柄尾伸出去一点没关系。香箸看的是箸头，扇面一类的灰押头在另一边。
            let isFan = Appearance.style(item).map { (style: TamperStyle) in style.isFan } ?? false
            let shift = long * (item.category == .chopsticks || item.category == .tamper && isFan ? 0.17 : -0.17)
            if isUpright { center.y += shift } else { center.x += shift }
            scale = 1.15 * height / (long * sin(slope))
        }
        // 绕着转的轴要穿过画面正中。
        model.position = -center
        pose.orientation = turn
        pose.scale = SIMD3(repeating: scale)
        orient()
    }
}

/// 展台的画面。横着拖动可以转。
struct ItemStageView: View {
    var item: CollectionItem
    var loadout: Loadout
    let scene: IncenseScene

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = ItemStage()
    @State private var isReady = false
    @State private var lastX: CGFloat?

    var body: some View {
        StageCanvas(stage: stage, item: item, loadout: loadout, reducesMotion: reduceMotion)
            .task {
                stage.setUp(await scene.loadAssets())
                withAnimation(.easeOut(duration: 0.3)) { isReady = true }
            }
            .opacity(isReady ? 1 : 0)
            .overlay { if !isReady { ProgressView() } }
            .background {
                RadialGradient(
                    colors: [Color(red: 0.27, green: 0.19, blue: 0.14), Color(red: 0.09, green: 0.065, blue: 0.05)],
                    center: .center, startRadius: 0, endRadius: 260
                )
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        stage.turn(by: value.translation.width - (lastX ?? value.translation.width))
                        lastX = value.translation.width
                    }
                    .onEnded { _ in lastX = nil }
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

    func makeUIView(context: Context) -> StageRenderView { StageRenderView(stage: stage) }

    func updateUIView(_ view: StageRenderView, context: Context) {
        stage.reducesMotion = reducesMotion
        stage.show(item, loadout: loadout)
    }
}

/// 自己用 RealityRenderer 把展台画到一层上，画面不变就不画。
///
/// 不用 RealityView：桌面已经占了一个，两个同时在时，后开的那个画面不刷新。
/// 先把桌面撤掉也不可靠，系统有时会留着它继续画。
final class StageRenderView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private let stage: ItemStage
    private let renderer: RealityRenderer?
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval?
    /// 停下来之后再多画几帧：新模型的贴图要晚一两帧才到显卡上。
    private var framesLeft = 0

    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    init(stage: ItemStage) {
        self.stage = stage
        renderer = try? RealityRenderer()
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        metalLayer.device = MTLCreateSystemDefaultDevice()
        metalLayer.pixelFormat = .bgra8Unorm_srgb
        metalLayer.isOpaque = false
        renderer?.entities.append(contentsOf: [stage.root, stage.camera])
        renderer?.activeCamera = stage.camera
        // 底是透明的，露出后面那层暖光。
        renderer?.cameraSettings.colorBackground = .color(CGColor(red: 0, green: 0, blue: 0, alpha: 0))
        renderer?.cameraSettings.antialiasing = .multisample4X
        stage.onChange = { [weak self] in self?.setNeedsFrames() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = traitCollection.displayScale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard size.width > 0, size.height > 0, size != metalLayer.drawableSize else { return }
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = size
        stage.aspect = Float(size.width / size.height)
        setNeedsFrames()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // CADisplayLink 会抓住这个视图不放，离开屏幕时一定要停掉。
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        link = CADisplayLink(target: self, selector: #selector(draw(link:)))
        link?.add(to: .main, forMode: .common)
        setNeedsFrames()
    }

    private func setNeedsFrames() {
        framesLeft = 12
        link?.isPaused = false
    }

    @objc private func draw(link: CADisplayLink) {
        let dt = lastTime.map { link.timestamp - $0 } ?? link.duration
        lastTime = link.timestamp
        stage.step(Float(dt))
        render(dt)
        framesLeft -= 1
        if framesLeft <= 0, !stage.isSettling {
            link.isPaused = true
            lastTime = nil
        }
    }

    private func render(_ dt: TimeInterval) {
        guard let renderer, metalLayer.drawableSize.width > 0, let drawable = metalLayer.nextDrawable() else { return }
        nonisolated(unsafe) let frame = drawable
        do {
            let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: drawable.texture))
            try renderer.updateAndRender(deltaTime: dt, cameraOutput: output, onComplete: { _ in frame.present() })
        } catch {
            assertionFailure("展台画不出来：\(error)")
        }
    }
}
