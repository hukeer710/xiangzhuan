import RealityKit
import SwiftUI

/// 打香篆时手指的一次动作，已经换算成灰面那个高度上的位置。
struct RitualTouch {
    enum Phase { case moved, ended }
    var phase: Phase
    /// 工具尖端在灰面上的位置 (x, z)。手指会挡住画面，所以尖端在手指上方一点，像真的握着柄。
    var tip: SIMD2<Float>
    /// 手指正下方的位置。
    var finger: SIMD2<Float>
    /// 从按下算起拖了多远（屏幕点数）。
    var translation: CGSize
    var time: Date
}

/// 把 IncenseScene 放进 SwiftUI。
///
/// 触摸由外面决定：打香篆时交给 `onTouch`，其余时候拨动转盘，炉子跟着转。
struct IncenseSceneView: View {
    var state: SceneState
    let scene: IncenseScene
    /// 屏幕上下两头被文字和按钮占了多高，这些地方的触摸不归场景。
    var controls = EdgeInsets()
    var onTouch: ((RitualTouch) -> Void)?
    /// 上面盖着新手引导的话，触摸都归它。
    var isCovered = false
    /// 贴图和模型加载要一小会儿，画出来了叫一声。
    var onReady: () -> Void = {}

    @State private var size = CGSize.zero
    /// 正在拨转盘的手指上次在哪里。
    @State private var spinPoint: SIMD2<Float>?
    /// 这次触摸是从打香篆开始的。点燃的一刻手还按着，剩下的拖动不能拿去转炉子。
    @State private var isRitualDrag = false

    /// 工具尖端比手指高多少（屏幕点数）。
    static let tipOffset: CGFloat = 44

    var body: some View {
        SceneCanvas(scene: scene, state: state)
        .task {
            await scene.load()
            // 如果 App 里放了正式的香炉模型（Censer.usdz），就换上它。
            if let censer = try? await Entity(named: "Censer") {
                scene.replaceCenser(with: censer)
            }
            await scene.waitUntilVisible()
            #if DEBUG
            scene.dumpIfAsked()
            #endif
            onReady()
        }
        // 桌面尽头以外是黑的。
        .background(.black)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        // 坐下来打香篆时，炉子转回正面，香瓶、香盒都在手边。
        .onChange(of: onTouch != nil) { _, isRitual in
            guard isRitual else { return }
            spinPoint = nil
            scene.table.faceFront()
        }
        // 触摸由单独一层接，只盖住文字和按钮以外的地方。
        // iOS 27 上，场景的拖动手势会抢走浮在它上面的按钮的点按，所以两边的地盘不能重叠。
        .allowsHitTesting(false)
        .overlay {
            Color.clear
                .contentShape(Rectangle())
                .gesture(drag)
                .allowsHitTesting(!isCovered)
                .padding(.top, controls.top)
                .padding(.bottom, controls.bottom)
        }
        .coordinateSpace(.named(Self.space))
    }

    private static let space = "scene"

    private var drag: some Gesture {
        // 最小距离 0：手指一碰到就算，敲模具也靠它。
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if let onTouch { isRitualDrag = true; onTouch(touch(.moved, value)); return }
                guard !isRitualDrag else { return }
                let point = scene.deskPoint(at: value.location, in: size)
                if let last = spinPoint { scene.table.dragTurntable(from: last, to: point) } else { scene.table.grabTurntable() }
                scene.wake()
                spinPoint = point
            }
            .onEnded { value in
                if spinPoint != nil { scene.table.releaseTurntable(); scene.wake() }
                spinPoint = nil
                isRitualDrag = false
                onTouch?(touch(.ended, value))
            }
    }

    private func touch(_ phase: RitualTouch.Phase, _ value: DragGesture.Value) -> RitualTouch {
        let raised = CGPoint(x: value.location.x, y: value.location.y - Self.tipOffset)
        return RitualTouch(phase: phase, tip: scene.deskPoint(at: raised, in: size), finger: scene.deskPoint(at: value.location, in: size),
                           translation: value.translation, time: value.time)
    }
}

private struct SceneCanvas: UIViewRepresentable {
    let scene: IncenseScene
    var state: SceneState

    func makeUIView(context: Context) -> RenderView { RenderView(stage: scene, isOpaque: true) }
    func updateUIView(_ view: RenderView, context: Context) { scene.apply(state) }
}
