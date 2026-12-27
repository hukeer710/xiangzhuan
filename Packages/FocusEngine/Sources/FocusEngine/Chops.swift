import Foundation

/// 印章的类别。每一类用一种外形，不看字也能分清。
public enum ChopCategory: String, CaseIterable, Codable, Sendable {
    case craft, constancy, hours, pairing, milestone
    /// 每个月一枚、每个节日一枚，第二年出新的。
    case monthly, festival

    /// 有日子的：过了就不再有。
    public var isDated: Bool { self == .monthly || self == .festival }

    public var title: String {
        switch self {
        case .craft: "手艺"
        case .constancy: "坚持"
        case .hours: "时辰"
        case .pairing: "搭配"
        case .milestone: "里程"
        case .monthly: "月令"
        case .festival: "节令"
        }
    }
}

/// 一枚印章：叫什么、怎样才能得到。长什么样由 App 决定。
///
/// 代码里印章叫 chop，和香篆（seal）分开。
public struct Chop: Identifiable, Hashable, Sendable {
    /// 一档。能升级的印章有三档，其他只有一档。
    public struct Level: Hashable, Sendable {
        public let name: String
        /// 条件，写给人看的一句话。
        public let rule: String
        /// 要做到多少。1 就是做到一次，不用显示进度。
        public let goal: Int
    }

    /// 能不能再得一次。
    public enum Renewal: Sendable {
        case once
        /// 得到以后从头数，满了再得。
        case anew
        case monthly
        case yearly
    }

    public let id: String
    public let category: ChopCategory
    public let levels: [Level]
    public let renewal: Renewal
    /// 进度的单位，比如"天"。
    public let unit: String
    /// 只给一句提示、不写明条件的，得到之前只显示这句。
    public let riddle: String?

    init(_ id: String, _ category: ChopCategory, _ levels: [(String, String, Int)], unit: String = "", renewal: Renewal = .once, riddle: String? = nil) {
        self.id = id
        self.category = category
        self.levels = levels.map { Level(name: $0.0, rule: $0.1, goal: $0.2) }
        self.unit = unit
        self.renewal = renewal
        self.riddle = riddle
    }
}

/// 得到过的一枚印章。得到以后单独保存，不再收回。
public struct EarnedChop: Hashable, Identifiable, Sendable {
    public var chopID: String
    /// 第几档，从 0 开始。
    public var level: Int
    /// 分辨同一枚印章的不同次：每月一次的是月份，每年一次的是年份。元旦算新的一年。
    public var occasion: String
    /// 做到的那一刻，也就是那炉香烧完的时候。
    public var date: Date
    /// 那炉香的图案（收藏品 id，早先的记录没有就是空的）和时长。
    public var mold: String
    public var duration: TimeInterval

    public init(chopID: String, level: Int, occasion: String = "", date: Date, mold: String, duration: TimeInterval) {
        self.chopID = chopID
        self.level = level
        self.occasion = occasion
        self.date = date
        self.mold = mold
        self.duration = duration
    }

    /// 同一个 id 只会得到一次。
    public var id: String { occasion.isEmpty ? "\(chopID)/\(level)" : "\(chopID)/\(level)/\(occasion)" }
    public var chop: Chop? { ChopBook.chop(id: chopID) }
    /// 算作哪一枚。常设的升级、再得都是同一枚；有日子的每年是新的一枚，和 `ChopIssue.id` 对得上。
    public var issueID: String { chop?.category.isDated == true ? "\(chopID)/\(occasion)" : chopID }
}

/// 一炉香，连同判定印章要看的东西。
public struct Burn: Sendable {
    public var result: FocusResult
    /// 收藏品 id。早先的记录没有存的是空的。
    public var mold: String, censer: String, incense: String
    public var isHandmade: Bool

    public init(_ result: FocusResult, mold: String = "", censer: String = "", incense: String = "", isHandmade: Bool = true) {
        self.result = result
        self.mold = mold
        self.censer = censer
        self.incense = incense
        self.isHandmade = isHandmade
    }
}

/// 全部印章，和判定的规则。
public enum ChopBook {
    /// 常设的 15 枚。
    public static let all: [Chop] = [
        .init("first", .craft, [("初香", "亲手打的第一炉烧完", 1)]),
        .init("six", .craft, [("六合", "六种基础篆模各烧完一次", 6)], unit: "种"),
        .init("breath", .craft, [("一气", "连续 10 炉没有熄灭", 10), ("长气", "连续 30 炉没有熄灭", 30), ("不息", "连续 100 炉没有熄灭", 100)], unit: "炉"),
        .init("hands", .craft, [("百工", "亲手打并烧完 100 炉", 100), ("巧工", "亲手打并烧完 300 炉", 300), ("神工", "亲手打并烧完 1000 炉", 1000)], unit: "炉"),

        .init("days", .constancy, [("七日", "连续 7 天，每天至少烧完一炉", 7), ("三旬", "连续 30 天，每天至少烧完一炉", 30), ("百日", "连续 100 天，每天至少烧完一炉", 100)], unit: "天"),
        .init("unbroken", .constancy, [("无灭", "连续 7 天每天烧完一炉，期间没有一炉熄灭", 7)], unit: "天", renewal: .anew),
        .init("moon", .constancy, [("月圆", "一个月里有 20 天烧完过香", 20)], unit: "天", renewal: .monthly),
        .init("rekindle", .constancy, [("重燃", "香灭了，当天又烧完一炉", 1)]),

        .init("dawn", .hours, [("晓香", "早上 4 点到 7 点之间烧完一炉", 1)]),
        .init("seasons", .hours, [("四时", "同一年里，春夏秋冬各烧完一炉", 4)], unit: "季", renewal: .yearly),

        .init("rain", .pairing, [("雨过天青", "用弦纹三足樽、沉香和莲花篆模烧完一炉", 1)], riddle: "青瓷里，莲花开了"),
        .init("study", .pairing, [("寒夜书房", "用蚰耳宣炉、檀香和梅花篆模烧完一炉", 1)], riddle: "雪夜，一枝梅"),

        .init("hours.100", .milestone, [("百时", "专注满 100 小时", 100)], unit: "小时"),
        .init("hours.300", .milestone, [("三百", "专注满 300 小时", 300)], unit: "小时"),
        .init("hours.1000", .milestone, [("千时", "专注满 1000 小时", 1000)], unit: "小时"),
    ]

    private static let byID = Dictionary(uniqueKeysWithValues: (all + monthly + festivals).map { ($0.id, $0) })
    public static func chop(id: String) -> Chop? { byID[id] }
    public static func chops(in category: ChopCategory) -> [Chop] {
        switch category {
        case .monthly: monthly
        case .festival: festivals
        default: all.filter { $0.category == category }
        }
    }

    /// 把全部记录从头过一遍的结果。
    public struct Review: Sendable {
        /// 还没有保存过的，按得到的先后。
        public var fresh: [EarnedChop]
        /// 每枚印章现在做到了多少。连续的只算还没断的，按月按年的只算这个月、今年。节令印只有正在过的节日才有。
        public var tally: [String: Int]

        public init(fresh: [EarnedChop] = [], tally: [String: Int] = [:]) { (self.fresh, self.tally) = (fresh, tally) }
    }

    /// 从头到尾过一遍记录，看该得哪些印章。
    ///
    /// 已经保存过的（`earned`）不再给，也不会因为换了时区重算就收回。
    /// 日子按烧完的那一刻算；今天还没烧不算断，过了零点才断。
    public static func review(_ burns: [Burn], earned: [EarnedChop] = [], now: Date, calendar: Calendar = .current) -> Review {
        var had = Set(earned.map(\.id)), fresh: [EarnedChop] = []
        func day(_ date: Date) -> Date { calendar.startOfDay(for: date) }
        func isNext(_ a: Date, _ b: Date) -> Bool { calendar.date(byAdding: .day, value: 1, to: a).map(day) == b }
        func year(_ date: Date) -> String { "\(calendar.component(.year, from: date))" }
        func month(_ date: Date) -> String {
            let m = calendar.component(.month, from: date)
            return "\(year(date))-\(m < 10 ? "0" : "")\(m)"
        }

        let basics = Set(Catalog.items(in: .mold).filter { $0.rule == .free }.map(\.id))
        var burned = Set<String>(), run = 0, handmade = 0, seconds: TimeInterval = 0
        var streak = 0, lastDay: Date?
        // "无灭"得到后从第二天重新数。上次得到是哪天以保存的为准。
        var clean = 0, cleanDay = earned.filter { $0.chopID == "unbroken" }.map(\.date).max().map(day)
        let renewedFrom = cleanDay
        var outDay: Date?
        var daysOfMonth: [String: Set<Date>] = [:], seasonsOfYear: [String: Set<Int>] = [:]

        var dated = DatedCount(calendar)

        for burn in burns.sorted(by: { $0.result.endedAt < $1.result.endedAt }) {
            let end = burn.result.endedAt, today = day(end)
            guard burn.result.outcome == .completed else {
                run = 0
                clean = 0
                outDay = today
                dated.breakRun(at: end)
                continue
            }
            /// 做到了 `count`，够得上的档都给。
            func reach(_ id: String, _ count: Int, _ occasion: String = "") {
                guard let chop = chop(id: id) else { return }
                for (level, step) in chop.levels.enumerated() where count >= step.goal {
                    let award = EarnedChop(chopID: id, level: level, occasion: occasion, date: end, mold: burn.mold, duration: burn.result.plannedDuration)
                    if had.insert(award.id).inserted { fresh.append(award) }
                }
            }

            // 手艺
            if burn.isHandmade {
                handmade += 1
                reach("first", 1)
                reach("hands", handmade)
            }
            if basics.contains(burn.mold) { burned.insert(burn.mold) }
            reach("six", burned.count)
            run += 1
            reach("breath", run)

            // 坚持
            if lastDay != today {
                streak = lastDay.map { isNext($0, today) } == true ? streak + 1 : 1
                lastDay = today
                reach("days", streak)
            }
            if outDay == today {
                reach("rekindle", 1)
            } else if cleanDay != today, renewedFrom.map({ today > $0 }) ?? true {
                clean = cleanDay.map { isNext($0, today) } == true ? clean + 1 : 1
                cleanDay = today
                if clean == 7 {
                    let parts = calendar.dateComponents([.year, .month, .day], from: today)
                    reach("unbroken", 7, "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)")
                    clean = 0
                }
            }
            daysOfMonth[month(end), default: []].insert(today)
            reach("moon", daysOfMonth[month(end)]!.count, month(end))

            // 时辰。3 到 5 月是春，往后每三个月一季，12、1、2 月是冬。
            if (4..<7).contains(calendar.component(.hour, from: end)) { reach("dawn", 1) }
            seasonsOfYear[year(end), default: []].insert(calendar.component(.month, from: end) % 12 / 3)
            reach("seasons", seasonsOfYear[year(end)]!.count, year(end))

            // 搭配
            if (burn.censer, burn.incense, burn.mold) == ("censer.ru", "incense.agar", "mold.lian") { reach("rain", 1) }
            if (burn.censer, burn.incense, burn.mold) == ("censer.youer", "incense.sandal", "mold.mei") { reach("study", 1) }

            // 里程
            seconds += burn.result.plannedDuration
            for id in ["hours.100", "hours.300", "hours.1000"] { reach(id, hours(seconds)) }

            // 月令、节令
            for (id, count, occasion) in dated.add(burn) { reach(id, count, occasion) }
        }

        /// 昨天或今天做过，就还没断。
        func isAlive(_ last: Date?) -> Bool { last.map { $0 >= day(now) || isNext($0, day(now)) } ?? false }
        let whole = hours(seconds)
        return Review(fresh: fresh, tally: [
            "six": burned.count, "breath": run, "hands": handmade,
            "days": isAlive(lastDay) ? streak : 0,
            "unbroken": isAlive(cleanDay) && outDay != day(now) ? clean : 0,
            "moon": daysOfMonth[month(now)]?.count ?? 0, "seasons": seasonsOfYear[year(now)]?.count ?? 0,
            "hours.100": whole, "hours.300": whole, "hours.1000": whole,
        ].merging(dated.tally(at: now)) { $1 })
    }

    /// 满了多少小时。先补半秒，免得差一点点少算一小时。
    static func hours(_ seconds: TimeInterval) -> Int { Int((seconds + 0.5) / 3600) }
}
