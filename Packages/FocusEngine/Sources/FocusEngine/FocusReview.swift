import Foundation

/// 回头看的一周、一个月或一年：一共专注多久、每天（每月）各多久、和前一段比怎么样。
///
/// 和 `FocusStats`、`FocusMonth` 用同一套规则：只算烧完的炉，按"烧完那一刻"所在的日子算，几处的数总对得上。
public struct FocusReview: Equatable, Sendable {
    public enum Span: CaseIterable, Sendable {
        case week, month, year
        /// 这一段有多长。
        var unit: Calendar.Component { switch self { case .week: .weekOfYear; case .month: .month; case .year: .year } }
        /// 图上一根代表多长。
        var barUnit: Calendar.Component { self == .year ? .month : .day }
    }

    /// 图上的一根：一天，看一年时是一个月。
    public struct Bar: Equatable, Sendable, Identifiable {
        public var start: Date
        public var completed: Int
        public var focused: TimeInterval
        public var id: Date { start }
    }

    public var span: Span
    public var start: Date
    /// 下一段的开头。
    public var end: Date
    public var bars: [Bar]
    public var completed: Int
    public var focused: TimeInterval
    /// 有几天烧完过香。
    public var focusedDays: Int
    /// 前一段专注了多久。这一段还没过完时，前一段也只算到同一时候，不拿半周去比一整周。
    public var previousFocused: TimeInterval
    /// 这一段还没过完。
    public var isCurrent: Bool

    public init(_ span: Span, containing date: Date, results: [FocusResult], now: Date, calendar: Calendar = .current) {
        self.span = span
        let period = calendar.dateInterval(of: span.unit, for: date)!
        (start, end) = (period.start, period.end)
        isCurrent = period.start <= now && now < period.end

        let done = results.filter { $0.outcome == .completed }
        let inside = done.filter { $0.endedAt >= period.start && $0.endedAt < period.end }
        completed = inside.count
        focused = inside.reduce(0) { $0 + $1.burnedDuration }
        focusedDays = Set(inside.map { calendar.startOfDay(for: $0.endedAt) }).count

        func barStart(_ date: Date) -> Date { calendar.dateInterval(of: span.barUnit, for: date)!.start }
        let grouped = Dictionary(grouping: inside) { barStart($0.endedAt) }
        var bars: [Bar] = [], next = period.start
        while next < period.end {
            let here = grouped[next] ?? []
            bars.append(Bar(start: next, completed: here.count, focused: here.reduce(0) { $0 + $1.burnedDuration }))
            next = calendar.dateInterval(of: span.barUnit, for: next)!.end
        }
        self.bars = bars

        let before = calendar.dateInterval(of: span.unit, for: period.start.addingTimeInterval(-1))!
        let sameTime = isCurrent ? min(Self.sameTime(as: now, in: before, from: period, span, calendar), before.end) : before.end
        previousFocused = done.filter { $0.endedAt >= before.start && $0.endedAt < sameTime }.reduce(0) { $0 + $1.burnedDuration }
    }

    /// 前一段里和现在对应的那一刻。周和月从头数同样多的日子，前一个月天数不够时会超出月底；年按同月同日。
    private static func sameTime(as now: Date, in before: DateInterval, from period: DateInterval, _ span: Span, _ calendar: Calendar) -> Date {
        if span == .year { return calendar.date(byAdding: .year, value: -1, to: now)! }
        let passed = calendar.dateComponents([.day, .hour, .minute, .second], from: period.start, to: now)
        return calendar.date(byAdding: passed, to: before.start)!
    }
}
