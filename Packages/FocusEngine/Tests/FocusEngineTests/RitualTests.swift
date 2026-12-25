import Testing
@testable import FocusEngine

@Suite("打香篆步骤")
struct RitualTests {
    /// 一路做到 `step`。
    private func ritual(at step: Ritual.Step) -> Ritual {
        var r = Ritual()
        while r.step != step { r.advance(by: 1) }
        return r
    }

    @Test func 步骤顺序和真的打香篆一样() {
        #expect(Ritual.Step.handmade == [
            .loosenAsh, .pressAsh, .sweepRim, .placeMold, .pourPowder, .levelPowder, .tapMold, .liftMold, .lightIncense,
        ])
    }

    @Test func 做活_做满了才进入下一步() {
        var r = Ritual()
        #expect(r.work(to: 0.6) == .progressed)
        #expect(r.step == .loosenAsh)
        #expect(r.work(to: 1) == .completed(.loosenAsh))
        #expect(r.step == .pressAsh)
        #expect(r.stepProgress == 0)
    }

    @Test func 做活_只进不退() {
        var r = Ritual()
        r.work(to: 0.6)
        #expect(r.work(to: 0.4) == .none)
        #expect(r.stepProgress == 0.6)
    }

    @Test func 每种步骤只认自己的手势() {
        var pull = ritual(at: .placeMold)
        #expect(pull.work(to: 1) == .none)
        #expect(pull.tap() == .none)
        #expect(pull.hold(by: 1) == .none)
        #expect(pull.step == .placeMold)
        var work = Ritual()
        #expect(work.pull(to: 1) == .none)
        #expect(work.releasePull() == .none)
    }

    @Test func 拉过一半松手就完成() {
        var r = ritual(at: .placeMold)
        r.pull(to: 0.7)
        #expect(r.releasePull() == .completed(.placeMold))
        #expect(r.step == .pourPowder)
    }

    @Test func 拉得不够松手弹回() {
        var r = ritual(at: .liftMold)
        r.pull(to: 0.3)
        #expect(r.releasePull() == .springBack)
        #expect(r.step == .liftMold)
        #expect(r.stepProgress == 0)
    }

    @Test func 敲三下松开模具() {
        var r = ritual(at: .tapMold)
        #expect(r.tap() == .progressed)
        #expect(r.tap() == .progressed)
        #expect(r.tap() == .completed(.tapMold))
        #expect(r.step == .liftMold)
    }

    @Test func 点香_移开会退回去_停够才点着() {
        var r = ritual(at: .lightIncense)
        r.hold(by: 0.6)
        r.hold(by: -0.4)
        #expect(abs(r.stepProgress - 0.2) < 1e-9)
        r.hold(by: -1)
        #expect(r.stepProgress == 0)
        r.hold(by: 0.7)
        #expect(r.hold(by: 0.3) == .completed(.lightIncense))
        #expect(r.isReady)
        #expect(r.hold(by: 1) == .none)
        #expect(r.advance(by: 1) == .none)
    }

    @Test func 快速打篆_依次推进各步() {
        var ritual = Ritual()
        var completed: [Ritual.Step] = []
        for _ in 0..<90 {
            if case let .completed(step) = ritual.advance(by: 0.1) { completed.append(step) }
        }
        #expect(completed == Ritual.Step.handmade)
        #expect(ritual.isReady)
        #expect(ritual.advance(by: 0.5) == .none)
    }

    @Test func 快速打篆_可以从手动做了一半的地方接着来() {
        var ritual = ritual(at: .placeMold)
        ritual.pull(to: 0.3)     // 模具拉到一半没松手
        #expect(ritual.advance(by: 0.7) == .completed(.placeMold))
        #expect(ritual.step == .pourPowder)
    }

    @Test func 快速打篆解锁条件() {
        #expect(!Unlocks.isQuickRitualUnlocked(Practice(completed: 9, handmade: 2)))
        #expect(Unlocks.isQuickRitualUnlocked(Practice(completed: 3, handmade: 3)))
    }
}
