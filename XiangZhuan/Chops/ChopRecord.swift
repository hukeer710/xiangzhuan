import FocusEngine
import Foundation
import SwiftData

/// 得到过的一枚印章，存在 SwiftData 里。规则以后怎么改、手机换到哪个时区，得到过的都不收回。
///
/// 字段都是简单类型并带默认值，理由和 `FocusRecord` 一样。
@Model
final class ChopRecord {
    var chopID: String = ""
    var level: Int = 0
    var occasion: String = ""
    /// 做到的那一刻。
    var earnedAt: Date = Date.distantPast
    /// 那炉香的图案（收藏品 id）和时长。
    var moldID: String = ""
    var duration: TimeInterval = 0
    /// 有没有展示过。烧完那一刻没来得及看的，打开印谱时再展示。
    var isSeen: Bool = false

    init(_ earned: EarnedChop) {
        chopID = earned.chopID
        level = earned.level
        occasion = earned.occasion
        earnedAt = earned.date
        moldID = earned.mold
        duration = earned.duration
    }

    var earned: EarnedChop {
        EarnedChop(chopID: chopID, level: level, occasion: occasion, date: earnedAt, mold: moldID, duration: duration)
    }
}

/// 印章按哪一天算。调试时可以用 `-chopDay 2027-02-20` 假装今天是那一天，用来看还没到的节日。
enum ChopClock {
    static var now: Date {
        #if DEBUG
        if let day = pretended { return Calendar.current.startOfDay(for: day) + Date.now.timeIntervalSince(Calendar.current.startOfDay(for: .now)) }
        #endif
        return .now
    }
    #if DEBUG
    private static let pretended = UserDefaults.standard.string(forKey: "chopDay").flatMap { try? Date($0, strategy: .iso8601.year().month().day()) }
    #endif
}

extension [ChopRecord] {
    /// 这一枚的这一档，是不是头一次得到。
    func isFirst(_ earned: EarnedChop) -> Bool {
        !contains { $0.chopID == earned.chopID && $0.level == earned.level && $0.earnedAt < earned.date }
    }
    /// 不是头一次得到的，原样给回来。
    func again(_ earned: EarnedChop?) -> EarnedChop? { earned.flatMap { isFirst($0) ? nil : $0 } }
}

extension RecordStore {
    /// 把全部记录过一遍，得到的印章存下来。
    /// - Returns: 这次新得到的，和每枚印章做到了多少。
    func reviewChops(now: Date = ChopClock.now) -> ChopBook.Review {
        // 读不出来时什么都不做：当成没有得到过，会把以前的又发一遍。
        guard let saved = try? context.fetch(FetchDescriptor<ChopRecord>()),
              let records = try? context.fetch(FetchDescriptor<FocusRecord>()) else { return .init() }
        let burns = records.map {
            Burn($0.result, mold: $0.moldID, censer: $0.censerID, incense: $0.incenseID, isHandmade: $0.isHandmade)
        }
        let review = ChopBook.review(burns, earned: saved.map(\.earned), now: now)
        guard !review.fresh.isEmpty else { return review }
        for award in review.fresh { context.insert(ChopRecord(award)) }
        try? context.save()
        return review
    }

    /// 展示过了。
    func markChopsSeen() {
        for record in (try? context.fetch(FetchDescriptor<ChopRecord>(predicate: #Predicate { !$0.isSeen }))) ?? [] { record.isSeen = true }
        try? context.save()
    }
}
