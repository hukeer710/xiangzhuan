import Foundation
import Testing
@testable import FocusEngine

@Suite("印章的判定")
struct ChopBookTests {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }()

    /// 从 2027 年 3 月 1 日起第 `day` 天的几点烧完。
    static func at(_ day: Int, _ hour: Int = 20, _ minute: Int = 0) -> Date {
        let start = calendar.date(from: DateComponents(year: 2027, month: 3, day: 1))!
        return calendar.date(byAdding: DateComponents(day: day, hour: hour, minute: minute), to: start)!
    }

    static func burn(_ end: Date, _ outcome: FocusResult.Outcome = .completed, minutes: Double = 25, mold: String = "mold.lian", censer: String = "censer.bo", incense: String = "incense.cypress", handmade: Bool = true) -> Burn {
        Burn(FocusResult(outcome: outcome, startedAt: end - minutes * 60, endedAt: end, plannedDuration: minutes * 60),
             mold: mold, censer: censer, incense: incense, isHandmade: handmade)
    }

    static func review(_ burns: [Burn], earned: [EarnedChop] = [], now: Date? = nil, calendar: Calendar = calendar) -> ChopBook.Review {
        ChopBook.review(burns, earned: earned, now: now ?? burns.map(\.result.endedAt).max() ?? at(0), calendar: calendar)
    }
    static func ids(_ burns: [Burn], earned: [EarnedChop] = []) -> Set<String> { Set(review(burns, earned: earned).fresh.map(\.id)) }

    @Test("一共 15 枚，五类都有，id 不重复")
    func book() {
        #expect(ChopBook.all.count == 15)
        #expect(Set(ChopBook.all.map(\.id)).count == 15)
        for category in ChopCategory.allCases { #expect(!ChopBook.chops(in: category).isEmpty) }
        for chop in ChopBook.all { #expect(chop.levels.map(\.goal) == chop.levels.map(\.goal).sorted()) }
        // 判定里写死的收藏品要真的存在。
        for id in ["censer.ru", "incense.agar", "mold.lian", "censer.youer", "incense.sandal", "mold.mei"] { #expect(Catalog.item(id: id) != nil) }
    }

    @Test("没有记录就什么都没有")
    func empty() {
        let result = Self.review([])
        #expect(result.fresh.isEmpty)
        #expect(result.tally.values.allSatisfy { $0 == 0 })
    }

    @Test("初香要亲手打，而且要烧完")
    func first() {
        #expect(!Self.ids([Self.burn(Self.at(0), .extinguished)]).contains("first/0"))
        #expect(!Self.ids([Self.burn(Self.at(0), handmade: false)]).contains("first/0"))
        let award = Self.review([Self.burn(Self.at(0), handmade: false), Self.burn(Self.at(1), minutes: 40, mold: "mold.mei"), Self.burn(Self.at(2))])
            .fresh.first { $0.chopID == "first" }
        #expect(award?.date == Self.at(1))
        #expect(award?.mold == "mold.mei")
        #expect(award?.duration == 2400)
    }

    @Test("六合要六种基础篆模，别的模具不算")
    func six() {
        let basics = ["lian", "yun", "ruyi", "mei", "shou", "fu"].map { "mold.\($0)" }
        let five = basics.dropLast().enumerated().map { Self.burn(Self.at($0), mold: $1) } + [Self.burn(Self.at(6), mold: "mold.hulu")]
        #expect(!Self.ids(five).contains("six/0"))
        #expect(Self.review(five).tally["six"] == 5)
        #expect(Self.ids(five + [Self.burn(Self.at(7), mold: basics[5])]).contains("six/0"))
    }

    @Test("一气：灭了就从头数，够了再灭也不收回")
    func breath() {
        func row(_ n: Int, from: Int) -> [Burn] { (0..<n).map { Self.burn(Self.at(0, 0, (from + $0) * 26), minutes: 25) } }
        let out = [Self.burn(Self.at(0, 0, 9 * 26 + 5), .extinguished)]
        #expect(!Self.ids(row(9, from: 0) + out + row(9, from: 10)).contains("breath/0"))
        let ten = Self.review(row(10, from: 0) + [Self.burn(Self.at(0, 0, 10 * 26), .extinguished)])
        #expect(ten.fresh.contains { $0.id == "breath/0" })
        #expect(ten.tally["breath"] == 0)
        #expect(Self.ids(row(30, from: 0)).isSuperset(of: ["breath/0", "breath/1"]))
    }

    @Test("百工只算亲手打的")
    func hands() {
        let burns = (0..<100).map { Self.burn(Self.at($0)) }
        #expect(Self.ids(burns).contains("hands/0"))
        #expect(!Self.ids(burns.dropLast() + [Self.burn(Self.at(99), handmade: false)]).contains("hands/0"))
    }

    @Test("七日：断一天就从头数；香灭了不影响")
    func days() {
        let six = (0..<6).map { Self.burn(Self.at($0)) }
        #expect(!Self.ids(six + [Self.burn(Self.at(7))]).contains("days/0"))
        let week = six + [Self.burn(Self.at(3, 9), .extinguished), Self.burn(Self.at(6))]
        #expect(Self.ids(week).contains("days/0"))
        #expect(Self.review(week).fresh.first { $0.id == "days/0" }?.date == Self.at(6))
        #expect(Self.ids((0..<100).map { Self.burn(Self.at($0)) }).isSuperset(of: ["days/0", "days/1", "days/2"]))
    }

    @Test("今天还没烧不算断，过了零点才断")
    func streakAlive() {
        let burns = (0..<4).map { Self.burn(Self.at($0)) }
        #expect(Self.review(burns, now: Self.at(4, 23, 59)).tally["days"] == 4)
        #expect(Self.review(burns, now: Self.at(5, 0, 1)).tally["days"] == 0)
        #expect(Self.review(burns, now: Self.at(4, 23)).tally["unbroken"] == 4)
        #expect(Self.review(burns, now: Self.at(5, 1)).tally["unbroken"] == 0)
    }

    @Test("无灭：灭过的那天不算，从第二天重新数")
    func unbroken() {
        let week = (0..<7).map { Self.burn(Self.at($0)) }
        #expect(Self.ids(week).contains { $0.hasPrefix("unbroken") })
        let out = Self.burn(Self.at(2, 9), .extinguished)
        #expect(!Self.ids(week + [out]).contains { $0.hasPrefix("unbroken") })
        // 第 2 天灭了，从第 3 天数起，第 9 天满。
        let longer = (0..<10).map { Self.burn(Self.at($0)) } + [out]
        #expect(Self.review(longer).fresh.first { $0.chopID == "unbroken" }?.date == Self.at(9))
        #expect(!Self.ids(Array(longer.dropLast(2)) + [out]).contains { $0.hasPrefix("unbroken") })
    }

    @Test("无灭得到后重新数 7 天，可以再得；保存过的不会重复给")
    func unbrokenAgain() {
        let burns = (0..<14).map { Self.burn(Self.at($0)) }
        let all = Self.review(burns).fresh.filter { $0.chopID == "unbroken" }
        #expect(all.map(\.date) == [Self.at(6), Self.at(13)])
        #expect(Self.review(Array(burns.prefix(13))).fresh.filter { $0.chopID == "unbroken" }.count == 1)
        // 一炉一炉地判，结果和一次算完一样。
        var saved: [EarnedChop] = []
        for n in 1...14 { saved += Self.review(Array(burns.prefix(n)), earned: saved).fresh }
        #expect(Set(saved.map(\.id)) == Self.ids(burns))
        #expect(Self.ids(burns, earned: saved).isEmpty)
    }

    @Test("月圆每个月可以得一次")
    func moon() {
        let march = (0..<20).map { Self.burn(Self.at($0)) }, april = (31..<51).map { Self.burn(Self.at($0)) }
        #expect(!Self.ids(Array(march.dropLast()) + [Self.burn(Self.at(18, 21))]).contains("moon/0/2027-03"))
        #expect(Self.ids(march + april).isSuperset(of: ["moon/0/2027-03", "moon/0/2027-04"]))
        #expect(Self.review(march, now: Self.at(32)).tally["moon"] == 0)
    }

    @Test("重燃要当天、要在灭了之后")
    func rekindle() {
        #expect(Self.ids([Self.burn(Self.at(0, 9), .extinguished), Self.burn(Self.at(0, 20))]).contains("rekindle/0"))
        #expect(!Self.ids([Self.burn(Self.at(0, 9), .extinguished), Self.burn(Self.at(1, 9))]).contains("rekindle/0"))
        #expect(!Self.ids([Self.burn(Self.at(0, 9)), Self.burn(Self.at(0, 20), .extinguished)]).contains("rekindle/0"))
    }

    @Test("晓香看烧完的时刻：4 点整算，7 点整不算", arguments: [(3, 59, false), (4, 0, true), (6, 59, true), (7, 0, false)])
    func dawn(_ hour: Int, _ minute: Int, _ counts: Bool) {
        #expect(Self.ids([Self.burn(Self.at(0, hour, minute))]).contains("dawn/0") == counts)
    }

    @Test("四时要在同一年里集齐")
    func seasons() {
        func on(_ year: Int, _ month: Int) -> Burn { Self.burn(Self.calendar.date(from: DateComponents(year: year, month: month, day: 10, hour: 12))!) }
        #expect(Self.ids([on(2027, 2), on(2027, 5), on(2027, 8), on(2027, 11)]).contains("seasons/0/2027"))
        // 12 月也是冬天。
        #expect(Self.ids([on(2027, 3), on(2027, 6), on(2027, 9), on(2027, 12)]).contains("seasons/0/2027"))
        #expect(!Self.ids([on(2027, 5), on(2027, 8), on(2027, 11), on(2028, 1)]).contains { $0.hasPrefix("seasons") })
    }

    @Test("搭配要三样都对")
    func pairing() {
        #expect(Self.ids([Self.burn(Self.at(0), mold: "mold.lian", censer: "censer.ru", incense: "incense.agar")]).contains("rain/0"))
        #expect(!Self.ids([Self.burn(Self.at(0), mold: "mold.yun", censer: "censer.ru", incense: "incense.agar")]).contains("rain/0"))
        #expect(Self.ids([Self.burn(Self.at(0), mold: "mold.mei", censer: "censer.youer", incense: "incense.sandal")]).contains("study/0"))
    }

    @Test("里程按小时算，熄灭的不算")
    func milestones() {
        let fifty = (0..<50).map { Self.burn(Self.at($0), minutes: 120, mold: "mold.fu") }
        #expect(Self.ids(fifty).contains("hours.100/0"))
        #expect(!Self.ids(Array(fifty.dropLast()) + [Self.burn(Self.at(50), .extinguished, minutes: 120)]).contains("hours.100/0"))
        #expect(Self.review(Array(fifty.dropLast())).tally["hours.100"] == 98)
    }

    @Test("换了时区重算，得到过的不收回，也不重复给")
    func timeZone() {
        let burns = (0..<20).map { Self.burn(Self.at($0, 1)) }
        let saved = Self.review(burns).fresh
        var other = Self.calendar
        other.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let again = Self.review(burns, earned: saved, calendar: other).fresh
        #expect(Set(again.map(\.id)).isDisjoint(with: saved.map(\.id)))
        #expect(!again.contains { $0.chopID == "days" || $0.chopID == "unbroken" })
    }
}
