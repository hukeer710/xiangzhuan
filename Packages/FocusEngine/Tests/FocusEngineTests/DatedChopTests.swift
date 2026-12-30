import Foundation
import Testing
@testable import FocusEngine

@Suite("月令印和节令印")
struct DatedChopTests {
    typealias Book = ChopBookTests
    static let calendar = Book.calendar

    static func on(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 20, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
    static func ids(_ burns: [Burn], _ prefix: String) -> Set<String> { Book.ids(burns).filter { $0.hasPrefix(prefix) } }
    static func days(_ window: DateInterval?) -> [Int]? {
        guard let window else { return nil }
        let a = calendar.dateComponents([.month, .day], from: window.start), b = calendar.dateComponents([.month, .day], from: window.end - 1)
        return [a.month!, a.day!, b.month!, b.day!]
    }

    @Test("12 枚月令印都有三档，9 枚节令印，id 不和常设的重复")
    func book() {
        #expect(ChopBook.monthly.count == 12)
        #expect(ChopBook.monthly.allSatisfy { $0.levels.count == 3 && $0.levels.map(\.goal) == $0.levels.map(\.goal).sorted() })
        #expect(ChopBook.festivals.count == 9)
        #expect(Set((ChopBook.all + ChopBook.monthly + ChopBook.festivals).map(\.id)).count == 36)
        // 一月和七月是同一种挑战。
        for i in 0..<6 { #expect(ChopBook.monthly[i].levels.map(\.rule) == ChopBook.monthly[i + 6].levels.map(\.rule)) }
    }

    @Test("节日篆模跟着春节那几天开放，前后一分钟都不算")
    func openFestivals() {
        func open(_ date: Date) -> Bool { ChopBook.openFestivals(at: date, calendar: Self.calendar).contains("festival.spring") }
        #expect(!open(Self.on(2027, 2, 5, 23, 59)))
        #expect(open(Self.on(2027, 2, 6, 0, 0)))
        #expect(open(Self.on(2027, 2, 12, 23, 59)))
        #expect(!open(Self.on(2027, 2, 13, 0, 0)))
        #expect(ChopBook.openFestivals(at: Self.on(2026, 12, 31), calendar: Self.calendar) == ["festival.newyear"])
        #expect(ChopBook.openFestivals(at: Self.on(2027, 1, 1), calendar: Self.calendar) == ["festival.newyear"])
    }

    @Test("提前一周算快到了，过完就不算")
    func nearFestivals() {
        func near(_ date: Date) -> Set<String> { ChopBook.openFestivals(at: date, daysAhead: 7, calendar: Self.calendar) }
        // 元旦 12 月 31 日开始，春节 2 月 6 日开始、12 日结束。
        #expect(near(Self.on(2026, 12, 23, 23, 59)) == ["festival.solstice"])
        #expect(near(Self.on(2026, 12, 24, 0, 0)) == ["festival.newyear"])
        #expect(near(Self.on(2027, 1, 1, 23, 59)) == ["festival.newyear"])
        #expect(near(Self.on(2027, 1, 2, 0, 0)).isEmpty)
        #expect(!near(Self.on(2027, 1, 29, 23, 59)).contains("festival.spring"))
        #expect(near(Self.on(2027, 1, 30, 0, 0)).contains("festival.spring"))
        #expect(near(Self.on(2027, 2, 12, 23, 59)).contains("festival.spring"))
        #expect(!near(Self.on(2027, 2, 13, 0, 0)).contains("festival.spring"))
    }

    @Test("2027 年的节日期限和规则文档一致", arguments: [
        ("newyear", [12, 31, 1, 1]), ("spring", [2, 6, 2, 12]), ("lantern", [2, 18, 2, 22]), ("qingming", [4, 4, 4, 6]), ("dragonboat", [6, 7, 6, 9]),
        ("qixi", [8, 7, 8, 9]), ("midautumn", [9, 14, 9, 16]), ("chongyang", [10, 7, 10, 9]), ("solstice", [12, 21, 12, 23]),
    ])
    func windows(_ id: String, _ expected: [Int]) throws {
        let chop = try #require(ChopBook.chop(id: "festival.\(id)"))
        #expect(Self.days(ChopBook.issue(chop, occasion: "2027", calendar: Self.calendar)?.window) == expected)
    }

    @Test("有闰月的年份，农历节日也对", arguments: [
        // 2025 闰六月，2028 闰五月，2031 闰三月。
        (2025, "spring", [1, 29]), (2025, "qixi", [8, 28]), (2025, "midautumn", [10, 5]), (2028, "spring", [1, 26]), (2028, "dragonboat", [5, 26]),
        (2028, "midautumn", [10, 2]), (2031, "spring", [1, 23]), (2031, "dragonboat", [6, 22]), (2031, "chongyang", [10, 23]),
    ])
    func leapYears(_ year: Int, _ id: String, _ start: [Int]) throws {
        let chop = try #require(ChopBook.chop(id: "festival.\(id)"))
        #expect(Self.days(ChopBook.issue(chop, occasion: "\(year)", calendar: Self.calendar)?.window)?.prefix(2).map { $0 } == start)
    }

    @Test("元旦跨年，算新的一年")
    func newYear() {
        #expect(Self.ids([Book.burn(Self.on(2026, 12, 31, 0, 1))], "festival") == ["festival.newyear/0/2027"])
        #expect(Self.ids([Book.burn(Self.on(2027, 1, 1, 23, 59))], "festival") == ["festival.newyear/0/2027"])
        #expect(Self.ids([Book.burn(Self.on(2027, 1, 2, 0, 1)), Book.burn(Self.on(2026, 12, 30, 23, 59))], "festival").isEmpty)
        #expect(Self.ids([Book.burn(Self.on(2026, 12, 31)), Book.burn(Self.on(2027, 12, 31))], "festival").count == 2)
    }

    @Test("春节要三天，七夕要两炉")
    func counted() {
        #expect(Self.ids([Book.burn(Self.on(2027, 2, 6, 9)), Book.burn(Self.on(2027, 2, 6, 12)), Book.burn(Self.on(2027, 2, 7))], "festival").isEmpty)
        let three = [6, 8, 12].map { Book.burn(Self.on(2027, 2, $0)) }
        #expect(Self.ids(three, "festival") == ["festival.spring/0/2027"])
        #expect(Book.review(Array(three.prefix(2)), now: Self.on(2027, 2, 9)).tally["festival.spring"] == 2)
        #expect(Book.review(Array(three.prefix(2)), now: Self.on(2027, 2, 13)).tally["festival.spring"] == nil)
        #expect(Self.ids([Book.burn(Self.on(2027, 8, 8))], "festival").isEmpty)
        #expect(Self.ids([Book.burn(Self.on(2027, 8, 8, 9)), Book.burn(Self.on(2027, 8, 8))], "festival") == ["festival.qixi/0/2027"])
    }

    @Test("清明要亲手打，中秋要晚上，重阳要一小时，冬至要四十分钟")
    func conditions() {
        #expect(Self.ids([Book.burn(Self.on(2027, 4, 5), handmade: false)], "festival").isEmpty)
        #expect(!Self.ids([Book.burn(Self.on(2027, 4, 5))], "festival").isEmpty)
        #expect(Self.ids([Book.burn(Self.on(2027, 9, 15, 17, 59))], "festival").isEmpty)
        #expect(!Self.ids([Book.burn(Self.on(2027, 9, 15, 18, 0))], "festival").isEmpty)
        #expect(Self.ids([Book.burn(Self.on(2027, 10, 8), minutes: 59)], "festival").isEmpty)
        #expect(!Self.ids([Book.burn(Self.on(2027, 10, 8), minutes: 60)], "festival").isEmpty)
        #expect(Self.ids([Book.burn(Self.on(2027, 12, 22), minutes: 39)], "festival").isEmpty)
        #expect(!Self.ids([Book.burn(Self.on(2027, 12, 22), minutes: 40)], "festival").isEmpty)
        #expect(Self.ids([Book.burn(Self.on(2027, 12, 25), .extinguished)], "festival").isEmpty)
    }

    @Test("六种挑战都在刚好做到时得到石印", arguments: [
        (1, 8, 25.0, "mold.lian"), (3, 5, 60.0, "mold.lian"), (4, 6, 25.0, "mold.lian"), (5, 3, 40.0, "mold.lian"), (6, 5, 25.0, "mold.lian"),
    ])
    func monthlyStone(_ month: Int, _ goal: Int, _ minutes: Double, _ mold: String) {
        let burns = (1...goal).map { Book.burn(Self.on(2027, month, $0 + 9), minutes: minutes, mold: mold) }
        #expect(Self.ids(burns, "month") == ["month.\(month)/0/2027"])
        #expect(Self.ids(burns.dropLast(), "month").isEmpty)
        #expect(Book.review(burns).tally["month.\(month)"] == goal)
    }

    @Test("百样数不同的图案，没存图案的不算")
    func monthlyMolds() {
        let molds = ["mold.lian", "mold.yun", "mold.ruyi"]
        #expect(Self.ids(molds.enumerated().map { Book.burn(Self.on(2027, 2, $0 + 20), mold: $1) }, "month") == ["month.2/0/2027"])
        #expect(Self.ids(["mold.lian", "mold.lian", "mold.yun", ""].enumerated().map { Book.burn(Self.on(2027, 2, $0 + 20), mold: $1) }, "month").isEmpty)
    }

    @Test("同一个月里升成铜印、玉印；下个月从头算")
    func monthlyTiers() {
        let burns = (1...22).map { Book.burn(Self.on(2027, 1, $0)) }
        #expect(Self.ids(burns, "month.1/") == ["month.1/0/2027", "month.1/1/2027", "month.1/2/2027"])
        #expect(Book.review(burns).fresh.first { $0.id == "month.1/1/2027" }?.date == Self.on(2027, 1, 15))
        #expect(Book.review(burns, now: Self.on(2027, 2, 1)).tally["month.2"] == 0)
        #expect(Book.review(burns, now: Self.on(2027, 2, 1)).tally["month.1"] == nil)
    }

    @Test("安稳：灭了从头数，上个月连着的不带过来")
    func monthlySteady() {
        let june = (1...4).map { Book.burn(Self.on(2027, 6, $0)) }
        #expect(Self.ids(june + [Book.burn(Self.on(2027, 6, 5), .extinguished), Book.burn(Self.on(2027, 6, 6))], "month").isEmpty)
        #expect(Self.ids([Book.burn(Self.on(2027, 5, 31))] + june, "month.6").isEmpty)
        #expect(Self.ids(june + [Book.burn(Self.on(2027, 6, 30))], "month.6") == ["month.6/0/2027"])
    }

    @Test("第二年是新的一枚，保存过的不重复给")
    func everyYear() {
        let burns = [2027, 2028].flatMap { y in (1...8).map { Book.burn(Self.on(y, 7, $0)) } }
        let saved = Book.review(burns).fresh
        #expect(Set(saved.filter { $0.chopID == "month.7" }.map(\.issueID)) == ["month.7/2027", "month.7/2028"])
        #expect(Book.review(burns, earned: saved).fresh.isEmpty)
    }

    @Test("下一个节日：得到了就看再下一个；还剩几天连今天算")
    func upcoming() throws {
        let now = Self.on(2026, 12, 27)
        let next = try #require(ChopBook.festivalIssue(at: now, calendar: Self.calendar))
        #expect(next.id == "festival.newyear/2027")
        #expect(!next.isOpen(at: now))
        #expect(next.isOpen(at: Self.on(2026, 12, 31)))
        #expect(next.daysLeft(at: Self.on(2026, 12, 31), calendar: Self.calendar) == 2)
        #expect(next.daysLeft(at: Self.on(2027, 1, 1, 23), calendar: Self.calendar) == 1)
        #expect(ChopBook.festivalIssue(at: now, earned: [next.id], calendar: Self.calendar)?.id == "festival.spring/2027")
        #expect(ChopBook.festivalIssue(at: Self.on(2027, 12, 27), calendar: Self.calendar)?.id == "festival.newyear/2028")
        #expect(ChopBook.monthIssue(at: now, calendar: Self.calendar).id == "month.12/2026")
    }

    @Test("手机用佛历时，年份还是公历")
    func otherCalendar() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = Self.calendar.timeZone
        let fresh = Book.review([Book.burn(Self.on(2027, 12, 22), minutes: 40)], calendar: buddhist).fresh
        #expect(fresh.contains { $0.id == "festival.solstice/0/2027" })
        #expect(ChopBook.monthIssue(at: Self.on(2027, 3, 1), calendar: buddhist).id == "month.3/2027")
    }
}
