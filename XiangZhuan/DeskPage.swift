import RealityKit
import SwiftUI
import UIKit

/// 东西摆在书案上、铺满整个屏幕，文字浮在下面，和打香篆是同一个布局。
struct DeskPage<Stage: View, Panel: View>: View {
    /// 整页是一张宣纸，字用墨色写在纸上；不然就是书案，字是白的。
    var isPaper = false
    /// 画面里没被标题和文字挡住的是哪一段：从上往下的几成到几成。
    @ViewBuilder var stage: (ClosedRange<CGFloat>) -> Stage
    @ViewBuilder var panel: Panel
    @State private var full: CGFloat = 0
    @State private var top: CGFloat = 0
    @State private var panelStart: CGFloat = 0
    /// 画面顶边在屏幕上的位置：从下面推上来的一页，顶上会空出一截。
    @State private var origin: CGFloat = 0
    private var clear: ClosedRange<CGFloat> {
        let panelTop = panelStart - origin
        guard full > 0, panelTop > top else { return 0.12...0.62 }
        return top / full...max(panelTop / full, top / full + 0.1)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            stage(clear)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { full = $0 }
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { origin = $0 }
                .ignoresSafeArea()
            panel
                .padding(.bottom, Gap.pair)
                .frame(maxWidth: .infinity)
                .background {
                    // 书案上的字后面慢慢暗下去；纸上的字直接写在纸上，什么都不垫。
                    if !isPaper {
                        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .dusk.opacity(0.9), location: 0.32), .init(color: .dusk.opacity(0.97), location: 1)], startPoint: .top, endPoint: .bottom)
                            .padding(.top, -96)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { panelStart = $0 }
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { top = $0 }
        .background(isPaper ? Color.sheet : .black)
        .foregroundStyle(isPaper ? AnyShapeStyle(Color.ink) : AnyShapeStyle(.primary))
        .environment(\.colorScheme, isPaper ? .light : .dark)
        .toolbarColorScheme(isPaper ? .light : .dark, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
    }
}

extension Color {
    /// 印章页那张宣纸在灯下的颜色，和画面里的纸接得上。
    static let sheet = Color(red: 0.80, green: 0.72, blue: 0.60)
    static let ink = Color(red: 0.13, green: 0.10, blue: 0.08)
    /// 桌子暗下去以后的颜色。
    static let dusk = Color(red: 0.045, green: 0.028, blue: 0.02)
}

@MainActor
extension Studio {
    /// 放大看一件东西时的桌面：和打香篆同一种木头，四周暗下去。桌面高度是 0。
    static func tabletop(_ assets: SceneAssets) -> Entity {
        let top = Entity()
        var wood = assets.surface("wood", roughness: 1, tile: [2.6, 2.6])
        wood.specular = 0.22
        let desk = ModelEntity(mesh: .generatePlane(width: 3.2, depth: 3.2), materials: [wood])
        desk.position = [0.1, 0, 0.1]
        top.addChild(desk)
        let dusk = ModelEntity(mesh: .generatePlane(width: 2.9, depth: 2.9), materials: [assets.overlay("vignette", tint: .black, opacity: 1)])
        dusk.position = [0, 0.0016, 0.03]
        top.addChild(dusk)
        return top
    }

    /// 让一块东西正好落在画面空着的那一段里：镜头该离多远、看向哪里。
    /// - Parameter center: 大小按 `points` 定，但把这几个点放在正中。
    /// - Parameter points: 这块东西的轮廓点。近大远小，所以真的投到画面上去量，反复几次就准了。
    static func aim(_ camera: PerspectiveCamera, elevation: Float, points: [SIMD3<Float>], center: [SIMD3<Float>]? = nil, clear: ClosedRange<CGFloat>, aspect: Float) {
        guard !points.isEmpty else { return }
        // 上面离标题、下面离文字，和两边一样留一点空。
        let low = Float(clear.lowerBound) + 0.02, high = Float(clear.upperBound) - 0.035
        let up = SIMD3<Float>(0, cos(elevation), -sin(elevation)), back = SIMD3<Float>(0, sin(elevation), cos(elevation))
        let slope = tan(camera.camera.fieldOfViewInDegrees * .pi / 360)
        var target = points.reduce(.zero, +) / Float(points.count), distance: Float = 2
        for turn in 0..<24 {
            // 前一半定远近，后一半只挪位置。
            let isMoving = turn >= 12 && center != nil
            if turn == 12, center == nil { break }
            let points = isMoving ? center! : points
            // 画面上的位置：横竖都是 -1…1。
            let seen = points.map { p -> SIMD2<Float> in
                let d = p - target, depth = max(distance - simd_dot(d, back), 0.1)
                return [d.x / (depth * slope * aspect), simd_dot(d, up) / (depth * slope)]
            }
            let least = seen.reduce(seen[0], simd_min), most = seen.reduce(seen[0], simd_max), middle = (least + most) / 2
            target.x += middle.x * distance * slope * aspect
            target += up * (middle.y - (1 - low - high)) * distance * slope
            if !isMoving { distance *= max((most.x - least.x) / 2 / 0.91, (most.y - least.y) / 2 / max(high - low, 0.05)) }
        }
        camera.look(at: target, from: target + back * distance, relativeTo: nil)
    }

    /// 一个圆台的轮廓点。
    static func rim(_ radius: Float, _ y: Float) -> [SIMD3<Float>] {
        (0..<24).map { let a = Float($0) / 24 * 2 * .pi; return [cos(a) * radius, y, sin(a) * radius] }
    }
}

/// 东西还没摆好时转着的圈，停在它将要出现的地方。
struct StageLoading: View {
    var clear: ClosedRange<CGFloat>
    var body: some View {
        GeometryReader { space in
            ProgressView()
                .controlSize(.large)
                .position(x: space.size.width / 2, y: space.size.height * (clear.lowerBound + clear.upperBound) / 2)
        }
        .accessibilityLabel("正在加载")
        .transition(.opacity)
    }
}
