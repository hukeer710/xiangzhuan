import SwiftUI
import UIKit

/// 加载时盖住整个屏幕：只有 logo 的线条，从左边画进来，绕一个 S，好了就从右边流走。
struct LogoLoading: View {
    var isReady: Bool
    /// 纸上用墨色的线，不然是深底浅线。
    var isPaper = false
    @State private var began = Date.now
    @State private var exit: LogoLines.Exit?
    @State private var isGone = false

    /// 好了以后多久画面就看得清了。
    static let leaving: TimeInterval = 0.8

    /// 和印章页那张纸在灯下的明暗一样，退场时接得上。
    private static let paper = LinearGradient(stops: (0...20).map { i in
        let y = Double(i) / 20, light = exp(-pow((y - 0.49) / 0.17, 2))
        return .init(color: Color(red: 0.795 + 0.095 * light, green: 0.708 + 0.088 * light, blue: 0.586 + 0.073 * light), location: y)
    }, startPoint: .top, endPoint: .bottom)

    var body: some View {
        if !isGone {
            ZStack {
                Group { if isPaper { Self.paper } else { Color("LaunchBackground") } }.opacity(exit == nil ? 1 : 0)
                LogoLines(color: isPaper ? UIColor(red: 0.19, green: 0.13, blue: 0.09, alpha: 0.85) : UIColor(red: 0.95, green: 0.91, blue: 0.85, alpha: 0.9), exit: exit)
            }
            .ignoresSafeArea()
            .allowsHitTesting(!isReady)
            .accessibilityElement()
            .accessibilityLabel("正在加载")
            .onChange(of: isReady, initial: true) { _, ready in
                guard ready, exit == nil else { return }
                // 线条还没画出多少就好了，直接淡出，不让人多等。
                let isQuick = Date.now.timeIntervalSince(began) < 0.9
                withAnimation(isQuick ? .easeOut(duration: 0.3) : .easeInOut(duration: 0.6).delay(0.2)) {
                    exit = isQuick ? .fade : .flow
                } completion: {
                    isGone = true
                }
            }
        }
    }
}

extension View {
    /// 没好之前整个屏幕只有 logo 的线条。
    func logoLoading(until isReady: Bool, isPaper: Bool = false) -> some View {
        accessibilityHidden(!isReady).overlay { LogoLoading(isReady: isReady, isPaper: isPaper) }
    }
}

/// logo 那条带子，用几根细线画出来。
///
/// 动画交给系统的绘图进程，App 自己忙着加载时也不会卡。
struct LogoLines: UIViewRepresentable {
    enum Exit { case fade, flow }
    var color: UIColor
    var exit: Exit?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> LogoLinesView { LogoLinesView(color: color, isStill: reduceMotion) }
    func updateUIView(_ view: LogoLinesView, context: Context) { if let exit { view.leave(exit) } }
}

final class LogoLinesView: UIView {
    private let color: UIColor
    private let isStill: Bool
    private var lines: [CAShapeLayer] = []
    private var hasLeft = false

    init(color: UIColor, isStill: Bool) {
        (self.color, self.isStill) = (color, isStill)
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
        func add(_ opacity: Float) -> CAShapeLayer {
            let line = CAShapeLayer()
            line.strokeColor = color.cgColor
            line.fillColor = nil
            line.lineWidth = 1.5
            line.lineJoin = .round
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
            draw.duration = 1.4
            // 几根线前后错开一点，头上不是齐的。
            draw.beginTime = now + Double(i) * 0.03
            draw.fillMode = .backwards
            draw.timingFunction = .init(name: .easeInEaseOut)
            line.add(draw, forKey: "draw")
        }
        guard !isStill else { return }
        for _ in Self.strands.indices {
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
            light.duration = 2.2
            light.beginTime = now + 1.6
            light.repeatCount = .infinity
            line.add(light, forKey: "light")
        }
    }

    func leave(_ exit: LogoLines.Exit) {
        guard !hasLeft else { return }
        hasLeft = true
        let isFlowing = exit == .flow && !isStill
        func change(_ target: CALayer, _ key: String, from: Any, to: Any, _ duration: TimeInterval) {
            let change = CABasicAnimation(keyPath: key)
            (change.fromValue, change.toValue) = (from, to)
            change.duration = duration
            change.timingFunction = .init(name: .easeInEaseOut)
            change.fillMode = .forwards
            change.isRemovedOnCompletion = false
            target.add(change, forKey: "leave." + key)
        }
        change(layer, "opacity", from: 1, to: 0, isFlowing ? 0.7 : 0.3)
        guard isFlowing else { return }
        // 尾巴跟着走，从右边出去；流着的光先熄掉。
        for line in lines.prefix(Self.strands.count) { change(line, "strokeStart", from: 0, to: 1, 0.7) }
        for light in lines.dropFirst(Self.strands.count) { change(light, "opacity", from: 1, to: 0, 0.15) }
    }

    // MARK: - 线条

    /// 从 App 图标上描下来的带子中线，图标的边长是 1。
    private static let spine: [SIMD2<Double>] = [
        [-0.086, 0.692], [-0.028, 0.653], [0.029, 0.612], [0.086, 0.570], [0.146, 0.534], [0.208, 0.501], [0.271, 0.470], [0.335, 0.441],
        [0.400, 0.414], [0.464, 0.384], [0.525, 0.350], [0.585, 0.314], [0.641, 0.271], [0.688, 0.220], [0.704, 0.157], [0.657, 0.115],
        [0.588, 0.116], [0.520, 0.134], [0.457, 0.164], [0.401, 0.206], [0.373, 0.266], [0.395, 0.330], [0.441, 0.382], [0.491, 0.432],
        [0.536, 0.486], [0.573, 0.545], [0.594, 0.612], [0.593, 0.682], [0.577, 0.750], [0.542, 0.810], [0.492, 0.859], [0.429, 0.889],
        [0.361, 0.892], [0.307, 0.855], [0.308, 0.790], [0.354, 0.739], [0.413, 0.701], [0.476, 0.668], [0.539, 0.637], [0.603, 0.609],
        [0.667, 0.581], [0.732, 0.555], [0.797, 0.528], [0.862, 0.501], [0.927, 0.473], [0.991, 0.445], [1.055, 0.415], [1.076, 0.405],
    ]

    /// 七根线绕着中线慢慢拧过去，合起来是带子的宽度。
    private static let strands: [CGPath] = {
        // 中线先连成顺滑的曲线。
        var line: [SIMD2<Double>] = []
        for i in 0..<spine.count - 1 {
            let a = spine[max(i - 1, 0)], b = spine[i], c = spine[i + 1], d = spine[min(i + 2, spine.count - 1)]
            for step in 0..<6 {
                let t = Double(step) / 6
                let linear = (c - a) * t, square = (2 * a - 5 * b + 4 * c - d) * t * t, cube = (3 * b - a - 3 * c + d) * t * t * t
                line.append(0.5 * (2 * b + linear + square + cube))
            }
        }
        let count = Double(line.count)
        return (0..<7).map { strand in
            let points = line.indices.map { i -> CGPoint in
                let along = line[min(i + 1, line.count - 1)] - line[max(i - 1, 0)], length = (along.x * along.x + along.y * along.y).squareRoot()
                let aside = 0.054 * sin(Double(strand) / 7 * 2 * .pi + Double(i) / count * 7.5) / length
                return CGPoint(x: line[i].x - along.y * aside, y: line[i].y + along.x * aside)
            }
            let path = CGMutablePath()
            path.addLines(between: points)
            return path
        }
    }()
}
