import Foundation

/// 月历上的一个月：每天烧完了几炉、专注了多久。
///
/// 和 `FocusStats` 用同一套规则：只算烧完的炉，按"烧完那一刻"所在的日子算。
/// 这样月历上标出来的日子和连续天数总是对得上。
public struct FocusMonth: Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        /// 这一天的零点。
        public var date: Date
        /// 几号，从 1 开始。
        public var number: Int
        /// 烧完的炉数（熄灭的不算）。
        public var completed: Int
        /// 专注的时长：只算烧完的炉。
        public var focused: TimeInterval

        public var id: Date { date }
        public var isFocused: Bool { completed > 0 }
    }

    /// 这个月第一天的零点。
    public var start: Date
    /// 下个月第一天的零点。
    public var end: Date
    /// 1 号前面要空几格，由日历的每周第一天决定。
    public var leadingBlanks: Int
    public var days: [Day]

    /// 这个月有几天烧完过香。
    public var focusedDays: Int { days.count { $0.isFocused } }

    /// `date` 所在的那个月。
    public init(containing date: Date, results: [FocusResult], calendar: Calendar = .current) {
        let month = calendar.dateInterval(of: .month, for: date)!
        start = month.start
        end = month.end

        let weekday = calendar.component(.weekday, from: month.start)
        leadingBlanks = (weekday - calendar.firstWeekday + 7) % 7

        let completed = results.filter { $0.outcome == .completed && $0.endedAt >= month.start && $0.endedAt < month.end }
        let byDay = Dictionary(grouping: completed) { calendar.startOfDay(for: $0.endedAt) }
        days = calendar.range(of: .day, in: .month, for: date)!.enumerated().map { offset, number in
            // 有的时区夏令时从零点开始，那天没有 0:00，所以再取一次当天的起点。
            let day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: month.start)!)
            let results = byDay[day] ?? []
            return Day(date: day, number: number, completed: results.count, focused: results.reduce(0) { $0 + $1.burnedDuration })
        }
    }
}
