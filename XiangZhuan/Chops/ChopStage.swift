import IncenseGeometry
import RealityKit
import SwiftUI
import UIKit

/// 点开一枚印章：它立在纸上，可以转着看、翻过来看印面，按下去盖一个印。
@MainActor
final class ChopStage: RenderedStage {
    let root = Entity()
    let camera = PerspectiveCamera()
    var onChange: () -> Void = {}
    var reducesMotion = false
    /// 印面碰到纸的那一刻。
    var onContact: () -> Void = {}
    /// 印面翻过来（true）或放回去（false）。
    var onTurnOver: (Bool) -> Void = { _ in }

    /// 印章放大多少倍。太小的东西影子会糊。
    private var zoom: Float {
        switch shown?.design.form {
        case .plain: 6.2
        case .round, .casket: 6.8
        case .gourd, .boulder: 6
        case .beast: 5.7
        case .tile, .blossom, nil: 7
        }
    }
    /// 印文盖在哪里，印章平时站在哪里。
    private static let mark = SIMD3<Float>(0.118, 0.0008, 0.115)
    private static let home = SIMD3<Float>(-0.108, 0.001, -0.045)
    /// 翻过来看印面时停在哪里。
    private static let held = SIMD3<Float>(-0.03, 0.215, 0.02)
    private static let elevation: Float = 34 * .pi / 180

    private let ibl = Entity()
    private let holder = Entity()
    private let print = ModelEntity()
    /// 印文左边的落款。
    private let signature = ModelEntity()
    private let lamp = Entity()
    /// 印章脚下的一圈暗。
    private let contact = ModelEntity()
    private var making: Task<Void, Never>?
    private var assets: SceneAssets?
    private var built: [String: ChopModel.Made] = [:]
    private var shown: ChopExhibit?
    /// 摆好以后自己盖一个印，给刚得到的印章用。
    private var stampsOnArrival = false
    /// 加载画面还没走开，先不盖印，不然看不到。
    var isCovered = false { didSet { if !isCovered { arrive() } } }

    /// 绕竖轴转了多少。
    private var yaw: Float = -0.52
    /// 0 = 立着，1 = 印面朝着人。
    private var tip: Float = 0
    private var wantedTip: Float = 0 {
        didSet { if (wantedTip > 0.5) != (oldValue > 0.5) { onTurnOver(wantedTip > 0.5) } }
    }
    /// 印面朝人时，左右拖让它微微偏一点，看得出刻了多深。
    private var sway: Float = 0
    /// 盖印走到第几秒。
    private var stamping: Float?
    private var hasTouchedPaper = false
    private var isMoving: Bool { stamping != nil || abs(wantedTip - tip) > 0.0005 }

    var pace: RenderPace { isMoving ? .lively : .still }
    private var aspect: Float = 1
    /// 没有印文时，只有印章自己的轮廓。
    private var body: [SIMD3<Float>] = []
    /// 印章立着时和印文的轮廓，镜头按它来对。
    private var outline: [SIMD3<Float>] = [[-0.17, 0, -0.12], [0.17, 0, -0.12], [0, 0.28, -0.06], [-0.17, 0, 0.19], [0.17, 0, 0.19]]
    /// 画面里没被文字挡住的那一段。
    var clear: ClosedRange<CGFloat> = 0.12...0.62 { didSet { if clear != oldValue { resized(aspect: aspect) } } }
    func resized(aspect: Float) {
        self.aspect = aspect
        if isPhoto {
            // 列表里的照片都从同一个地方拍。
            let distance = 0.262 / tan(camera.camera.fieldOfViewInDegrees * .pi / 360), target = SIMD3<Float>(0, 0.078, 0.015)
            camera.look(at: target, from: target + [0, sin(Self.elevation), cos(Self.elevation)] * distance, relativeTo: nil)
            onChange()
            return
        }
        Studio.aim(camera, elevation: Self.elevation, points: outline, center: body.isEmpty ? nil : body, clear: clear, aspect: aspect)
        onChange()
    }

    /// 拍列表里的照片用：镜头不动，纸的四周暗下去。
    private let isPhoto: Bool

    init(isPhoto: Bool = false) {
        self.isPhoto = isPhoto
        camera.camera.fieldOfViewOrientation = .vertical
        camera.camera.fieldOfViewInDegrees = 22
        camera.camera.near = 0.05
        root.addChild(holder)
        print.position = Self.mark
        root.addChild(print)
        root.addChild(signature)
        root.addChild(contact)
        resized(aspect: 1)
    }

    func setUp(_ assets: SceneAssets) {
        guard self.assets == nil else { return }
        self.assets = assets
        if let environment = assets.environment {
            ibl.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: 0.2))
        }
        root.addChild(ibl)
        // 整个画面就是一张宣纸。
        var paper = assets.surface("xuan", roughness: 1, tile: [2.4, 2.4], specular: 0.15)
        paper.baseColor.tint = UIColor(white: isPhoto ? 0.80 : 0.95, alpha: 1)
        let sheet = ModelEntity(mesh: .generatePlane(width: 3, depth: 3), materials: [paper])
        root.addChild(sheet)
        if isPhoto {
            let dusk = ModelEntity(mesh: .generatePlane(width: 2.9, depth: 2.9), materials: [assets.overlay("vignette", tint: UIColor(red: 0.05, green: 0.035, blue: 0.025, alpha: 1), opacity: 1)])
            dusk.position = [0, 0.0003, 0.03]
            root.addChild(dusk)
        }
        for entity in [sheet, print, signature] { Studio.receiveEnvironment(entity, from: ibl) }

        var light = SpotLightComponent(color: UIColor(red: 1, green: 0.89, blue: 0.76, alpha: 1), intensity: 7600, innerAngleInDegrees: 14, outerAngleInDegrees: 38, attenuationRadius: 5)
        light.attenuationFalloffExponent = 2
        lamp.components.set(light)
        lamp.components.set(SpotLightComponent.Shadow())
        root.addChild(lamp)
        // 印章还没算好时，灯也要先摆好。
        pose()
        if let shown { place(shown) }
    }

    /// - Parameter stamping: 摆好以后自己盖一个印。
    func show(_ exhibit: ChopExhibit, stamping: Bool = false) {
        guard exhibit != shown else { return }
        // 同一枚换一档，保持原来的角度。
        if shown?.design != exhibit.design { (yaw, tip, wantedTip, sway) = (-0.52, 0, 0, 0) }
        self.stamping = nil
        stampsOnArrival = stamping
        shown = exhibit
        place(exhibit)
    }

    /// 摆上一枚，等它算好。
    func arrange(_ exhibit: ChopExhibit) async {
        show(exhibit)
        await settle()
    }

    /// 等眼前这一枚算好。中途换了一枚，就等新的那枚。
    func settle() async {
        while let task = making {
            await task.value
            if task == making { return }
        }
    }

    private func place(_ exhibit: ChopExhibit) {
        guard let assets else { return }
        // 算一枚要一小会儿。先留着上一枚，算好了再换。
        making?.cancel()
        making = Task {
            var made = built[exhibit.id]
            if made == nil {
                // 拍照片用的不存，照片自己会存。
                let kept = isPhoto ? nil : await ChopStore.load(exhibit)
                if let kept { made = kept } else { made = await ChopModel.make(exhibit, assets: assets) }
                if built.count >= 6 { built.removeAll() }
                built[exhibit.id] = made
                if kept == nil, !isPhoto, let made { ChopStore.save(made, exhibit) }
            }
            guard !Task.isCancelled, let made else { return }
            reveal(made, exhibit, assets)
        }
    }

    private func reveal(_ made: ChopModel.Made, _ exhibit: ChopExhibit, _ assets: SceneAssets) {
        let chop = made.chop
        for old in Array(holder.children) { old.removeFromParent() }
        holder.addChild(chop)
        Studio.receiveEnvironment(chop, from: ibl)
        let form = exhibit.design.form
        contact.model = made.contact
        let size = ChopCarving.size(form)
        let side = Float(max(size.width, size.height) * ChopCarving.margin) / 1000 * zoom
        if let mask = made.print {
            print.model = ModelComponent(mesh: .generatePlane(width: side, depth: side), materials: [assets.stain(UIColor(red: 0.72, green: 0.13, blue: 0.085, alpha: 1), mask: mask)])
        } else {
            print.model = nil
        }
        sign(made.note, form, assets)
        let turn = simd_quatf(angle: -0.52, axis: [0, 1, 0]), box = chop.visualBounds(relativeTo: holder)
        let foot = Float(size.width) / 2000, deep = Float(size.height) / 2000
        outline = []
        body = []
        for x in [-foot, foot] { for z in [-deep, deep] {
            // 钮比印身窄，顶上收进去一些。
            outline.append(Self.home + turn.act([x, 0, z]) * zoom)
            outline.append(Self.home + turn.act([x, box.max.y * 0.62, z]) * zoom)
            outline.append(Self.home + turn.act([x * 0.55, box.max.y, z * 0.55]) * zoom)
            outline.append(Self.mark + [x, 0, z] * zoom)
        } }
        // 还没得到的没有印文：和得到以后一样大，只是站在正中。
        if exhibit.state != .carved { body = outline.enumerated().filter { $0.offset % 4 != 3 }.map(\.element) }
        resized(aspect: aspect)
        // 刚得到的，盖完印才有印文和落款。
        print.isEnabled = !stampsOnArrival
        signature.isEnabled = !stampsOnArrival
        pose()
        if !isCovered { arrive() }
    }

    private func arrive() {
        guard stampsOnArrival else { return }
        stampsOnArrival = false
        stamp()
    }

    /// 把落款写在印文左边，下面对齐。
    private func sign(_ note: (mask: TextureResource, size: CGSize)?, _ form: ChopForm, _ assets: SceneAssets) {
        guard let (mask, size) = note else {
            signature.model = nil
            return
        }
        let w = Float(size.width), h = Float(size.height), seal = ChopCarving.size(form)
        var ink = assets.stain(UIColor(red: 0.12, green: 0.10, blue: 0.09, alpha: 1), mask: mask)
        ink.writesDepth = false
        signature.model = ModelComponent(mesh: .generatePlane(width: w, depth: h), materials: [ink])
        let left = Self.mark.x - Float(seal.width) / 2000 * zoom, bottom = Self.mark.z + Float(seal.height) / 2000 * zoom
        // 比印文那一层高一点点：印文的面是方的，四周透明的地方也会挡住字。
        signature.position = [left - 0.009 - w / 2, Self.mark.y + 0.0008, bottom - h / 2]
    }

    // MARK: - 手

    /// 手指拖了多远（屏幕点数）：左右转，往上推就翻过来看印面。
    func drag(_ delta: CGSize) {
        guard stamping == nil else { return }
        if tip > 0.5 { sway = min(max(sway + Float(delta.width) * 0.006, -0.7), 0.7) } else { yaw += Float(delta.width) * 0.011 }
        // 还没得到的留在纸上，只能转着看。
        if shown?.state == .carved { tip = min(max(tip - Float(delta.height) * 0.006, 0), 1) }
        wantedTip = tip
        pose()
    }

    /// 松手后，翻到一半的继续翻完或放回去。
    func release() {
        guard stamping == nil else { return }
        wantedTip = tip > 0.5 ? 1 : 0
        if reducesMotion { tip = wantedTip }
        pose()
    }

    var isFaceUp: Bool { wantedTip > 0.5 }
    func turnOver(_ up: Bool) {
        wantedTip = up ? 1 : 0
        if reducesMotion { tip = wantedTip }
        pose()
    }

    /// 盖一个印：拿起来，压下去，再放回原处。
    func stamp() {
        guard stamping == nil, shown?.state == .carved else { return }
        // 还没轮到自己盖，人先按着盖了，就不用再盖一次。
        stampsOnArrival = false
        wantedTip = 0
        if reducesMotion {
            tip = 0
            print.isEnabled = true
            signature.isEnabled = true
            pose()
            onContact()
            return
        }
        hasTouchedPaper = false
        stamping = 0
        // 先把上一个印拿掉，好看清这一个是怎么盖出来的。
        print.isEnabled = false
        onChange()
    }

    // MARK: - 每一帧

    func step(_ dt: Float) {
        guard isMoving else { return }
        let dt = min(dt, 0.05)
        tip += (wantedTip - tip) * (1 - exp(-dt * 9))
        if abs(wantedTip - tip) <= 0.0005 { tip = wantedTip }
        if let t = stamping {
            let next = t + dt
            stamping = next < Self.stampLength ? next : nil
            if next >= Self.contact, !hasTouchedPaper {
                hasTouchedPaper = true
                print.isEnabled = true
                signature.isEnabled = true
                onContact()
            }
        }
        pose()
    }

    private static let contact: Float = 0.62, stampLength: Float = 1.75

    private func pose() {
        let ease = { (a: Float, b: Float, t: Float) in simd_smoothstep(a, b, t) }
        var place = Self.home, turn = yaw
        if let t = stamping {
            // 过去、压住、抬起来、回来。
            let over = ease(0, 0.42, t) - ease(1.12, 1.65, t)
            let up = ease(0, 0.26, t) * (1 - ease(0.40, Self.contact, t)) + ease(0.95, 1.2, t) * (1 - ease(1.45, 1.72, t))
            place = simd_mix(Self.home, Self.mark, SIMD3(repeating: over))
            place.y = 0.001 + up * 0.11
            // 盖的时候要摆正。
            let straight = (yaw / (2 * .pi)).rounded() * 2 * .pi
            turn = yaw + (straight - yaw) * over
        }
        let lift = simd_smoothstep(0, 0.7, tip)
        place = simd_mix(place, Self.held, SIMD3(repeating: lift))
        // 印面从朝下转到正对镜头。
        let up = simd_quatf(angle: -tip * (.pi / 2 + Self.elevation), axis: [1, 0, 0])
        // 翻的时候顺手转半圈，字才是正的（左右相反，和真的印章一样）。
        let upright = ((yaw / .pi - 1) / 2).rounded() * 2 * .pi + .pi
        let side = simd_quatf(angle: sway * tip, axis: [0, 1, 0])
        holder.orientation = side * up * simd_quatf(angle: turn + (upright - turn) * tip, axis: [0, 1, 0])
        // 翻过来看印面时，灯跟着移到镜头这边，不然印面背着光。
        lamp.look(at: simd_mix([0, 0.05, 0], [0, 0.12, 0.03], SIMD3(repeating: tip)),
                  from: simd_mix([-0.80, 0.86, 0.46], [-0.62, 0.70, 0.92], SIMD3(repeating: tip)), relativeTo: nil)
        holder.scale = SIMD3(repeating: zoom)
        holder.position = place
        // 离纸越远，脚下的暗越淡。
        contact.position = [place.x, 0.0012, place.z]
        contact.orientation = simd_quatf(angle: turn, axis: [0, 1, 0])
        contact.scale = SIMD3(repeating: zoom)
        contact.components.set(OpacityComponent(opacity: exp(-max(place.y - 0.001, 0) / 0.018)))
        onChange()
    }
}

/// 展台的画面。拖动转着看，按住不放就盖印。
struct ChopStageView: View {
    var exhibit: ChopExhibit
    /// 摆好以后自己盖一个印。
    var stamping = false
    var clear: ClosedRange<CGFloat> = 0.12...0.62
    let stage: ChopStage
    let scene: IncenseScene
    /// 加载画面让开了。
    var isOpen = true
    /// 印章要现算，摆好了叫一声。没好之前，外面用加载画面盖住。
    var onReady: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var last: CGSize?

    var body: some View {
        ChopCanvas(stage: stage, exhibit: exhibit, stamping: stamping, reducesMotion: reduceMotion, clear: clear)
            .task {
                stage.isCovered = true
                stage.setUp(await scene.loadAssets())
                await stage.settle()
                onReady()
            }
            .task(id: isOpen) {
                guard isOpen else { return }
                // 线条走完，让印章先立一会儿，看清楚了再盖。
                try? await Task.sleep(for: .seconds(LogoLoading.leaving + (stamping ? 0.6 : 0)))
                stage.isCovered = false
            }
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0.35, maximumDistance: 8) { stage.stamp() }
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        let from = last ?? value.translation
                        stage.drag(CGSize(width: value.translation.width - from.width, height: value.translation.height - from.height))
                        last = value.translation
                    }
                    .onEnded { _ in
                        last = nil
                        stage.release()
                    }
            )
            // 名字和条件都写在下面，画面本身不用读。
            .accessibilityHidden(true)
    }
}

private struct ChopCanvas: UIViewRepresentable {
    let stage: ChopStage
    var exhibit: ChopExhibit
    var stamping: Bool
    var reducesMotion: Bool
    var clear: ClosedRange<CGFloat>

    func makeUIView(context: Context) -> RenderView { RenderView(stage: stage, isOpaque: true) }

    func updateUIView(_ view: RenderView, context: Context) {
        stage.reducesMotion = reducesMotion
        stage.clear = clear
        stage.show(exhibit, stamping: stamping)
    }
}
