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
    public static func groupedByDay(
        _ results: [FocusResult],
        calendar: Calendar = .current
    ) -> [(day: Date, results: [FocusResult])] {
        Dictionary(grouping: results) { calendar.startOfDay(for: $0.endedAt) }
            .map { (day: $0.key, results: $0.value.sorted { $0.endedAt > $1.endedAt }) }
            .sorted { $0.day > $1.day }
    }
}
