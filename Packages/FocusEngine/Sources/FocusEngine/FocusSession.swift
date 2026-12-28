import Foundation

/// 一次专注的参数。
public struct FocusConfig: Equatable, Sendable, Codable {
    /// 一炉香烧多久。MVP 固定 25 分钟。
    public var burnDuration: TimeInterval
    /// 切走后多久内回来不算离开。
    public var gracePeriod: TimeInterval

    public init(burnDuration: TimeInterval = 25 * 60, gracePeriod: TimeInterval = 15) {
        self.burnDuration = burnDuration
        self.gracePeriod = gracePeriod
    }

    public static let standard = FocusConfig()
}

/// 一次专注当前所处的状态。
///
/// 时间只存时间点（开始、结束、离开），从不累加秒数：
/// App 在后台被系统挂起时计时器不跑，但时间点照样准确。
public enum FocusPhase: Equatable, Sendable, Codable {
    /// 还没开始。
    case idle
    /// 正在打香篆（抹灰、放模、填粉、起模）。
    case ritual
    /// 香在烧。锁屏时也停留在这个状态。
    case burning(startedAt: Date, endsAt: Date)
    /// 切到了别的 App，正在宽限期里。
    case away(startedAt: Date, endsAt: Date, leftAt: Date)
    /// 烧完了。
    case completed(FocusResult)
    /// 离开太久，香灭了。
    case extinguished(FocusResult)
}

/// 一次专注的结果，用于写入专注记录。
public struct FocusResult: Equatable, Sendable, Codable {
    public enum Outcome: String, Equatable, Sendable, Codable {
        case completed
        case extinguished
    }

    public var outcome: Outcome
    public var startedAt: Date
    /// 完成时是计划的结束时间；熄灭时是宽限期用完的那一刻。
    public var endedAt: Date
    /// 计划时长。
    public var plannedDuration: TimeInterval

    public init(outcome: Outcome, startedAt: Date, endedAt: Date, plannedDuration: TimeInterval) {
        self.outcome = outcome
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.plannedDuration = plannedDuration
    }

    /// 实际烧了多久。
    public var burnedDuration: TimeInterval { endedAt.timeIntervalSince(startedAt) }
}

/// 专注状态机。所有"烧了多久、算不算完成"的判断都在这里。
///
/// 调用方（App 的界面层和生命周期层）只负责把事件喂进来，然后读 `phase` 和 `progress(at:)`。
/// 所有方法都显式传入 `now`，方便测试，也保证结果只取决于时间点。
/// 遵循 Codable：App 被系统杀掉后重新打开，可以恢复并判定离开期间发生了什么。
public struct FocusSession: Equatable, Sendable, Codable {
    public let config: FocusConfig
    public private(set) var phase: FocusPhase = .idle
    /// 燃烧中屏幕是否已锁。锁屏期间进入后台不算离开。
    public private(set) var isScreenLocked = false

    public init(config: FocusConfig = .standard) {
        self.config = config
    }

    // MARK: - 事件

    /// 开始打香篆。只能从空闲或上一次的结果开始。
    public mutating func beginRitual() {
        switch phase {
        case .idle, .completed, .extinguished:
            phase = .ritual
        case .ritual, .burning, .away:
            break
        }
    }

    /// 打香篆中途放弃，回到空闲。燃烧开始后不能取消，只能让它熄灭。
    public mutating func cancelRitual() {
        if phase == .ritual { phase = .idle }
    }

    /// 点燃。只有打完香篆才能点。
    public mutating func ignite(at now: Date) {
        guard phase == .ritual else { return }
        isScreenLocked = false
        phase = .burning(startedAt: now, endsAt: now.addingTimeInterval(config.burnDuration))
    }

    /// App 进入后台，而且没有收到锁屏信号：当作切走，开始宽限期。
    public mutating func didLeave(at now: Date) {
        settle(at: now)
        guard !isScreenLocked, case let .burning(start, end) = phase else { return }
        phase = .away(startedAt: start, endsAt: end, leftAt: now)
    }

    /// 收到锁屏信号。锁屏不算离开。
    ///
    /// 锁屏信号和"进入后台"谁先到不固定：
    /// - 先锁屏：记下已锁屏，之后的 `didLeave` 被忽略
    /// - 先进后台：已经被判为切走，只要还在宽限期内就撤回
    ///
    /// - Parameter signalDelay: 信号比真正锁屏晚了多少秒。系统要等加密数据锁上才通知，
    ///   真机上约晚 10 秒，宽限期已经用掉一大半；不扣掉的话，信号再晚一点，香就被判灭了。
    public mutating func didLock(at now: Date, signalDelay: TimeInterval = 0) {
        var lockedAt = now.addingTimeInterval(-signalDelay)
        if case let .away(_, _, leftAt) = phase { lockedAt = max(lockedAt, leftAt) }
        settle(at: lockedAt)
        switch phase {
        case .burning:
            isScreenLocked = true
        case let .away(start, end, _):
            isScreenLocked = true
            phase = .burning(startedAt: start, endsAt: end)
        default:
            break
        }
    }

    /// 回到 App。判断离开期间香有没有灭。
    public mutating func didReturn(at now: Date) {
        isScreenLocked = false
        settle(at: now)
        guard case let .away(start, end, _) = phase else { return }
        phase = .burning(startedAt: start, endsAt: end)
        settle(at: now)
    }

    /// App 被人划掉：是自己不想烧了，香当场就灭，不等宽限期。
    /// 不记这一笔的话，再打开时存档还是"在烧"，香就接着烧下去了。
    public mutating func didQuit(at now: Date) {
        settle(at: now)
        switch phase {
        case let .burning(start, _), let .away(start, _, _):
            isScreenLocked = false
            phase = .extinguished(FocusResult(outcome: .extinguished, startedAt: start, endedAt: max(now, start), plannedDuration: config.burnDuration))
        case .idle, .ritual, .completed, .extinguished:
            break
        }
    }

    /// 定期调用（比如每帧或每秒），让到点的香自动完成。
    public mutating func tick(at now: Date) {
        settle(at: now)
    }

    /// 看完结果后回到空闲。
    public mutating func reset() {
        switch phase {
        case .completed, .extinguished:
            phase = .idle
            isScreenLocked = false
        default:
            break
        }
    }

    // MARK: - 查询

    /// 燃烧进度，0 到 1。直接驱动 3D 场景里燃烧材质的 `progress` 参数。
    public func progress(at now: Date) -> Double {
        switch phase {
        case .idle, .ritual:
            return 0
        case let .burning(start, end), let .away(start, end, _):
            return Self.fraction(now: now, start: start, end: end)
        case .completed:
            return 1
        case let .extinguished(result):
            // 停在熄灭的那一刻，3D 场景里火线就停在那里。
            return Self.fraction(now: result.endedAt, start: result.startedAt, end: result.startedAt.addingTimeInterval(result.plannedDuration))
        }
    }

    /// 还剩多少时间。不在燃烧中时为 nil。
    public func remaining(at now: Date) -> TimeInterval? {
        switch phase {
        case let .burning(start, end), let .away(start, end, _):
            // 界面传来的时刻可能比点燃早一瞬，不封顶就会显示 25:01。
            return min(max(0, end.timeIntervalSince(now)), end.timeIntervalSince(start))
        default:
            return nil
        }
    }

    /// 宽限期还剩多少秒。不在宽限期时为 nil。
    public func graceRemaining(at now: Date) -> TimeInterval? {
        guard case let .away(_, _, leftAt) = phase else { return nil }
        return max(0, leftAt.addingTimeInterval(config.gracePeriod).timeIntervalSince(now))
    }

    /// 本次专注的结果。还没结束时为 nil。
    public var result: FocusResult? {
        switch phase {
        case let .completed(r), let .extinguished(r): return r
        default: return nil
        }
    }

    // MARK: - 内部

    /// 把状态推进到 `now`：到点就完成，宽限期用完就熄灭。哪个先发生算哪个。
    private mutating func settle(at now: Date) {
        switch phase {
        case let .burning(start, end):
            if now >= end {
                phase = .completed(FocusResult(outcome: .completed, startedAt: start, endedAt: end, plannedDuration: config.burnDuration))
            }
        case let .away(start, end, leftAt):
            let graceEnds = leftAt.addingTimeInterval(config.gracePeriod)
            if end <= graceEnds, now >= end {
                // 宽限期还没用完，香就烧完了：算完成。
                phase = .completed(FocusResult(outcome: .completed, startedAt: start, endedAt: end, plannedDuration: config.burnDuration))
            } else if graceEnds < end, now > graceEnds {
                phase = .extinguished(FocusResult(outcome: .extinguished, startedAt: start, endedAt: graceEnds, plannedDuration: config.burnDuration))
            }
        case .idle, .ritual, .completed, .extinguished:
            break
        }
    }

    private static func fraction(now: Date, start: Date, end: Date) -> Double {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(start) / total))
    }
}
