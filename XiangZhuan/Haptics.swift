import FocusEngine
import UIKit

/// 打香篆的震动反馈。
///
/// 只有碰到东西的那一刻才震：灰一小片一小片地塌、铲子磕到一点粉、模具落下。
/// 不用持续的震动，那样手机会一直嗡嗡响，盖过了手上的事。
@MainActor
final class Haptics {
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    /// 攒够一次就轻轻碰一下。
    private var due: Double = 0

    /// 拉的过程中，轻轻地一下一下。
    func tick() { light.impactOccurred(intensity: 0.3) }
    /// 拉得不够，模具弹回去。
    func springBack() { soft.impactOccurred(intensity: 0.5) }
    /// 模具压到香灰上：灰是软的，所以沉而不脆。
    func thud() { soft.impactOccurred(intensity: 0.7) }
    /// 敲模具：脆的一下。
    func knock() { rigid.impactOccurred(intensity: 0.45) }
    /// 一步完成：轻轻一点。
    func stepDone() { soft.impactOccurred(intensity: 0.4) }
    /// 香点着了。
    func lit() { soft.impactOccurred(intensity: 0.6) }

    /// 每帧调用。`effort` 是手使了多少劲，0 = 停着。
    /// 扫炉沿的羽毛、落下的香粉都轻得没有手感，不震。
    func rub(_ step: Ritual.Step, effort: Double, _ dt: Double) {
        /// (使足劲时每秒几下, 每下多重)
        let feel: (rate: Double, intensity: Double)? = switch step {
        case .loosenAsh: (6, 0.28)
        case .pressAsh: (4, 0.30)
        case .levelPowder: (5, 0.24)
        default: nil
        }
        guard let feel, effort > 0.05 else { return due = 0 }
        due += dt * feel.rate * (0.3 + 0.7 * effort)
        guard due >= 1 else { return }
        // 间隔和轻重都不齐，像真的碰到东西，不像马达。
        due = .random(in: -0.4...0.4)
        soft.impactOccurred(intensity: feel.intensity * (0.6 + 0.4 * effort) * .random(in: 0.75...1.15))
    }
}
