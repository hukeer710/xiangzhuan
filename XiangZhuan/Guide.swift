import FocusEngine
import IncenseGeometry
import SwiftUI

/// 新手引导走到哪儿了，记在本机。首页不拦人，第一次打香篆时才开始，亲手点燃第一炉香就结束。
enum GuideStage: Int {
    /// 每一步有一只手示范。中途放弃了，下次接着示范。
    case ritual
    /// 点香之前讲过规则了，还差点燃。
    case light
    case finished
}

/// 新手引导盖在炉子上的一层：每一步有一只手示范，点香之前讲一次规则。
struct GuideLayer: View {
    @Binding var stage: GuideStage
    /// 炉子占的地方到哪里为止；示范的手不会画到下面的字上。
    var panelStart: CGFloat
    /// 规则看完了，该问通知权限了。
    var onRules: () -> Void
    @Environment(FocusModel.self) private var focus

    /// 正在讲规则，这时炉子不接触摸。
    static func isTalking(_ stage: GuideStage, _ focus: FocusModel) -> Bool {
        focus.phase == .ritual && stage == .ritual && focus.ritual.step == .lightIncense
    }

    var body: some View {
        ZStack {
            if Self.isTalking(stage, focus) {
                RulesCard { stage = .light; onRules() }
            } else if focus.phase == .ritual {
                RitualHint(step: focus.ritual.step, isTouched: focus.isHandOn, table: focus.table, scene: focus.scene)
                    .mask(alignment: .top) { Rectangle().frame(height: max(panelStart, 0)) }
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.3), value: stage)
        .animation(.easeInOut(duration: 0.3), value: focus.phase)
    }
}

/// 点燃就开始计时了，所以在这之前说清楚离开会怎样。
private struct RulesCard: View {
    var onDone: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.66).contentShape(.rect).onTapGesture {}.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Gap.block) {
                VStack(alignment: .leading, spacing: Gap.tight) {
                    Text("点燃后开始计时").font(TextLevel.title.font)
                    Text(rules).font(TextLevel.note.font).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Button("知道了", action: onDone)
                    .fontWeight(.semibold)
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(Gap.block)
            .frame(maxWidth: 420)
            .background(Color(red: 0.15, green: 0.125, blue: 0.105), in: .rect(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.1)) }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .padding(.horizontal, Gap.block)
            .padding(.bottom, 60)
        }
        .transition(.opacity)
    }

    private var rules: String {
        "切到其他 App 超过 15 秒，香会熄灭，离开时会有通知提醒。"
            + (PasscodeCheck.isPasscodeSet ? "锁屏不受影响。" : "这台手机没有锁屏密码，锁屏超过 15 秒也会熄灭。")
    }
}

/// 一只手在炉子上示范这一步怎么做。手一碰屏幕就收起来，停下一阵还没做完，再出来。
private struct RitualHint: View {
    var step: Ritual.Step
    var isTouched: Bool
    let table: RitualTable
    let scene: IncenseScene
    @State private var began: Date?
    /// 刚示范过的一步。换了一步马上示范，同一步里停下来的多等一会儿。
    @State private var shown: Ritual.Step?
    @Environment(\.accessibilityReduceMotion) private var isStill

    private struct Moment: Equatable { var step: Ritual.Step, isTouched: Bool }

    var body: some View {
        GeometryReader { space in
            if let began, !isTouched {
                TimelineView(.animation(paused: isStill)) { time in
                    let motion = HintMotion(step: step, table: table) { scene.screenPoint(of: $0, in: space.size) }
                    let t = isStill ? 0.5 : time.date.timeIntervalSince(began).truncatingRemainder(dividingBy: motion.seconds + 0.5) / motion.seconds
                    hand(motion, at: t)
                }
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: Moment(step: step, isTouched: isTouched)) {
            withAnimation(.easeOut(duration: 0.2)) { began = nil }
            guard !isTouched, step != .ready else { return }
            try? await Task.sleep(for: .seconds(shown == step ? 3 : 0.9))
            guard !Task.isCancelled else { return }
            shown = step
            withAnimation(.easeIn(duration: 0.3)) { began = .now }
        }
    }

    @ViewBuilder private func hand(_ motion: HintMotion, at t: Double) -> some View {
        // 走完以后淡出，再从头来。
        let fade = t <= 1 ? min(t / 0.08, 1) : max(0, 1 - (t - 1) * motion.seconds / 0.3)
        let now = min(t, 1), point = motion.point(now), press = motion.press(now)
        // 刚走过的一段，画在真正做活的地方：拿着工具时是工具尖端，在手指上方一点。
        if motion.leavesTrail {
            let from = isStill ? 0 : max(0, now - 0.22), to = isStill ? 1 : now
            Path { path in
                for i in 0...24 {
                    let p = motion.mark(from + (to - from) * Double(i) / 24)
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
            }
            .stroke(.orange.opacity(0.75 * fade), style: .init(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
        if motion.isHeld {
            Circle().fill(.orange).stroke(.white, lineWidth: 1.5).frame(width: 11, height: 11).opacity(fade).position(motion.mark(now))
        }
        Circle()
            .stroke(.white.opacity(0.9), lineWidth: 2.5)
            .background(.white.opacity(0.25), in: .circle)
            .frame(width: 34, height: 34)
            .scaleEffect(1.5 - 0.5 * press)
            .opacity(press * fade)
            .position(point)
        Image(systemName: "hand.point.up.left.fill")
            .font(.system(size: 40))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 5, y: 2)
            // 指尖在图案的左上角，对准手指按着的地方。
            .offset(x: 17, y: 19)
            .scaleEffect(1.12 - 0.12 * press, anchor: .topLeading)
            .opacity(fade)
            .position(point)
    }
}

/// 示范时手指在屏幕上怎么走。做活的几步按工具尖端该到的地方算，照着做就对。
@MainActor private struct HintMotion {
    let step: Ritual.Step
    let table: RitualTable
    /// 灰面那个高度上的一点，在屏幕的哪里。
    let place: (SIMD2<Float>) -> CGPoint

    /// 走一遍多久。
    var seconds: Double {
        switch step {
        case .tapMold: 2.1
        case .placeMold, .liftMold: 1.7
        case .lightIncense: 2.8
        default: 3
        }
    }

    var leavesTrail: Bool { step != .tapMold }

    /// 手里拿着工具，做活的是尖端。
    var isHeld: Bool {
        switch step {
        case .loosenAsh, .pourPowder, .levelPowder, .lightIncense: true
        default: false
        }
    }

    /// 真正做活的地方。
    func mark(_ t: Double) -> CGPoint {
        let p = point(t)
        return isHeld ? CGPoint(x: p.x, y: p.y - IncenseSceneView.tipOffset) : p
    }

    /// 按下去几成，0...1。
    func press(_ t: Double) -> Double {
        guard step == .tapMold else { return 1 }
        // 三下，每下都落下去再抬起来。
        return pow(max(0, sin(t * 3 * 2 * .pi - .pi / 2)), 0.6)
    }

    func point(_ t: Double) -> CGPoint {
        let s = Float(t), eased = t * t * (3 - 2 * t)
        switch step {
        case .loosenAsh:
            // 左右来回拨，一边从远处挪到近处。
            return held(SIMD2(0.062 * sin(s * 5 * .pi), -0.045 + 0.09 * s))
        case .pressAsh, .sweepRim:
            // 沿着靠近自己的转盘边，从左往右拨。
            let angle = Float.pi * (0.80 - 0.60 * Float(eased))
            return place(SIMD2(cos(angle), sin(angle)) * 0.138)
        case .placeMold: return pulled(by: -110 + 220 * eased)
        case .liftMold: return pulled(by: 110 - 220 * eased)
        case .pourPowder: return held(table.turntable.toDesk(table.path.point(at: s * 0.3)))
        case .levelPowder: return held(table.turntable.toDesk(HandScript.scrape(s * 0.25, outline: table.outline)))
        case .tapMold: return place(.zero)
        case .lightIncense:
            // 先移过去，再停住。
            let k = Float(min(t / 0.4, 1)), near = table.sealHead
            return held(near + SIMD2(0.06, 0.05) * (1 - k * k * (3 - 2 * k)))
        case .ready: return .zero
        }
    }

    /// 工具尖端在 `p` 时手指的位置。
    private func held(_ p: SIMD2<Float>) -> CGPoint {
        let tip = place(p)
        return CGPoint(x: tip.x, y: tip.y + IncenseSceneView.tipOffset)
    }

    private func pulled(by y: Double) -> CGPoint {
        let middle = place(.zero)
        return CGPoint(x: middle.x, y: middle.y + y)
    }
}
