import FocusEngine
import IncenseGeometry
import RealityKit
import UIKit

/// 场景要显示成什么样。由界面层根据专注状态和打香篆进度算出来。
///
/// 灰、粉、手的细节不在这里，场景每帧直接去看 `RitualTable`。
struct SceneState: Equatable {
    /// 正在做打香篆的哪一步；nil = 不在打香篆。
    var step: Ritual.Step?
    var stepProgress: Float = 0
    /// 灰面平整，不用画松灰（燃烧时、烧完后）。
    var isAshSmooth = true
    var showsIncense = true
    var burnProgress: Double = 0
    var isBurning = false
    /// 起篆时提得多急，0...1。急了，香粉的边会松散一些。
    var haste: Float = 0
    var shot = Shot.rest
    /// 炉、香粉、模具、工具的样子。
    var look = SceneLook(Loadout())
}

extension SceneState {
    /// 打香篆做到某一步时的样子。
    /// - Parameter oldSeal: 灰面上还留着上一炉的香篆时，它烧到了几成；没有就是 nil。
    static func ritual(_ step: Ritual.Step, progress: Double, oldSeal: Double?, look: SceneLook) -> SceneState {
        var state = SceneState(step: step, stepProgress: Float(progress), shot: .work, look: look)
        switch step {
        case .loosenAsh:
            state.isAshSmooth = false
            state.showsIncense = oldSeal != nil
            state.burnProgress = oldSeal ?? 0
        case .pressAsh, .sweepRim:
            state.isAshSmooth = false
            state.showsIncense = false
        case .placeMold, .pourPowder, .levelPowder:
            state.showsIncense = false
        case .tapMold, .liftMold, .lightIncense, .ready:
            break
        }
        return state
    }
}

/// 3D 场景：书案上的一只香炉，和里面正在发生的事。
///
/// 贴图加载完（`load()`）之前就可以调用 `apply(_:)`，状态会先记下来，加载完再显示。
@MainActor
final class IncenseScene: RenderedStage {
    /// 案上的灰、粉和手。由外面传进来，和 `FocusModel` 用的是同一份。
    let table: RitualTable
    let root = Entity()
    let camera = PerspectiveCamera()

    /// 跟着转盘转的部分：盘面、炉、灰、香、模具。灯、桌子和手里的工具不动。
    private let dish = Entity()
    /// 盘面和底下不转的盘座。
    private var plate = Entity(), plateBase = Entity()
    private let ibl = Entity()
    /// 试验用：灯照原样亮的环境，只给金属照。
    private let sharp = Entity()
    /// 试验用：桌面反光，三个镜头各一层。
    private var gloss: [ModelEntity] = []
    /// 炉子压在桌面上的暗影，和没烘过图时用的那一张。
    private var contact: ModelEntity?
    private var plainContact: ModelComponent?
    private var glossElevation: Float = -1
    private var assets: SceneAssets?
    private var loading: Task<SceneAssets, Never>?
    private var state = SceneState()
    /// 界面要的样子。等到下一帧开头才换上，不在画到一半时动场景。
    private var wanted = SceneState()
    /// 正在后台算哪块篆模。
    private var preparing: SealPattern?
    private var look: SceneLook?
    private var shot: Shot?

    private var censer = Entity()
    /// 换上了美术做的模型（replaceCenser）后，不再跟着收藏换炉。
    private var hasCustomCenser = false
    private var mold = Entity()
    /// 模具中间的提柄。填粉、刮平时旋下来，免得挡着。
    private var moldGrip = Entity()
    /// 提柄：0 = 装着，1 = 拿开了。
    private var gripLevel: Float = 0
    /// 模具现在的高度比例：0 = 压在灰上，1 = 悬着，再高就淡出。跟着目标走，但走不快，像真的有分量。
    private var moldLevel: Float?
    private var moldOpacity: Float = 1
    private let bench = Workbench()
    /// 没压平的香灰，盖在平整的灰面上；压实的地方沉下去，露出底下的平灰。
    private var looseAsh: FieldMesh?
    /// 撒在模具上、还没起篆的香粉。
    private var spilled: FieldMesh?
    private var crumbs: RimCrumbs?
    /// 画面对应的是第几炉。
    private var generation = -1

    private var path = SealPattern.lian.path
    /// 香粉、烧完的灰各是一整条，用显示范围控制露出哪一段；火线附近一小段单独生成。
    private var powder: IncenseStrip?
    private var burnt: IncenseStrip?
    private let zone = ModelEntity()
    private let incense = Entity()

    /// 火点。点光源挂在这里。
    private let ember = Entity()
    /// 烟、光晕、火星：香烧着时只有它们在动，单独画一层。
    private let air = Haze()
    var haze: Haze? { air }
    /// 除了烟和火光，别的有没有变。
    private var isChanged = true
    func takeChange() -> Bool {
        defer { isChanged = false }
        return isChanged
    }

    /// 画面上的燃烧进度，每帧向实际进度靠拢，火线就不会一秒跳一下。
    private var shownProgress: Float = 0
    /// 上次生成火线那一段时的样子，变化太小就不重做。
    private var built: (progress: Float, burning: Bool)?
    private var seenTaps = 0
    private var sinceTap: Float = 10
    /// 上次有变化以后过了多久。镜头、工具要一两秒才停稳。
    private var sinceChange: Float = 0
    /// 画面有变化、需要重画时调用。
    var onChange: () -> Void = {}

    /// 只有打香篆、转盘子、换东西时才要画得快；香静静烧着时只画烟，不动时不画，手机才不会发热。
    var pace: RenderPace {
        if sinceChange < 3 || table.hand.isDown || table.turntable.isGliding { return .lively }
        // 打香篆时手停下来，只有工具轻轻地浮着。点香那一步线香在冒烟，烟要画得匀。
        if let step = wanted.step { return step == .lightIncense || air.isVisible ? .lively : .resting }
        if wanted.isBurning || air.isVisible { return .calm }
        return .still
    }

    func resized(aspect: Float) {}

    /// 手碰到了，或者样子变了。
    func wake() {
        sinceChange = 0
        isChanged = true
        onChange()
    }

    private enum Size {
        /// 火线过渡段的长度，对应 ember 贴图的横向。
        static let zone: Float = 0.032
        /// 火线在过渡段里的位置（贴图里 0.815 处最亮）。
        static let zoneFront: Float = 0.815
        /// 模具悬空时离香灰的高度（米）。
        static let moldLift: Float = 0.055
        static let ashRadius: Float = AshBed.radius
    }

    /// 起篆后的粉脊。提得急，边就松散，脚下也多掉些粉。
    private var powderShape: RidgeMesh.Shape {
        RidgeMesh.Shape(width: state.look.mold.strokeWidth, height: BlenderTrial.isOn ? 0.0025 : 0.0029, roughness: 1 + 0.8 * state.haste, crumbs: 0.34 + 0.5 * state.haste, seed: 1, isFine: BlenderTrial.isOn)
    }
    private var ridgeStep: Float { BlenderTrial.isOn ? 0.0004 : 0.0006 }
    /// 烧完的灰：矮一点、松一点，还保持着原来的形状。
    private var burntShape: RidgeMesh.Shape {
        guard BlenderTrial.isOn else { return RidgeMesh.Shape(width: state.look.mold.strokeWidth * 0.96, height: 0.0023, roughness: 1.7, crumbs: 0.10, seed: 1) }
        return RidgeMesh.Shape(width: state.look.mold.strokeWidth * 0.97, height: 0.0021, roughness: 1.35, crumbs: 0.10, seed: 1, isFine: true, slump: 0.5)
    }

    init(table: RitualTable) {
        self.table = table
        camera.camera.fieldOfViewOrientation = .horizontal
        camera.camera.fieldOfViewInDegrees = Shot.fieldOfView
        camera.camera.near = 0.05
        camera.camera.far = 6
        camera.transform = Shot.rest.transform
        root.addChild(dish)
        dish.addChild(incense)
        root.addChild(bench.root)
    }

    // MARK: - 加载

    /// 贴图只加载一份，收藏柜的展台也用它。
    func loadAssets() async -> SceneAssets {
        let task = loading ?? Task { await SceneAssets() }
        loading = task
        return await task.value
    }

    func load() async {
        guard assets == nil else { return }
        async let mold: Void = MoldModel.prepare(wanted.look.mold)
        let assets = await loadAssets()
        await mold
        if let trial = assets.trial {
            async let kit: Void = trial.kit.prepareDesk(wanted.look.tools)
            async let powder: Void = trial.prepare(wanted.look.powder)
            await trial.prepare(wanted.look.censer)
            await kit
            await powder
        }
        guard self.assets == nil else { return }
        self.assets = assets

        if let environment = assets.environment {
            ibl.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: 0))
        }
        root.addChild(ibl)
        if let trial = assets.trial {
            root.addChild(sharp)
            ibl.components.set(ImageBasedLightComponent(source: .single(trial.soft), intensityExponent: 0.75))
        }
        let studio = Studio.build(assets: assets)
        Studio.receiveEnvironment(studio, from: ibl)
        root.addChild(studio)
        if assets.trial != nil {
            contact = studio.children.first { $0.name == "contact" } as? ModelEntity
            plainContact = contact?.model
            gloss = (0..<3).map { i in
                let layer = ModelEntity(mesh: .generatePlane(width: BlenderTrial.glossPatch, depth: BlenderTrial.glossPatch))
                layer.position.y = Studio.deskY + 0.0009 + Float(i) * 0.0001
                layer.isEnabled = false       // 还没有材质，有了再显示
                root.addChild(layer)
                return layer
            }
        }
        bench.build(assets)
        buildAsh(assets)
        buildEmber(assets)
        state = wanted
        refresh(animated: false)
        wake()
    }

    /// 等场景真的画到屏幕上。第一帧要现编着色器，比后面的慢得多；贴图还会晚一两帧到。
    func waitUntilVisible() async {
        framesDrawn = 0
        // 画不出来（比如刚打开就切走了）也不能一直等下去。
        let limit = ContinuousClock.now + .seconds(3)
        while framesDrawn < 3, .now < limit, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(16)) }
    }

    private var framesDrawn = 0
    func drewFrame() { framesDrawn += 1 }

    // MARK: - 状态

    func apply(_ new: SceneState) {
        guard new != wanted else { return }
        // 烧着时进度每秒都在变，那不算有动静。
        var same = new
        same.burnProgress = wanted.burnProgress
        if same != wanted || !new.isBurning { wake() }
        wanted = new
    }

    /// 换上的炉子要先把烘好的图加载进来，期间照原来的样子画。
    private func isCenserReady(_ style: CenserStyle) -> Bool {
        guard let trial = assets?.trial, !trial.isReady(style) else { return true }
        if preparingCenser != style {
            preparingCenser = style
            Task {
                await trial.prepare(style)
                if preparingCenser == style { preparingCenser = nil }
                wake()
            }
        }
        return false
    }
    private var preparingCenser: CenserStyle?

    /// 换上的工具也一样。
    private func isKitReady(_ tools: ToolSet) -> Bool {
        guard let kit = assets?.trial?.kit, !kit.isReady(BlenderKit.ids(tools)) else { return true }
        if preparingTools != tools {
            preparingTools = tools
            Task {
                await kit.prepareDesk(tools)
                if preparingTools == tools { preparingTools = nil }
                wake()
            }
        }
        return false
    }
    private var preparingTools: ToolSet?

    /// 彩香要先画好贴图。
    private func isPowderReady(_ powder: PowderStyle) -> Bool {
        guard let trial = assets?.trial, !trial.isReady(powder), !missingPaints.contains(powder) else { return true }
        if !isPainting {
            isPainting = true
            Task {
                await trial.prepare(powder)
                isPainting = false
                if !trial.isReady(powder) { missingPaints.insert(powder) }
                wake()
            }
        }
        return false
    }
    private var isPainting = false
    /// 没画成（少了贴图），就用一种颜色的粉，别卡在这里。
    private var missingPaints: Set<PowderStyle> = []

    private func isMoldReady(_ mold: SealPattern) -> Bool {
        if MoldModel.isReady(mold) { return true }
        if preparing != mold {
            preparing = mold
            Task {
                await MoldModel.prepare(mold)
                if preparing == mold { preparing = nil }
                wake()
            }
        }
        return false
    }

    private func refresh(animated: Bool) {
        guard let assets else { return }
        let hasteChanged = state.haste != builtHaste
        if state.look != look { applyLook(state.look, assets) } else if hasteChanged { isIncenseStale = true }
        // 灰上没有香篆时不做，挑篆模才不会卡；开始打香篆前补上。
        if isIncenseStale, state.showsIncense || state.step != nil || powder == nil { buildIncense(state.look.powder, assets) }
        if state.shot != shot {
            // 第一次直接就位，之后缓缓移过去。
            if shot == nil || !animated {
                camera.transform = state.shot.transform
            } else {
                camera.move(to: state.shot.transform, relativeTo: nil, duration: 1.6, timingFunction: .easeInOut)
            }
            shot = state.shot
        }
        looseAsh?.entity.isEnabled = !state.isAshSmooth
        let target = Float(min(max(state.burnProgress, 0), 1))
        // 差得多说明是刚打开 App 或重新开始，直接跳过去。
        if abs(target - shownProgress) > 0.03 {
            // 锁屏很久再回来，火点会挪一大截：旧的烟不跟过去，从新的位置重新升起。
            if state.isBurning { air.clear() }
            shownProgress = target
        } else if !state.isBurning {
            shownProgress = target
        }
        showIncense()
    }

    /// 模具的位置。悬着时向镜头微微倾斜，看得见镂空的纹样。
    private func moveMold(_ dt: Float) {
        let target: Float
        let speed: Float
        switch state.step {
        case .placeMold: (target, speed) = (1 - state.stepProgress, 2.4)
        case .pourPowder, .levelPowder, .tapMold: (target, speed) = (0, 2.4)
        // 起篆：手再快，模具也只能稳稳地升。
        case .liftMold: (target, speed) = (state.stepProgress, 0.9)
        case .lightIncense where moldLevel != nil: (target, speed) = (1.9, 1.5)
        default: mold.isEnabled = false; moldLevel = nil; return
        }
        let now = moldLevel ?? (state.step == .placeMold ? 1.5 : target)
        var next = now + min(max((target - now) * min(dt * 14, 1), -speed * dt), speed * dt)
        if abs(next - target) < 0.0005 { next = target }
        moldLevel = next
        if state.step == .lightIncense, next > 1.85 { mold.isEnabled = false; moldLevel = nil; return }
        mold.isEnabled = true
        let isGripOff = state.step == .pourPowder || state.step == .levelPowder
        gripLevel = min(max(gripLevel + (isGripOff ? dt : -dt) / 0.45, 0), 1)
        moldGrip.isEnabled = gripLevel < 1
        moldGrip.position.y = MoldModel.thickness + gripLevel * gripLevel * 0.05
        moldGrip.orientation = simd_quatf(angle: gripLevel * 5, axis: [0, 1, 0])
        if gripLevel > 0 { moldGrip.components.set(OpacityComponent(opacity: 1 - gripLevel)) } else { moldGrip.components.remove(OpacityComponent.self) }
        // 敲一下，轻轻一颤。
        let tremble = sinceTap < 0.25 ? sin(sinceTap * 150) * 0.00035 * exp(-sinceTap * 16) : 0
        mold.transform = Transform(rotation: simd_quatf(angle: min(next, 1.2) * 0.22, axis: [1, 0, 0]),
                                   translation: [tremble, next * Size.moldLift, next > 1 ? (next - 1) * 0.03 - next * 0.006 : -next * 0.006])
        let opacity = min(max((1.85 - next) / 0.75, 0), 1)
        if opacity != moldOpacity {
            moldOpacity = opacity
            if opacity < 1 { mold.components.set(OpacityComponent(opacity: opacity)) } else { mold.components.remove(OpacityComponent.self) }
        }
    }

    /// 把灰和粉改动过的地方写进网格。
    private func syncFields(_ dt: Float, _ assets: SceneAssets) {
        if generation != table.generation {
            generation = table.generation
            spilled?.entity.removeFromParent()
            spilled = nil
            crumbs?.reset()
        }
        if !state.isAshSmooth, let patch = table.takeAshChanges() {
            looseAsh?.update(patch) { [ash = table.ash] in ash.surface($0) }
        }
        if let powder = table.powder {
            if spilled == nil, let look {
                let outline = powder.outline
                let mesh = FieldMesh(grid: powder.grid, radius: powder.grid.half, material: assets.trial?.field(look.powder, radius: powder.grid.half) ?? assets.dust("powder", tint: look.powder.tint.uiColor, tile: [4.3, 4.3])) {
                    outline.distance($0) < -0.002
                }
                spilled = mesh
                place(mesh.entity)
                mesh.update(powder.grid.whole) { powder.surface($0) }
            }
            if let patch = table.takePowderChanges() { spilled?.update(patch) { powder.surface($0) } }
        }
        switch state.step {
        case .pourPowder, .levelPowder:
            spilled?.entity.isEnabled = true
            spilled?.entity.position.y = 0
        case .tapMold:
            // 越敲粉越沉，和槽壁分开，露出成形的粉脊。
            spilled?.entity.isEnabled = true
            spilled?.entity.position.y = -0.0010 * state.stepProgress
        default:
            spilled?.entity.isEnabled = false
        }

        // 拨灰、压灰时一点点溅到炉沿上。
        let dusted: Float = switch state.step {
        case .loosenAsh: state.stepProgress * 0.8
        case .pressAsh: 0.8 + 0.2 * state.stepProgress
        case .sweepRim: 1
        default: 0
        }
        crumbs?.step(dt, amount: dusted, rim: table.rim)
        if state.step == nil { crumbs?.entity.isEnabled = false }
    }

    // MARK: - 换装备

    private func applyLook(_ new: SceneLook, _ assets: SceneAssets) {
        let old = look
        look = new
        if old?.censer != new.censer, !hasCustomCenser {
            censer.removeFromParent()
            censer = CenserModels.make(new.censer, assets: assets)
            place(censer)
            if let trial = assets.trial {
                trial.onDesk = new.censer
                glossElevation = -1
                if let baked = trial[new.censer] {
                    sharp.components.set(ImageBasedLightComponent(source: .single(baked.environment), intensityExponent: 0))
                    Studio.receiveEnvironment(censer, from: sharp)
                    contact?.model = ModelComponent(mesh: .generatePlane(width: BlenderTrial.patch, depth: BlenderTrial.patch), materials: [baked.shade])
                } else { contact?.model = plainContact }
            }
            crumbs?.lip = CenserModels.lip(new.censer)
            bench.setWare(new.censer, assets: assets)
        }
        if old?.tools != new.tools { bench.setTools(new.tools, assets: assets) }
        if old?.tools.turntable != new.tools.turntable {
            plate.removeFromParent()
            plateBase.removeFromParent()
            (plate, plateBase) = TurntableModel.make(new.tools.turntable, assets: assets)
            place(plate)
            root.addChild(plateBase)
            Studio.receiveEnvironment(plateBase, from: ibl)
        }
        if old?.powder != new.powder || old?.tools != new.tools { bench.setPowder(new.powder, assets: assets) }
        if old?.tools != new.tools || old?.censer != new.censer || old?.powder != new.powder {
            Studio.receiveEnvironment(bench.root, from: ibl)
        }
        if old?.mold != new.mold {
            path = new.mold.path
            isIncenseStale = true
            mold.removeFromParent()
            (mold, moldGrip) = MoldModel.make(new.mold, assets: assets)
            mold.isEnabled = false
            gripLevel = 0
            place(mold)
        }
        if old?.powder != new.powder { isIncenseStale = true }
        if let trial = assets.trial {
            trial.kit.onDesk = Set(BlenderKit.ids(new.tools))
            for part in [plate, plateBase, mold, bench.root] { BlenderKit.receiveEnvironment(part, from: sharp) }
        }
    }

    /// 放进场景，投影子，并接上环境光。
    private func place(_ entity: Entity) {
        dish.addChild(entity)
        Studio.receiveEnvironment(entity, from: ibl)
    }

    /// 换上正式的香炉模型（比如美术做好的 Censer.usdz）。
    ///
    /// 模型的约定：单位米，绕 y 轴居中，香灰表面所在的高度是 y = 0，炉口内半径约 0.1 米。
    /// 香灰、香篆、模具仍由代码生成，只替换炉子本身。
    func replaceCenser(with model: Entity) {
        hasCustomCenser = true
        censer.removeFromParent()
        censer = model
        place(censer)
        wake()
    }

    #if DEBUG
    func dumpIfAsked() { if let assets { SceneDump.writeIfAsked(root, assets: assets); Task { await SceneDump.writeKitIfAsked(assets) } } }
    #endif

    /// 镜头移动时，桌面的反光从一张换到另一张。
    private func moveGloss(_ assets: SceneAssets) {
        guard let trial = assets.trial, let look else { return }
        let forward = camera.orientation.act([0, 0, -1])
        let elevation = asin(min(max(-forward.y, -1), 1)) * 180 / .pi
        // 倒影是照着一只只炉子烘的，没烘过的就没有。
        guard let baked = trial[look.censer], !hasCustomCenser else {
            for layer in gloss { layer.isEnabled = false }
            return
        }
        guard abs(elevation - glossElevation) > 0.05 || !gloss.contains(where: \.isEnabled) else { return }
        glossElevation = elevation
        for (i, weight) in BlenderTrial.weights(of: baked.gloss.map(\.elevation), at: elevation).enumerated() {
            gloss[i].isEnabled = weight > 0
            if weight > 0 { gloss[i].model?.materials = [trial.glossMaterial(baked.gloss[i].texture, strength: weight)] }
        }
    }

    // MARK: - 香灰

    private func buildAsh(_ assets: SceneAssets) {
        let material = assets.trial?.ash ?? assets.dust("ash")
        let flat = SurfaceMesh.disc(radius: Size.ashRadius, rings: 48, segments: 160) { AshBed.creep($0) }
        if let mesh = flat.resource(name: "ash") { place(ModelEntity(mesh: mesh, materials: [material])) }

        // 新做的灰更白，拨松了也还是同一种灰。
        let tint = assets.trial == nil ? UIColor(red: 0.98, green: 0.965, blue: 0.945, alpha: 1) : UIColor(red: 1, green: 1, blue: 1, alpha: 1)
        let loose = FieldMesh(grid: table.ash.grid, radius: Size.ashRadius, material: assets.trial.map { BlenderTrial.tinted($0.loose, tint, tile: 2) } ?? assets.dust("loose", tint: tint, tile: [3, 3])) {
            simd_length($0) < Size.ashRadius
        }
        looseAsh = loose
        place(loose.entity)
        let crumbs = RimCrumbs(count: 900, material: assets.trial.map { BlenderTrial.tinted($0.loose, tint) } ?? assets.dust("loose", tint: tint))
        self.crumbs = crumbs
        place(crumbs.entity)
    }

    // MARK: - 香篆

    private var builtHaste: Float = 0
    /// 换了篆模或香粉，香篆还没跟着重做。
    private var isIncenseStale = true

    private func buildIncense(_ style: PowderStyle, _ assets: SceneAssets) {
        isIncenseStale = false
        builtHaste = state.haste
        powder?.entity.removeFromParent()
        burnt?.entity.removeFromParent()
        let tint = style.tint.uiColor, trial = assets.trial
        let raw = IncenseStrip(path: path, shape: powderShape, step: ridgeStep,
                               material: trial?.ridge(style) ?? assets.dust("powder", tint: tint),
                               skirts: trial.map { [$0.shadeSkirt(), $0.dustSkirt(tint, opacity: style.isPainted ? 0.5 : 1)] } ?? [],
                               spread: trial?[style] != nil ? FestivePaint.half : nil)
        let ash = IncenseStrip(path: path, shape: burntShape, step: ridgeStep,
                               material: trial?.burnt ?? assets.dust("burnt"),
                               skirts: trial.map { [$0.shadeSkirt(), $0.dustSkirt(UIColor(red: 0.78, green: 0.74, blue: 0.69, alpha: 1), opacity: 0.35)] } ?? [])
        (powder, burnt) = (raw, ash)

        for entity in [raw.entity, ash.entity, zone] { incense.addChild(entity) }
        Studio.receiveEnvironment(incense, from: ibl)
        built = nil
    }

    /// 按 `shownProgress` 显示：灰、火线、没烧到的粉。
    private func showIncense() {
        incense.isEnabled = state.showsIncense
        ember.isEnabled = state.isBurning && state.showsIncense
        guard let powder, let burnt, let assets, let look, state.showsIncense else { return }

        if state.step == .loosenAsh || state.step == nil && !state.isAshSmooth {
            showOldSeal(powder, burnt)
            return
        }
        let p = shownProgress
        if p <= 0 && !state.isBurning {
            powder.show([0...1])
            burnt.show([])
            zone.isEnabled = false
            built = nil
            return
        }
        if p >= 1 {
            powder.show([])
            burnt.show([0...1])
            zone.isEnabled = false
            built = nil
            return
        }
        // 光晕每帧都跟着走，底下的火线一小步一小步地挪，看上去才是连着的。
        let tip = path.point(at: p)
        ember.position = [tip.x, 0.0030, tip.y]
        // 火线移动不到 0.4 毫米（屏幕上不到两个像素）时看不出变化，不重做：重做一次，整个场景也要重画一次。
        if let built, built.burning == state.isBurning, abs(built.progress - p) * path.length < 0.0004 { return }
        let relight = built?.burning != state.isBurning
        built = (p, state.isBurning)
        isChanged = true

        let length = path.length
        let start = p - Size.zone * Size.zoneFront / length
        let end = p + Size.zone * (1 - Size.zoneFront) / length
        let lo = max(start, 0)
        // 彩香每一处颜色不同，火线的贴图接不上：只留到焦痕为止，前面直接是没烧到的粉。
        let hi = min(look.powder.isPainted ? simd_mix(start, end, 0.875) : end, 1)
        burnt.show([0...lo], under: [0...p], overlaps: true)
        powder.show([hi...1], under: [p...1], overlaps: true)

        // 火线这一段：形状从灰过渡到粉，贴图按离火线的距离铺。
        func u(_ t: Float) -> Float { (lo + (hi - lo) * t - start) / (end - start) }
        let fresh = powderShape, spent = burntShape
        let ridge = RidgeMesh(path: path, range: lo...hi, shape: fresh, step: ridgeStep, textureLength: nil) { t in
            let k = min(max((u(t) - 0.45) / 0.42, 0), 1)
            let a = spent, b = fresh
            // 火线后面刚塌下去的一点凹陷。
            let dip = 0.10 * exp(-pow((u(t) - 0.70) / 0.09, 2))
            return .init(width: simd_mix(a.width, b.width, k), height: simd_mix(a.height, b.height, k) * (1 - dip),
                         roughness: simd_mix(a.roughness, b.roughness, k) + dip * 5, crumbs: 0, seed: a.seed, isFine: a.isFine, slump: simd_mix(a.slump, b.slump, k))
        }
        var surface = ridge.surface
        for i in surface.uvs.indices { surface.uvs[i].x = u(surface.uvs[i].x) }
        if let mesh = surface.resource(name: "zone") {
            if relight || zone.model == nil {
                zone.model = ModelComponent(mesh: mesh, materials: [assets.emberZone(look.powder, lit: state.isBurning)])
            } else {
                zone.model?.mesh = mesh
            }
            zone.isEnabled = true
        }
    }

    /// 上一炉留下的香篆：香箸拨到哪里，哪里就散进灰里。
    private func showOldSeal(_ powder: IncenseStrip, _ burnt: IncenseStrip) {
        let p = shownProgress
        var ashes: [ClosedRange<Float>] = [], raw: [ClosedRange<Float>] = []
        let count = Float(table.isSealBroken.count)
        for (k, isBroken) in table.isSealBroken.enumerated() where !isBroken {
            let a = Float(k) / count, b = Float(k + 1) / count
            if a < min(b, p) { ashes.append(a...min(b, p)) }
            if max(a, p) < b { raw.append(max(a, p)...b) }
        }
        burnt.show(ashes)
        powder.show(raw)
        zone.isEnabled = false
        built = nil
    }

    // MARK: - 火和烟

    private func buildEmber(_ assets: SceneAssets) {
        let glowLight = Entity()
        glowLight.position.y = 0.0045
        // 照在香灰上的光是稳的，跳动的是光晕：光一变，整个场景就得重画。
        var point = PointLightComponent(color: UIColor(red: 1, green: 0.46, blue: 0.15, alpha: 1), intensity: 13)
        point.attenuationRadius = 0.055
        glowLight.components.set(point)
        ember.addChild(glowLight)
        incense.addChild(ember)
    }

    /// 每帧调用：火线缓缓前移、火光跳动、烟上升。
    func step(_ dt: Float) {
        guard let assets else { return }
        // 新篆模还在后台算的时候，先照原来的样子画。
        if wanted != state, isMoldReady(wanted.look.mold), isCenserReady(wanted.look.censer), isKitReady(wanted.look.tools), isPowderReady(wanted.look.powder) {
            state = wanted
            refresh(animated: true)
        }
        let dt = min(dt, 0.1)
        sinceTap += dt
        sinceChange += dt
        table.frame(dt)
        if table.taps != seenTaps { seenTaps = table.taps; sinceTap = 0 }
        syncFields(dt, assets)
        moveMold(dt)
        dish.orientation = simd_quatf(angle: table.turntable.angle, axis: [0, 1, 0])
        #if DEBUG
        if let category = ScenePreview.showcase {
            for child in dish.children where child !== plate { child.isEnabled = false }
            contact?.isEnabled = false
            if category != .turntable { plate.isEnabled = false; plateBase.isEnabled = false }
            bench.showcase(category, camera: camera)
            return
        }
        #endif
        bench.step(dt, state: state, table: table, eye: camera.position)
        moveGloss(assets)
        if state.step == .loosenAsh, state.showsIncense { showIncense() }
        if state.isBurning {
            let target = Float(min(max(state.burnProgress, 0), 1))
            shownProgress += (target - shownProgress) * min(dt * 1.6, 1)
            showIncense()
        }
        air.fire = ember.isEnabled ? ember.position(relativeTo: nil) : nil
        air.step(dt)
        // 点香时烟从线香的火头上起，点着后换到香篆上。
        let tip = state.isBurning ? nil : bench.stickTip
        let source = (tip ?? ember).position(relativeTo: nil)
        for (i, s) in air.smoke.enumerated() {
            s.isEmitting = tip != nil && i == 0 || state.isBurning && state.showsIncense
            s.step(dt, source: source + [0, 0.0006, 0])
        }
    }

    /// 屏幕上的一点，落在灰面那个高度的哪里：(x, z)。按桌面的方向算，不跟着炉子转。
    func deskPoint(at location: CGPoint, in size: CGSize) -> SIMD2<Float> {
        guard size.width > 0 else { return .zero }
        let half = tan(Shot.fieldOfView / 2 * .pi / 180)
        let x = Float(location.x / size.width * 2 - 1) * half
        let y = Float(1 - location.y / size.height * 2) * half * Float(size.height / size.width)
        let ray = camera.orientation.act(simd_normalize([x, y, -1]))
        guard ray.y < -0.01 else { return .zero }
        let hit = camera.position - ray * (camera.position.y / ray.y)
        return [hit.x, hit.z]
    }

    /// `deskPoint` 反过来：灰面那个高度上的一点，在屏幕的哪里。
    func screenPoint(of point: SIMD2<Float>, in size: CGSize) -> CGPoint {
        let half = tan(Shot.fieldOfView / 2 * .pi / 180)
        let seen = camera.orientation.inverse.act([point.x, 0, point.y] - camera.position)
        guard size.width > 0, seen.z < -0.01 else { return .zero }
        let x = CGFloat(seen.x / -seen.z / half), y = CGFloat(seen.y / -seen.z / half)
        return CGPoint(x: (x + 1) / 2 * size.width, y: size.height / 2 - y / 2 * size.width)
    }
}
