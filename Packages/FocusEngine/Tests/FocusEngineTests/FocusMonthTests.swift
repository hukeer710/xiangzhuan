import Foundation
import Testing
@testable import FocusEngine

@Suite("专注月历")
struct FocusMonthTests {
    /// 固定时区和每周第一天，不随运行测试的机器变化。
    static func calendar(_ zone: String = "Asia/Shanghai", firstWeekday: Int = 1) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: zone)!
        c.firstWeekday = firstWeekday
        return c
    }

    let calendar = Self.calendar()

    /// 2026 年 12 月的某个时刻。
    func date(_ day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        date(2026, 12, day, hour: hour, minute: minute)
    }

    func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func result(_ outcome: FocusResult.Outcome = .completed, endedAt end: Date) -> FocusResult {
        FocusResult(outcome: outcome, startedAt: end - 25 * 60, endedAt: end, plannedDuration: 25 * 60)
    }

    func focusedNumbers(_ month: FocusMonth) -> [Int] { month.days.filter(\.isFocused).map(\.number) }

    @Test func 每个月的天数() {
        func count(_ year: Int, _ month: Int) -> Int {
            FocusMonth(containing: date(year, month, 10), results: [], calendar: calendar).days.count
        }
        #expect(count(2026, 12) == 31)
        #expect(count(2026, 11) == 30)
        #expect(count(2026, 2) == 28)
        #expect(count(2028, 2) == 29)
    }

    @Test func 一号前面的空格跟着每周第一天走() {
        // 2026-12-01 是星期二，2026-11-01 是星期日。
        func blanks(_ month: Int, firstWeekday: Int) -> Int {
            FocusMonth(containing: date(2026, month, 1), results: [], calendar: Self.calendar(firstWeekday: firstWeekday)).leadingBlanks
        }
        #expect(blanks(12, firstWeekday: 1) == 2)
        #expect(blanks(12, firstWeekday: 2) == 1)
        #expect(blanks(11, firstWeekday: 1) == 0)
        #expect(blanks(11, firstWeekday: 2) == 6)
    }

    @Test func 同一天的几炉加在一起() {
        let month = FocusMonth(
            containing: date(12),
            results: [result(endedAt: date(12, hour: 9)), result(endedAt: date(12, hour: 20)), result(endedAt: date(3))],
            calendar: calendar
        )
        #expect(focusedNumbers(month) == [3, 12])
        #expect(month.focusedDays == 2)
        #expect(month.days[11].completed == 2)
        #expect(month.days[11].focused == 50 * 60)
    }

    @Test func 只有熄灭的那天不标记() {
        let month = FocusMonth(
            containing: date(12),
            results: [result(.extinguished, endedAt: date(5)), result(.extinguished, endedAt: date(6, hour: 8)), result(endedAt: date(6))],
            calendar: calendar
        )
        #expect(focusedNumbers(month) == [6])
        #expect(month.days[5].completed == 1)
        #expect(month.days[5].focused == 25 * 60)
    }

    @Test func 跨零点的那炉算到烧完那天() {
        let month = FocusMonth(containing: date(12), results: [result(endedAt: date(12, hour: 0, minute: 10))], calendar: calendar)
        #expect(focusedNumbers(month) == [12])
    }

    @Test func 跨月的那炉算到下个月() {
        // 12 月 31 日 23:45 点燃，1 月 1 日 0:10 烧完。
        let results = [result(endedAt: date(2027, 1, 1, hour: 0, minute: 10))]
        let december = FocusMonth(containing: date(31), results: results, calendar: calendar)
        let january = FocusMonth(containing: december.end, results: results, calendar: calendar)
        #expect(december.focusedDays == 0)
        #expect(focusedNumbers(january) == [1])
        #expect(january.start == december.end)
    }

    @Test func 别的年份的同一个月不算() {
        let month = FocusMonth(containing: date(12), results: [result(endedAt: date(2025, 12, 12))], calendar: calendar)
        #expect(month.focusedDays == 0)
    }

    @Test func 夏令时从零点开始的那天也对得上() {
        // 智利 2026-09-06 从 0:00 直接跳到 1:00。
        let santiago = Self.calendar("America/Santiago")
        func at(_ day: Int) -> Date { santiago.date(from: DateComponents(year: 2026, month: 9, day: day, hour: 12))! }
        let month = FocusMonth(containing: at(1), results: [5, 6, 7].map { result(endedAt: at($0)) }, calendar: santiago)
        #expect(month.days.count == 30)
        #expect(focusedNumbers(month) == [5, 6, 7])
        #expect(month.days.allSatisfy { santiago.component(.day, from: $0.date) == $0.number })
    }
}
