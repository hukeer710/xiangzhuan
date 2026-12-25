import Foundation

/// 打香篆的九个步骤，以及每一步完成了多少。
///
/// 四种手势：
/// - **做活**（拨灰、压灰、扫沿、填粉、刮平）：手真的碰到哪里才算哪里，进度由灰面和香粉的实际样子算出来
/// - **拉**（置篆、起篆）：进度跟着手指走，松手时拉过一半就完成，否则弹回去
/// - **敲**：敲够次数就完成
/// - **停**（点香）：线香要在香篆起头停住一会儿，移开会退回去
///
/// 这里只管进度，不管灰和粉怎么变；那些由界面层的 `RitualTable` 算好，再把 0...1 的比例交给它。
public struct Ritual: Equatable, Sendable {
    public enum Step: Int, CaseIterable, Sendable {
        /// 松灰：用香箸把板结的灰拨松。
        case loosenAsh
        /// 压灰：用灰押把灰面压平。
        case pressAsh
        /// 扫沿：用羽尘扫净炉口的浮灰。
        case sweepRim
        /// 置篆：放下模具。
        case placeMold
        /// 填粉：用香匙顺着纹路撒香粉。
        case pourPowder
        /// 刮平：用香铲把粉推进槽里，多的推出去。
        case levelPowder
        /// 轻敲：让香粉和模具松开。
        case tapMold
        /// 起篆：提起模具。
        case liftMold
        /// 点香：用线香引燃香篆的起头。
        case lightIncense
        /// 都做完，香已经点着。
        case ready

        public var gesture: Gesture? {
            switch self {
            case .loosenAsh, .pressAsh, .sweepRim, .pourPowder, .levelPowder: .work
            case .placeMold, .liftMold: .pull
            case .tapMold: .tap
            case .lightIncense: .hold
            case .ready: nil
            }
        }

        /// 用户要动手做的步骤，不含最后的 `ready`。
        public static let handmade = allCases.filter { $0 != .ready }
    }

    public enum Gesture: Sendable {
        case work
        case pull
        case tap
        case hold
    }

    /// 一次操作带来的变化，界面层据此决定震动强弱。
    public enum Event: Equatable, Sendable {
        case none
        case progressed
        case springBack
        case completed(Step)
    }

    /// 拉的手势，松手时超过这个比例就算完成。
    public static let pullThreshold = 0.5
    /// 模具要敲几下。
    public static let tapsNeeded = 3
    /// 小数累加的误差：0.1 加十次是 0.9999999，也算满。
    private static let tolerance = 1e-9

    public private(set) var step: Step = .loosenAsh
    /// 当前这一步的进度，0...1。
    public private(set) var stepProgress: Double = 0

    public init() {}

    public var isReady: Bool { step == .ready }

    /// 做活：做到了 `fraction`。只进不退。
    @discardableResult
    public mutating func work(to fraction: Double) -> Event {
        guard step.gesture == .work else { return .none }
        return raise(to: fraction)
    }

    /// 敲一下。
    @discardableResult
    public mutating func tap() -> Event {
        guard step.gesture == .tap else { return .none }
        return raise(to: stepProgress + 1 / Double(Self.tapsNeeded))
    }

    /// 停：正增负减，减到 0 为止。
    @discardableResult
    public mutating func hold(by amount: Double) -> Event {
        guard step.gesture == .hold else { return .none }
        if amount > 0 { return raise(to: stepProgress + amount) }
        stepProgress = max(0, stepProgress + amount)
        return .none
    }

    /// 拉：进度直接设成手指拉到的位置。
    @discardableResult
    public mutating func pull(to fraction: Double) -> Event {
        guard step.gesture == .pull else { return .none }
        let clamped = min(max(fraction, 0), 1)
        guard clamped != stepProgress else { return .none }
        stepProgress = clamped
        return .progressed
    }

    /// 拉：松手。
    @discardableResult
    public mutating func releasePull() -> Event {
        guard step.gesture == .pull else { return .none }
        if stepProgress >= Self.pullThreshold { return complete() }
        guard stepProgress > 0 else { return .none }
        stepProgress = 0
        return .springBack
    }

    /// 快速打篆：不管是哪种手势，把当前这一步往前推 `amount`（占这一步的比例），满了就进入下一步。
    /// 界面层按时间一点点调用，各步就会像有人在做一样依次动起来。
    @discardableResult
    public mutating func advance(by amount: Double) -> Event {
        guard step != .ready, amount > 0 else { return .none }
        return raise(to: stepProgress + amount)
    }

    private mutating func raise(to fraction: Double) -> Event {
        guard fraction > stepProgress else { return .none }
        stepProgress = min(1, fraction)
        return stepProgress >= 1 - Self.tolerance ? complete() : .progressed
    }

    private mutating func complete() -> Event {
        let finished = step
        step = Step(rawValue: step.rawValue + 1) ?? .ready
        stepProgress = 0
        return .completed(finished)
    }
}
