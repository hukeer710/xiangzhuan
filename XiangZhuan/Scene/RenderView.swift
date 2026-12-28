import RealityKit
import UIKit

/// 画面需要多快地重画。
enum RenderPace {
    /// 手在动、东西在动。
    case lively
    /// 香静静地烧：只有烟在飘，火光在跳。
    case calm
    /// 工具拿在手里没动，只轻轻地浮着。
    case resting
    /// 什么都没动，不用画。
    case still

    var framesPerSecond: Float {
        switch self {
        // 烟飘得慢，可一秒三十帧还是看得出一顿一顿的。底图不用每帧重画，六十帧还画得过来。
        case .lively, .calm: 60
        // 浮得很慢，一帧挪不到半个像素，十五帧就看不出来。手一碰马上回到六十帧。
        case .resting: 15
        case .still: 30
        }
    }
}

/// 能放进 `RenderView` 的场景。
@MainActor
protocol RenderedStage: AnyObject {
    var root: Entity { get }
    var camera: PerspectiveCamera { get }
    var pace: RenderPace { get }
    /// 停着不画的时候，画面又有了变化，要叫醒它。
    var onChange: () -> Void { get set }
    /// 每帧画之前调用。
    func step(_ dt: Float)
    /// 画面的宽高比变了。
    func resized(aspect: Float)
    /// 浮在画面上的烟和火光，单独画一层。没有的话整个场景一起画。
    var haze: Haze? { get }
    /// 除了烟和火光，画面变了没有。问过以后就当作画过了。
    func takeChange() -> Bool
    /// 画完了一帧。
    func drewFrame()
}

extension RenderedStage {
    var haze: Haze? { nil }
    func takeChange() -> Bool { true }
    func drewFrame() {}
}

/// 自己用 RealityRenderer 把场景画到一层上，自己决定多久画一次。
///
/// 不用 RealityView：它不管画面变不变，每秒都画 60 次，烧一炉香手机会发热；
/// 而且两个 RealityView 同时在时，后开的那个画面不刷新。
final class RenderView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private let stage: any RenderedStage
    private let renderer: RealityRenderer?
    private var link: CADisplayLink?
    /// 第一次有烟时才做。
    private lazy var haze = stage.haze.flatMap { HazeLayer($0, format: metalLayer.pixelFormat) }
    /// 底图是不是还和场景一样。
    private var isBaseFresh = false
    private var lastTime: CFTimeInterval?
    /// 底图上次画了以后过了多久。
    private var sinceBase: CFTimeInterval = 0
    private var pace = RenderPace.lively
    /// 停下来之后再多画几帧：新模型的贴图要晚一两帧才到显卡上。
    private var framesLeft = 0
    /// 正在等画布，或者上一帧的指令还没编完。这时不能动场景：渲染在另一条线程上，正读着的网格被改掉会崩溃。
    private var isDrawing = false
    /// 在这里等画布。画布一共三张，都用着的时候要等，最久一秒，在主线程上等整个 App 都会停住。
    private let waiting = DispatchQueue(label: "RenderView.drawable", qos: .userInteractive)

    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    init(stage: any RenderedStage, isOpaque: Bool) {
        self.stage = stage
        renderer = try? RealityRenderer()
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        self.isOpaque = isOpaque
        backgroundColor = isOpaque ? .black : .clear
        metalLayer.device = MTLCreateSystemDefaultDevice()
        metalLayer.pixelFormat = .bgra8Unorm_srgb
        // RealityRenderer 给出的颜色是 P3 的，不标明就会按 sRGB 显示，铜和木头会偏灰。
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        metalLayer.isOpaque = isOpaque
        renderer?.entities.append(contentsOf: [stage.root, stage.camera])
        renderer?.activeCamera = stage.camera
        renderer?.cameraSettings.colorBackground = .color(CGColor(red: 0, green: 0, blue: 0, alpha: isOpaque ? 1 : 0))
        renderer?.cameraSettings.antialiasing = .multisample4X
        stage.onChange = { [weak self] in self?.setNeedsFrames() }
        // 从后台回来，原来的画面可能已经不在了。
        NotificationCenter.default.addObserver(self, selector: #selector(setNeedsFrames), name: UIApplication.willEnterForegroundNotification, object: nil)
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
        stage.resized(aspect: Float(size.width / size.height))
        setNeedsFrames()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // CADisplayLink 会抓住这个视图不放，离开屏幕时一定要停掉。
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        link = CADisplayLink(target: self, selector: #selector(draw(link:)))
        setPace(.lively)
        link?.add(to: .main, forMode: .common)
        setNeedsFrames()
    }

    @objc private func setNeedsFrames() {
        framesLeft = 12
        isBaseFresh = false
        if pace == .resting { setPace(stage.pace) }
        link?.isPaused = false
    }

    private func setPace(_ new: RenderPace) {
        pace = new
        let rate = new.framesPerSecond
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
    }

    @objc private func draw(link: CADisplayLink) {
        guard !isDrawing, metalLayer.drawableSize.width > 0 else { return }
        isDrawing = true
        let time = link.timestamp, length = link.duration
        nonisolated(unsafe) let layer = metalLayer
        // 不能再往后约：画布只有三张，约得太晚都占着，反而一秒掉十几帧。
        let shown = link.targetTimestamp
        waiting.async { [weak self] in
            nonisolated(unsafe) let drawable = layer.nextDrawable()
            DispatchQueue.main.async { self?.draw(on: drawable, at: time, length, shown: shown) }
        }
    }

    private func draw(on drawable: (any CAMetalDrawable)?, at time: CFTimeInterval, _ length: CFTimeInterval, shown: CFTimeInterval) {
        // 等的时候可能已经离开屏幕，或者换了大小。
        guard let link, let drawable, drawable.texture.width == Int(metalLayer.drawableSize.width), drawable.texture.height == Int(metalLayer.drawableSize.height) else {
            isDrawing = false
            return
        }
        let dt = lastTime.map { max(time - $0, 0) } ?? length
        lastTime = time
        stage.step(Float(dt))
        render(dt, on: drawable, shown: shown)
        let wanted = stage.pace
        if wanted != pace { setPace(wanted) }
        guard wanted == .still else { framesLeft = 12; return }
        framesLeft -= 1
        if framesLeft <= 0 {
            link.isPaused = true
            lastTime = nil
        }
    }

    private func finish() {
        isDrawing = false
        stage.drewFrame()
    }

    /// - Parameter shown: 香静静烧着时，这一帧该在什么时候亮出来。
    private func render(_ dt: TimeInterval, on drawable: any CAMetalDrawable, shown: CFTimeInterval) {
        guard let renderer else { return }
        nonisolated(unsafe) let frame = drawable
        let isChanged = stage.takeChange()
        do {
            if stage.haze?.isVisible == true, let haze {
                if !haze.fit(drawable.texture) { isBaseFresh = false }
                // 两层的指令都交给显卡了，才能动场景。
                let parts = DispatchGroup()
                let isLively = stage.pace == .lively, isStale = isChanged || !isBaseFresh || isLively
                sinceBase += dt
                // 静静烧着时底图在后面慢慢画，画好了再换上，烟不用停下来等它。
                let isPatient = isBaseFresh && !isLively
                if isStale, isPatient, let (spare, done) = haze.nextBase() {
                    let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: spare))
                    parts.enter()
                    do {
                        try renderer.updateAndRender(deltaTime: sinceBase, cameraOutput: output, whenScheduled: { _ in parts.leave() }, onComplete: { _ in done() })
                    } catch { parts.leave(); throw error }
                    sinceBase = 0
                } else if let base = haze.base, isStale {
                    let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: base))
                    parts.enter()
                    do {
                        try renderer.updateAndRender(deltaTime: sinceBase, cameraOutput: output, whenScheduled: { _ in parts.leave() }, actionsAfterRender: [haze.baseSignal()])
                    } catch { parts.leave(); throw error }
                    isBaseFresh = true
                    sinceBase = 0
                }
                haze.draw(through: stage.camera, on: drawable, at: isLively ? nil : shown)
                parts.notify(queue: .main) { [weak self] in self?.finish() }
                return
            }
            if isBaseFresh { haze?.release(); isBaseFresh = false }
            let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: drawable.texture))
            // 指令交给显卡了，渲染线程就不再读场景，可以准备下一帧；不用等显卡画完，否则打香篆时会掉帧。
            try renderer.updateAndRender(deltaTime: dt, cameraOutput: output, whenScheduled: { [weak self] _ in
                // 现在就排队亮出来，系统会等显卡画完再换上。等画完了才由我们去叫，常常错过一次刷新：打香篆时一秒顿一两下。
                frame.present()
                DispatchQueue.main.async { self?.finish() }
            }, onComplete: { _ in })
        } catch {
            isDrawing = false
            assertionFailure("场景画不出来：\(error)")
        }
    }
}
