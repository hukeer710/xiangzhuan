import Foundation
import Testing
@testable import FocusEngine

/// 时间都从 t0 开始按秒偏移，读起来像时间线。
private let t0 = Date(timeIntervalSinceReferenceDate: 0)
private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }
private let minute: TimeInterval = 60

/// 打完香篆并在 t0 点燃的一次专注。
private func burningSession() -> FocusSession {
    var s = FocusSession()
    s.beginRitual()
    s.ignite(at: t0)
    return s
}

@Suite("基本流程")
struct BasicFlowTests {
    @Test func 打香篆后点燃进入燃烧() {
        var s = FocusSession()
        s.beginRitual()
        #expect(s.phase == .ritual)
        s.ignite(at: t0)
        #expect(s.phase == .burning(startedAt: t0, endsAt: at(25 * minute)))
    }

    @Test func 时刻比点燃早一瞬时剩余时间不超过整炉() {
        #expect(burningSession().remaining(at: at(-0.3)) == 25 * minute)
    }

    @Test func 没打香篆不能点燃() {
        var s = FocusSession()
        s.ignite(at: t0)
        #expect(s.phase == .idle)
    }

    @Test func 打香篆中途可以放弃() {
        var s = FocusSession()
        s.beginRitual()
        s.cancelRitual()
        #expect(s.phase == .idle)
    }

    @Test func 烧满25分钟完成() {
        var s = burningSession()
        s.tick(at: at(25 * minute - 1))
        #expect(s.result == nil)
        s.tick(at: at(25 * minute))
        #expect(s.result?.outcome == .completed)
        #expect(s.result?.burnedDuration == 25 * minute)
    }

    @Test func 进度和剩余时间() {
        let s = burningSession()
        #expect(s.progress(at: at(0)) == 0)
        #expect(s.progress(at: at(12.5 * minute)) == 0.5)
        #expect(s.remaining(at: at(5 * minute)) == 20 * minute)
    }

    @Test func 看完结果可以开始下一炉() {
        var s = burningSession()
        s.tick(at: at(25 * minute))
        s.reset()
        #expect(s.phase == .idle)
        s.beginRitual()
        #expect(s.phase == .ritual)
    }

    @Test func 燃烧中不能重新打香篆() {
        var s = burningSession()
        s.beginRitual()
        #expect(s.phase == .burning(startedAt: t0, endsAt: at(25 * minute)))
    }
}

@Suite("离开检测")
struct LeavingTests {
    @Test func 宽限期内回来继续燃烧且不扣时间() {
        var s = burningSession()
        s.didLeave(at: at(5 * minute))
        #expect(s.graceRemaining(at: at(5 * minute + 3)) == 12)
        s.didReturn(at: at(5 * minute + 9))
        #expect(s.phase == .burning(startedAt: t0, endsAt: at(25 * minute)))
    }

    @Test func 正好15秒回来不算超时() {
        var s = burningSession()
        s.didLeave(at: at(5 * minute))
        s.didReturn(at: at(5 * minute + 15))
        #expect(s.result == nil)
    }

    @Test func 超过15秒回来香熄灭() {
        var s = burningSession()
        s.didLeave(at: at(5 * minute))
        s.didReturn(at: at(5 * minute + 16))
        #expect(s.result?.outcome == .extinguished)
        // 熄灭时间记在宽限期用完的那一刻，不是回来的时刻。
        #expect(s.result?.endedAt == at(5 * minute + 15))
        #expect(s.progress(at: at(30 * minute)) == (5 * minute + 15) / (25 * minute))
    }

    @Test func 离开很久之后回来也是熄灭而不是完成() {
        var s = burningSession()
        s.didLeave(at: at(5 * minute))
        s.didReturn(at: at(60 * minute))
        #expect(s.result?.outcome == .extinguished)
    }

    @Test func 快烧完时切走且在宽限期内烧完算完成() {
        var s = burningSession()
        s.didLeave(at: at(25 * minute - 5))
        s.didReturn(at: at(25 * minute + 30))
        #expect(s.result?.outcome == .completed)
        #expect(s.result?.endedAt == at(25 * minute))
    }

    @Test func 锁屏撤回离开判定() {
        var s = burningSession()
        // 系统先报"进入后台"，再报"即将锁屏"。
        s.didLeave(at: at(5 * minute))
        s.didLock(at: at(5 * minute))
        #expect(s.phase == .burning(startedAt: t0, endsAt: at(25 * minute)))
        // 锁屏 3 分钟后回来，不熄灭。
        s.didReturn(at: at(8 * minute))
        #expect(s.result == nil)
    }

    @Test func 锁屏期间烧完回来算完成() {
        var s = burningSession()
        s.didLeave(at: at(5 * minute))
        s.didLock(at: at(5 * minute))
        s.didReturn(at: at(40 * minute))
        #expect(s.result?.outcome == .completed)
    }

    @Test func 宽限期用完之后才收到锁屏信号仍然熄灭() {
        var s = burningSession()
        s.didLeave(at: at(5 * minute))
        s.didLock(at: at(5 * minute + 20))
        #expect(s.result?.outcome == .extinguished)
    }

    @Test func 锁屏信号晚到10秒也能撤回() {
        var s = burningSession()
        s.didLeave(at: at(5 * minute))
        s.didLock(at: at(5 * minute + 10.2), signalDelay: 10.3)
        #expect(s.phase == .burning(startedAt: t0, endsAt: at(25 * minute)))
        s.tick(at: at(8 * minute))
        #expect(s.phase == .burning(startedAt: t0, endsAt: at(25 * minute)))
    }

    @Test func 切走超过宽限期才锁屏_信号晚到仍然熄灭() {
        var s = burningSession()
        s.didLeave(at: at(5 * minute))
        s.didLock(at: at(5 * minute + 26), signalDelay: 10.3)
        #expect(s.result?.outcome == .extinguished)
    }

    @Test func 没在燃烧时离开不受影响() {
        var s = FocusSession()
        s.beginRitual()
        s.didLeave(at: t0)
        s.didReturn(at: at(60))
        #expect(s.phase == .ritual)
    }
}

@Suite("锁屏顺序")
struct LockOrderTests {
    @Test func 先锁屏再进后台不算离开() {
        var s = burningSession()
        s.didLock(at: at(5 * minute))
        s.didLeave(at: at(5 * minute))
        #expect(s.phase == .burning(startedAt: t0, endsAt: at(25 * minute)))
        s.didReturn(at: at(10 * minute))
        #expect(s.result == nil)
    }

    @Test func 解锁回来后再切走照样算离开() {
        var s = burningSession()
        s.didLock(at: at(5 * minute))
        s.didLeave(at: at(5 * minute))
        s.didReturn(at: at(6 * minute))
        #expect(s.isScreenLocked == false)
        s.didLeave(at: at(7 * minute))
        s.didReturn(at: at(7 * minute + 30))
        #expect(s.result?.outcome == .extinguished)
    }

    @Test func 没在燃烧时锁屏不记录() {
        var s = FocusSession()
        s.beginRitual()
        s.didLock(at: t0)
        #expect(s.isScreenLocked == false)
    }
}

@Suite("存档")
struct PersistenceTests {
    @Test func 切走中被系统杀掉_恢复后判定熄灭() throws {
        var s = burningSession()
        s.didLeave(at: at(5 * minute))
        let data = try JSONEncoder().encode(s)
        var restored = try JSONDecoder().decode(FocusSession.self, from: data)
        #expect(restored == s)
        restored.didReturn(at: at(9 * minute))
        #expect(restored.result?.outcome == .extinguished)
    }
}

@Suite("划掉 App")
struct QuitTests {
    @Test func 烧到一半划掉香当场就灭() {
        var s = burningSession()
        s.didQuit(at: at(5 * minute))
        #expect(s.phase == .extinguished(FocusResult(outcome: .extinguished, startedAt: t0, endedAt: at(5 * minute), plannedDuration: 25 * minute)))
    }

    @Test func 划掉后马上再打开也不会接着烧() throws {
        var s = burningSession()
        s.didQuit(at: at(5 * minute))
        var reopened = try JSONDecoder().decode(FocusSession.self, from: JSONEncoder().encode(s))
        reopened.didReturn(at: at(5 * minute + 2))
        #expect(reopened.result?.outcome == .extinguished)
        #expect(reopened.result?.burnedDuration == 5 * minute)
    }

    @Test func 切走后在宽限期里划掉也当场就灭() {
        var s = burningSession()
        s.didLeave(at: at(5 * minute))
        s.didQuit(at: at(5 * minute + 4))
        #expect(s.result?.outcome == .extinguished)
        #expect(s.result?.endedAt == at(5 * minute + 4))
    }

    @Test func 已经烧完才划掉仍然算烧完() {
        var s = burningSession()
        s.didQuit(at: at(26 * minute))
        #expect(s.result?.outcome == .completed)
    }

    @Test func 没在烧的时候划掉什么都不变() {
        var idle = FocusSession()
        idle.didQuit(at: t0)
        #expect(idle.phase == .idle)
        var ritual = FocusSession()
        ritual.beginRitual()
        ritual.didQuit(at: t0)
        #expect(ritual.phase == .ritual)
    }
}
