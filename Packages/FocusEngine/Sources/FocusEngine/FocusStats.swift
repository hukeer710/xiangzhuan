import Foundation

/// 专注记录的统计：今天烧了几炉、连续几天、一共专注了多久。
///
/// 只认 `FocusResult`，不关心记录存在哪里（App 里用 SwiftData）。
/// 日期边界由传入的 `Calendar` 决定，测试时可以固定时区。
public struct FocusStats: Equatable, Sendable {
    /// 今天烧完的炉数（熄灭的不算）。
    public var completedToday: Int
    /// 连续烧完至少一炉的天数。今天还没烧也不算断：从昨天往前数。
    public var streakDays: Int
    /// 一共烧完的炉数。
    public var completedTotal: Int
    /// 一共专注的时长：只算烧完的炉。
    public var focusedTotal: TimeInterval

    public init(results: [FocusResult], now: Date, calendar: Calendar = .current) {
        let completed = results.filter { $0.outcome == .completed }
        completedTotal = completed.count
        focusedTotal = completed.reduce(0) { $0 + $1.burnedDuration }

        let today = calendar.startOfDay(for: now)
        // 按"烧完那一刻"所在的日子算，跨零点的那炉算到第二天。
        let days = Set(completed.map { calendar.startOfDay(for: $0.endedAt) })
        completedToday = completed.filter { calendar.startOfDay(for: $0.endedAt) == today }.count

        var day = days.contains(today) ? today : calendar.date(byAdding: .day, value: -1, to: today)!
        var streak = 0
        while days.contains(day) {
            streak += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        streakDays = streak
    }

    /// 把记录按天分组，新的在前；每天里也是新的在前。
    ///
    /// 记录可以是任何东西，只要能从里面取出 `FocusResult`：App 里的记录还带着用了什么模具和香。
    public static func groupedByDay<Record>(
        _ records: [Record],
        calendar: Calendar = .current,
        result: (Record) -> FocusResult
    ) -> [(day: Date, records: [Record])] {
        let dated = records.map { (record: $0, endedAt: result($0).endedAt) }
        return Dictionary(grouping: dated) { calendar.startOfDay(for: $0.endedAt) }
            .map { (day: $0.key, records: $0.value.sorted { $0.endedAt > $1.endedAt }.map(\.record)) }
            .sorted { $0.day > $1.day }
    }

    /// 满了多少分钟，不足一分钟的舍去。
    /// 时长是两个时间点相减得来的，25 分钟可能算出 1499.9999 秒，所以先补半秒，免得少报一分钟。
    public static func wholeMinutes(_ seconds: TimeInterval) -> Int { Int((seconds + 0.5) / 60) }
}
