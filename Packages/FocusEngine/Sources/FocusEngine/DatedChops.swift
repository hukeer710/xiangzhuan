import Foundation

/// 有日子的印章在某一年的那一枚：月令印是那个月，节令印是那个节日。过了日子就不再有，第二年是新的一枚。
public struct ChopIssue: Hashable, Identifiable, Sendable {
    public let chop: Chop
    /// 哪一年的。
    public let occasion: String
    /// 从第一天的零点到最后一天结束。
    public let window: DateInterval
    public var id: String { "\(chop.id)/\(occasion)" }

    /// 最后一天。
    public func lastDay(_ calendar: Calendar = .current) -> Date { calendar.startOfDay(for: window.end - 1) }
    public func isOpen(at now: Date) -> Bool { window.start <= now && now < window.end }
    /// 连今天在内还剩几天。
    public func daysLeft(at now: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: window.end).day ?? 0
    }
}

extension ChopBook {
    // MARK: - 月令印

    /// 每个月挑战什么。六种轮流，一年各两次。
    enum MonthlyTask: Int, CaseIterable {
        /// 1、7 月：几天烧完过香。
        case days
        /// 2、8 月：几种图案。
        case molds
        /// 3、9 月：几个小时。
        case hours
        /// 4、10 月：亲手打几炉。
        case handmade
        /// 5、11 月：几炉 40 分钟以上的。
        case long
        /// 6、12 月：连续几炉没有熄灭。
        case steady

        init(month: Int) { self = Self.allCases[(month - 1) % 6] }

        var goals: [Int] {
            switch self {
            case .days: [8, 15, 22]
            case .molds: [3, 5, 8]
            case .hours: [5, 15, 30]
            case .handmade: [6, 15, 30]
            case .long: [3, 8, 15]
            case .steady: [5, 10, 15]
            }
        }
        var unit: String {
            switch self {
            case .days: "天"
            case .molds: "种"
            case .hours: "小时"
            case .handmade, .long, .steady: "炉"
            }
        }
        func rule(_ n: Int) -> String {
            switch self {
            case .days: "当月有 \(n) 天烧完过香"
            case .molds: "当月烧完 \(n) 种不同的图案"
            case .hours: "当月专注满 \(n) 小时"
            case .handmade: "当月亲手打并烧完 \(n) 炉"
            case .long: "当月烧完 \(n) 炉 40 分钟以上的香"
            case .steady: "当月连续 \(n) 炉没有熄灭"
            }
        }
    }

    /// 每个月的雅称，1 月到 12 月。
    private static let monthNames = ["端月", "杏月", "桃月", "槐月", "蒲月", "荷月", "兰月", "桂月", "菊月", "阳月", "葭月", "腊月"]

    /// 12 枚月令印，石、铜、玉三档。
    public static let monthly: [Chop] = monthNames.enumerated().map { i, name in
        let task = MonthlyTask(month: i + 1)
        return Chop("month.\(i + 1)", .monthly, task.goals.map { (name, task.rule($0), $0) }, unit: task.unit, renewal: .yearly)
    }

    // MARK: - 节令印

    struct Festival: Sendable {
        /// 期限。农历的不算闰月。
        enum Span: Sendable {
            case solar(from: (month: Int, day: Int), to: (month: Int, day: Int))
            case lunar(month: Int, days: ClosedRange<Int>)
        }
        /// 哪些香算数。
        enum Task: Sendable {
            case any, handmade
            /// 至少多少分钟。
            case minutes(Int)
            /// 晚上 6 点以后烧完的。
            case evening
            /// 一天只算一次。
            case perDay
        }
        var id: String, name: String, span: Span, task: Task, goal: Int, unit: String, rule: String

        init(_ id: String, _ name: String, _ span: Span, _ task: Task = .any, goal: Int = 1, unit: String = "", rule: String) {
            (self.id, self.name, self.span, self.task, self.goal, self.unit, self.rule) = ("festival.\(id)", name, span, task, goal, unit, rule)
        }

        func counts(_ burn: Burn, hour: Int) -> Bool {
            switch task {
            case .any, .perDay: true
            case .handmade: burn.isHandmade
            // 留半秒，免得差一点点不算。
            case let .minutes(n): burn.result.plannedDuration + 0.5 >= Double(n) * 60
            case .evening: hour >= 18
            }
        }
        var isPerDay: Bool { if case .perDay = task { true } else { false } }
    }

    static let calendarOfFestivals: [Festival] = [
        .init("newyear", "元旦", .solar(from: (12, 31), to: (1, 1)), rule: "12 月 31 日到 1 月 1 日，烧完一炉"),
        .init("spring", "春节", .lunar(month: 1, days: 1...7), .perDay, goal: 3, unit: "天", rule: "正月初一到初七，其中 3 天各烧完一炉"),
        .init("lantern", "元宵", .lunar(month: 1, days: 13...17), rule: "正月十三到十七，烧完一炉"),
        .init("qingming", "清明", .solar(from: (4, 4), to: (4, 6)), .handmade, rule: "4 月 4 日到 6 日，亲手打并烧完一炉"),
        .init("dragonboat", "端午", .lunar(month: 5, days: 3...5), .handmade, rule: "五月初三到初五，亲手打并烧完一炉"),
        .init("qixi", "七夕", .lunar(month: 7, days: 6...8), goal: 2, unit: "炉", rule: "七月初六到初八，烧完两炉，成双"),
        .init("midautumn", "中秋", .lunar(month: 8, days: 14...16), .evening, rule: "八月十四到十六，晚上 6 点以后烧完一炉"),
        .init("chongyang", "重阳", .lunar(month: 9, days: 8...10), .minutes(60), rule: "九月初八到初十，烧完一炉 60 分钟以上的香"),
        .init("solstice", "冬至", .solar(from: (12, 21), to: (12, 23)), .minutes(40), rule: "12 月 21 日到 23 日，烧完一炉 40 分钟以上的香"),
    ]

    /// 9 枚节令印。
    public static let festivals: [Chop] = calendarOfFestivals.map { Chop($0.id, .festival, [($0.name, $0.rule, $0.goal)], unit: $0.unit, renewal: .yearly) }

    // MARK: - 日子

    /// 公历，时区跟着手机。手机用佛历、和历时，年份也按公历算。
    static func gregorian(_ calendar: Calendar) -> Calendar {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = calendar.timeZone
        return g
    }

    static func window(_ festival: Festival, year: Int, calendar: Calendar) -> DateInterval? {
        let calendar = gregorian(calendar)
        let first: Date?, last: Date?
        switch festival.span {
        case let .solar(from, to):
            // 跨年的（元旦）从前一年开始，算新的一年。
            first = calendar.date(from: DateComponents(year: from.month > to.month ? year - 1 : year, month: from.month, day: from.day))
            last = calendar.date(from: DateComponents(year: year, month: to.month, day: to.day))
        case let .lunar(month, days):
            var chinese = Calendar(identifier: .chinese)
            chinese.timeZone = calendar.timeZone
            // 公历年中这一天所在的农历年，正月到九月都落在同一个公历年里。
            guard let middle = calendar.date(from: DateComponents(year: year, month: 7, day: 1, hour: 12)) else { return nil }
            var parts = chinese.dateComponents([.era, .year], from: middle)
            (parts.month, parts.isLeapMonth) = (month, false)
            func date(_ day: Int) -> Date? {
                parts.day = day
                return chinese.date(from: parts).map(calendar.startOfDay)
            }
            (first, last) = (date(days.lowerBound), date(days.upperBound))
        }
        guard let first, let last, let end = calendar.date(byAdding: .day, value: 1, to: last), end > first else { return nil }
        return DateInterval(start: first, end: end)
    }

    /// 某一年的那一枚。不是有日子的印章就是 nil。
    public static func issue(_ chop: Chop, occasion: String, calendar: Calendar = .current) -> ChopIssue? {
        guard let year = Int(occasion) else { return nil }
        if let i = monthly.firstIndex(of: chop) {
            let calendar = gregorian(calendar)
            guard let start = calendar.date(from: DateComponents(year: year, month: i + 1, day: 1)), let end = calendar.date(byAdding: .month, value: 1, to: start) else { return nil }
            return ChopIssue(chop: chop, occasion: occasion, window: DateInterval(start: start, end: end))
        }
        guard let festival = calendarOfFestivals.first(where: { $0.id == chop.id }), let window = window(festival, year: year, calendar: calendar) else { return nil }
        return ChopIssue(chop: chop, occasion: occasion, window: window)
    }

    /// 这个月的月令印。
    public static func monthIssue(at now: Date, calendar: Calendar = .current) -> ChopIssue {
        let parts = gregorian(calendar).dateComponents([.year, .month], from: now)
        return issue(monthly[(parts.month ?? 1) - 1], occasion: "\(parts.year ?? 0)", calendar: calendar)!
    }

    /// 正在过的节日，或者下一个。
    /// - Parameter earned: 得到过的（`EarnedChop.issueID`），跳过。
    public static func festivalIssue(at now: Date, earned: Set<String> = [], calendar: Calendar = .current) -> ChopIssue? {
        let year = gregorian(calendar).component(.year, from: now)
        return [year, year + 1].flatMap { y in festivals.compactMap { issue($0, occasion: "\(y)", calendar: calendar) } }
            .filter { $0.window.end > now && !earned.contains($0.id) }
            .min { $0.window.start < $1.window.start }
    }

    /// 这一刻正在过的节日（节令印的 id）。
    /// - Parameter days: 提前几天就算上，过完了照样不算。
    public static func openFestivals(at now: Date, daysAhead days: Int = 0, calendar: Calendar = .current) -> Set<String> {
        let year = gregorian(calendar).component(.year, from: now)
        // 元旦从前一年的最后一天算起，所以下一年的也要看。
        return Set([year, year + 1].flatMap { y in festivals.compactMap { issue($0, occasion: "\(y)", calendar: calendar) } }
            .filter { issue in
                let start = calendar.date(byAdding: .day, value: -days, to: issue.window.start) ?? issue.window.start
                return start <= now && now < issue.window.end
            }.map(\.chop.id))
    }

    // MARK: - 判定

    /// 过记录时，有日子的印章数到了多少。
    struct DatedCount {
        private struct Month { var days = Set<Date>(), molds = Set<String>(), seconds: TimeInterval = 0, handmade = 0, long = 0, run = 0 }
        private struct Feast { var issue: ChopIssue, festival: Festival, days = Set<Date>(), count = 0 }

        private let calendar: Calendar
        private var months: [String: Month] = [:]
        private var feasts: [Int: [Feast]] = [:]

        init(_ calendar: Calendar) { self.calendar = ChopBook.gregorian(calendar) }

        private func key(_ date: Date) -> (id: String, month: Int, year: String) {
            let parts = calendar.dateComponents([.year, .month], from: date)
            return ("\(parts.year!)-\(parts.month!)", parts.month!, "\(parts.year!)")
        }

        /// 香灭了：这个月的“安稳”从头数。
        mutating func breakRun(at date: Date) { months[key(date).id, default: Month()].run = 0 }

        /// 又烧完一炉。
        /// - Returns: 动到的印章，和它们现在数到多少。
        mutating func add(_ burn: Burn) -> [(chopID: String, count: Int, occasion: String)] {
            let end = burn.result.endedAt, today = calendar.startOfDay(for: end), key = key(end)
            var month = months[key.id] ?? Month()
            month.days.insert(today)
            if !burn.mold.isEmpty { month.molds.insert(burn.mold) }
            month.seconds += burn.result.plannedDuration
            if burn.isHandmade { month.handmade += 1 }
            if burn.result.plannedDuration + 0.5 >= 40 * 60 { month.long += 1 }
            month.run += 1
            months[key.id] = month
            var touched = [(chopID: "month.\(key.month)", count: Self.count(month, key.month), occasion: key.year)]

            // 元旦从前一年的最后一天算起，所以下一年的也要看。
            let hour = calendar.component(.hour, from: end), thisYear = Int(key.year)!
            for year in [thisYear, thisYear + 1] {
                var list = feasts[year] ?? ChopBook.calendarOfFestivals.compactMap { festival in
                    ChopBook.window(festival, year: year, calendar: calendar).map { window in
                        Feast(issue: ChopIssue(chop: ChopBook.chop(id: festival.id)!, occasion: "\(year)", window: window), festival: festival)
                    }
                }
                for i in list.indices where list[i].issue.isOpen(at: end) && list[i].festival.counts(burn, hour: hour) {
                    list[i].days.insert(today)
                    list[i].count += 1
                    touched.append((list[i].festival.id, list[i].festival.isPerDay ? list[i].days.count : list[i].count, "\(year)"))
                }
                feasts[year] = list
            }
            return touched
        }

        private static func count(_ m: Month, _ month: Int) -> Int {
            switch MonthlyTask(month: month) {
            case .days: m.days.count
            case .molds: m.molds.count
            case .hours: ChopBook.hours(m.seconds)
            case .handmade: m.handmade
            case .long: m.long
            case .steady: m.run
            }
        }

        /// 这个月和正在过的节日做到了多少。别的月份、别的节日不在里面。
        func tally(at now: Date) -> [String: Int] {
            let key = key(now)
            var result = ["month.\(key.month)": Self.count(months[key.id] ?? Month(), key.month)]
            for feast in feasts.values.joined() where feast.issue.isOpen(at: now) {
                result[feast.festival.id] = feast.festival.isPerDay ? feast.days.count : feast.count
            }
            return result
        }
    }
}
