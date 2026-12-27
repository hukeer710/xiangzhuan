import SwiftUI
import UIKit

/// 加载时盖住整个屏幕：只有 logo 的线条，从左边画进来，绕一个 S，再从右边流走。
///
/// 要么不放，要放就放完：很快就好的，线条不出来；出来了，就画完整再走。
struct LogoLoading: View {
    var isReady: Bool
    /// 开始退场，后面的画面露出来了。
    @Binding var isOpen: Bool
    /// 纸上用墨色的线，不然是深底浅线。
    var isPaper: Bool
    /// 先等这么久，还没好才放线条。
    var grace: TimeInterval
    @State private var showsLines: Bool
    @State private var isDrawn = false
    @State private var isGone = false

    /// 退场多久以后画面就看得清了。
    static let leaving: TimeInterval = 0.8

    init(isReady: Bool, isOpen: Binding<Bool>, isPaper: Bool, grace: TimeInterval) {
        (self.isReady, self.isPaper, self.grace) = (isReady, isPaper, grace)
        _isOpen = isOpen
        _showsLines = State(initialValue: grace == 0)
    }

    /// 和印章页那张纸在灯下的明暗一样，退场时接得上。
    private static let paper = LinearGradient(stops: (0...20).map { i in
        let y = Double(i) / 20, light = exp(-pow((y - 0.49) / 0.17, 2))
        return .init(color: Color(red: 0.795 + 0.095 * light, green: 0.708 + 0.088 * light, blue: 0.586 + 0.073 * light), location: y)
    }, startPoint: .top, endPoint: .bottom)

    var body: some View {
        if !isGone {
            ZStack {
                Group { if isPaper { Self.paper } else { Color("LaunchBackground") } }.opacity(isOpen ? 0 : 1)
                if showsLines {
                    LogoLines(color: isPaper ? UIColor(red: 0.19, green: 0.13, blue: 0.09, alpha: 0.85) : UIColor(red: 0.95, green: 0.91, blue: 0.85, alpha: 0.9), isLeaving: isOpen) { isDrawn = true }
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(!isOpen)
            .accessibilityElement()
            .accessibilityLabel("正在加载")
            .task {
                guard !showsLines else { return }
                try? await Task.sleep(for: .seconds(grace))
                if !isOpen { showsLines = true }
            }
            .onChange(of: isReady, initial: true) { leave() }
            .onChange(of: isDrawn) { leave() }
        }
    }

    private func leave() {
        guard isReady, !isOpen, isDrawn || !showsLines else { return }
        withAnimation(showsLines ? .easeInOut(duration: 0.6).delay(0.2) : .easeOut(duration: 0.25)) {
            isOpen = true
        } completion: {
            isGone = true
        }
    }
}

extension View {
    /// 没好之前整个屏幕只有 logo 的线条。
    /// - Parameter grace: 可能很快就好的，先等这么久，还没好才放线条。
    func logoLoading(until isReady: Bool, isOpen: Binding<Bool>, isPaper: Bool = false, grace: TimeInterval = 0) -> some View {
        accessibilityHidden(!isOpen.wrappedValue).overlay { LogoLoading(isReady: isReady, isOpen: isOpen, isPaper: isPaper, grace: grace) }
    }
}

/// logo 那条带子，用几根细线画出来。
///
/// 动画交给系统的绘图进程，App 自己忙着加载时也不会卡。
struct LogoLines: UIViewRepresentable {
    var color: UIColor
    var isLeaving: Bool
    /// 整条画完了。
    var onDrawn: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> LogoLinesView { LogoLinesView(color: color, isStill: reduceMotion, onDrawn: onDrawn) }
    func updateUIView(_ view: LogoLinesView, context: Context) { if isLeaving { view.leave() } }
}

final class LogoLinesView: UIView {
    private let color: UIColor
    private let isStill: Bool
    private let onDrawn: () -> Void
    private var lines: [CAShapeLayer] = []
    private var hasLeft = false
    /// 线条走得快，60 帧会看出一跳一跳，用上高刷新率的屏幕。
    private static let smooth = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)

    init(color: UIColor, isStill: Bool, onDrawn: @escaping () -> Void) {
        (self.color, self.isStill, self.onDrawn) = (color, isStill, onDrawn)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        if lines.isEmpty { draw() }
        // 和屏幕一样宽，两头正好出画。
        let side = bounds.width
        var place = CGAffineTransform(translationX: 0, y: bounds.height * 0.46 - side / 2).scaledBy(x: side, y: side)
        for (i, line) in lines.enumerated() { line.path = Self.strands[i % Self.strands.count].copy(using: &place) }
    }

    /// 从左往右画进来；还没好的话，一段亮光沿着线慢慢流过去。
    private func draw() {
        let now = CACurrentMediaTime()
        // 这时屏幕里的部分都画到了，只剩右边画外的一小截。静止的线条也停一下，不要一闪就没。
        DispatchQueue.main.asyncAfter(deadline: .now() + (isStill ? 0.6 : 1.4)) { [onDrawn] in onDrawn() }
        func add(_ opacity: Float) -> CAShapeLayer {
            let line = CAShapeLayer()
            line.strokeColor = color.cgColor
            line.fillColor = nil
            line.lineWidth = 1.5
            line.lineJoin = .round
            line.lineCap = .round
            line.opacity = opacity
            layer.addSublayer(line)
            lines.append(line)
            return line
        }
        for i in Self.strands.indices {
            let line = add(isStill ? 1 : 0.75)
            if isStill { continue }
            let draw = CABasicAnimation(keyPath: "strokeEnd")
            draw.fromValue = 0
            draw.duration = 1.5
            draw.preferredFrameRateRange = Self.smooth
            // 几根线前后错开一点，头上不是齐的。
            draw.beginTime = now + Double(i) * 0.03
            draw.fillMode = .backwards
            // 起笔就在走，收笔慢慢停。
            draw.timingFunction = .init(controlPoints: 0.35, 0.15, 0.35, 1)
            line.add(draw, forKey: "draw")
        }
        guard !isStill else { return }
        for i in Self.strands.indices {
            let line = add(1)
            line.strokeEnd = 0
            func run(_ key: String, _ values: [Double]) -> CAKeyframeAnimation {
                let run = CAKeyframeAnimation(keyPath: key)
                run.values = values
                run.keyTimes = [0, 0.25, 0.75, 1]
                return run
            }
            let light = CAAnimationGroup()
            light.animations = [run("strokeStart", [0, 0, 0.67, 1]), run("strokeEnd", [0, 0.33, 1, 1])]
            light.duration = 2.4
            light.beginTime = now + 1.6 + Double(i) * 0.05
            light.preferredFrameRateRange = Self.smooth
            light.repeatCount = .infinity
            line.add(light, forKey: "light")
        }
    }

    func leave() {
        guard !hasLeft else { return }
        hasLeft = true
        func change(_ target: CALayer, _ key: String, from: Any, to: Any, _ duration: TimeInterval) {
            let change = CABasicAnimation(keyPath: key)
            (change.fromValue, change.toValue) = (from, to)
            change.duration = duration
            change.preferredFrameRateRange = Self.smooth
            change.timingFunction = .init(name: .easeInEaseOut)
            change.fillMode = .forwards
            change.isRemovedOnCompletion = false
            target.add(change, forKey: "leave." + key)
        }
        change(layer, "opacity", from: 1, to: 0, isStill ? 0.3 : 0.7)
        guard !isStill else { return }
        // 尾巴跟着走，从右边出去；流着的光先熄掉。
        for line in lines.prefix(Self.strands.count) { change(line, "strokeStart", from: 0, to: 1, 0.7) }
        for light in lines.dropFirst(Self.strands.count) { change(light, "opacity", from: 1, to: 0, 0.15) }
    }

    // MARK: - 线条

    /// 带子的中线，照着 App 图标描的，图标的边长是 1。前两个数是位置，第三个是这里有多宽：弯急的地方收窄，内侧才不会折出尖角。
    private static let spine: [SIMD3<Double>] = [
        [-0.1489, 0.7378, 1.00], [-0.0852, 0.6932, 1.00], [-0.0219, 0.6479, 1.00], [0.0410, 0.6021, 1.00], [0.1051, 0.5579, 1.00], [0.1722, 0.5184, 1.00],
        [0.2416, 0.4833, 1.00], [0.3126, 0.4512, 0.99], [0.3838, 0.4205, 0.96], [0.4552, 0.3880, 0.89], [0.5236, 0.3531, 0.81], [0.5931, 0.3139, 0.76],
        [0.6512, 0.2672, 0.75], [0.7061, 0.2015, 0.74], [0.6794, 0.1169, 0.74], [0.5906, 0.1095, 0.74], [0.5183, 0.1275, 0.76], [0.4469, 0.1621, 0.80],
        [0.3869, 0.2151, 0.87], [0.3735, 0.2976, 0.94], [0.4194, 0.3653, 0.99], [0.4744, 0.4184, 1.00], [0.5304, 0.4735, 1.00], [0.5740, 0.5385, 1.00],
        [0.5970, 0.6138, 0.99], [0.5964, 0.6926, 0.96], [0.5737, 0.7676, 0.91], [0.5307, 0.8338, 0.86], [0.4663, 0.8804, 0.84], [0.3910, 0.9012, 0.84],
        [0.3076, 0.8684, 0.84], [0.3072, 0.7793, 0.84], [0.3672, 0.7241, 0.84], [0.4328, 0.6847, 0.85], [0.5048, 0.6531, 0.89], [0.5754, 0.6213, 0.94],
        [0.6469, 0.5901, 0.98], [0.7185, 0.5600, 1.00], [0.7907, 0.5306, 1.00], [0.8625, 0.5009, 1.00], [0.9341, 0.4703, 1.00], [1.0052, 0.4386, 1.00],
        [1.0756, 0.4055, 1.00], [1.1454, 0.3711, 1.00],
    ]

    /// 七根线绕着中线慢慢拧过去，合起来是带子的宽度。
    private static let strands: [CGPath] = {
        // 三次 B 样条：弯曲的程度也是连着变的，看不出一段一段。
        let steps = 16
        let line = (0..<(spine.count - 3) * steps).map { i -> SIMD3<Double> in
            let t = Double(i % steps) / Double(steps), k = i / steps, r = 1 - t
            let near = (3 * t * t * t - 6 * t * t + 4) * spine[k + 1] + (3 * r * r * r - 6 * r * r + 4) * spine[k + 2]
            return (r * r * r * spine[k] + near + t * t * t * spine[k + 3]) / 6
        }
        return (0..<7).map { strand in
            let points = line.indices.map { i -> CGPoint in
                let along = line[min(i + 1, line.count - 1)] - line[max(i - 1, 0)], length = (along.x * along.x + along.y * along.y).squareRoot()
                let turn = Double(strand) / 7 * 2 * .pi + Double(i) / Double(line.count) * 5
                let aside = 0.054 * line[i].z * sin(turn) / length
                return CGPoint(x: line[i].x - along.y * aside, y: line[i].y + along.x * aside)
            }
            let path = CGMutablePath()
            path.addLines(between: points)
            return path
        }
    }()
}
