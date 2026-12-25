import FocusEngine
import Foundation
import SwiftData

/// 一炉香的记录，存在 SwiftData 里。烧完和熄灭的都记。
///
/// 字段都是简单类型并带默认值，以后开 iCloud 同步（CloudKit 要求）时不用迁移。
@Model
final class FocusRecord {
    /// 点燃的时刻，用来判断同一炉香有没有记过。
    var startedAt: Date = Date.distantPast
    var endedAt: Date = Date.distantPast
    var plannedDuration: TimeInterval = 0
    /// `FocusResult.Outcome` 的原始值。
    var outcomeRaw: String = FocusResult.Outcome.completed.rawValue

    /// 用的哪块篆模（收藏品 id）。早先的记录没有，是空的。
    var moldID: String = ""
    /// 是不是亲手打的（没用快速打篆）。
    var isHandmade: Bool = true

    init(_ result: FocusResult, mold: String, isHandmade: Bool) {
        moldID = mold
        self.isHandmade = isHandmade
        startedAt = result.startedAt
        endedAt = result.endedAt
        plannedDuration = result.plannedDuration
        outcomeRaw = result.outcome.rawValue
    }

    var result: FocusResult {
        FocusResult(
            outcome: FocusResult.Outcome(rawValue: outcomeRaw) ?? .extinguished,
            startedAt: startedAt,
            endedAt: endedAt,
            plannedDuration: plannedDuration
        )
    }
}

/// 写入专注记录。同一炉香（点燃时刻相同）只记一次：
/// App 重开、状态重复同步时都可能再次碰到同一个结果。
@MainActor
struct RecordStore {
    let context: ModelContext

    /// 记下一炉香。返回是否真的新写入了一条（已经记过就返回 false）。
    @discardableResult
    func save(_ result: FocusResult, mold: String, isHandmade: Bool) -> Bool {
        let start = result.startedAt
        var existing = FetchDescriptor<FocusRecord>(predicate: #Predicate { $0.startedAt == start })
        existing.fetchLimit = 1
        guard (try? context.fetchCount(existing)) == 0 else { return false }
        context.insert(FocusRecord(result, mold: mold, isHandmade: isHandmade))
        try? context.save()
        return true
    }

    /// 烧完的每一炉加起来，用来算解锁。
    func practice() -> Practice {
        let completed = FocusResult.Outcome.completed.rawValue
        let records = (try? context.fetch(FetchDescriptor<FocusRecord>(predicate: #Predicate { $0.outcomeRaw == completed }))) ?? []
        var result = Practice()
        var seconds: TimeInterval = 0
        for record in records {
            result.completed += 1
            if record.isHandmade { result.handmade += 1 }
            if !record.moldID.isEmpty { result.perMold[record.moldID, default: 0] += 1 }
            seconds += record.plannedDuration
        }
        result.minutes = Int(seconds / 60)
        return result
    }
}
