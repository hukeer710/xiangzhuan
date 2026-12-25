import Foundation
import Testing
@testable import FocusEngine

@Suite("专注统计")
struct FocusStatsTests {
    /// 固定在上海时区，日期边界不随运行测试的机器变化。
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }()

    /// 2026-12-12 的某个时刻。
    func date(day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    /// 在某天某时烧完的一炉 25 分钟香。
    func done(day: Int, hour: Int, minute: Int = 0) -> FocusResult {
        let end = date(day: day, hour: hour, minute: minute)
        return FocusResult(outcome: .completed, startedAt: end - 25 * 60, endedAt: end, plannedDuration: 25 * 60)
    }

    func out(day: Int, hour: Int) -> FocusResult {
        let start = date(day: day, hour: hour)
        return FocusResult(outcome: .extinguished, startedAt: start, endedAt: start + 300, plannedDuration: 25 * 60)
    }

    @Test func 没有记录() {
        let stats = FocusStats(results: [], now: date(day: 12, hour: 10), calendar: calendar)
        #expect(stats == FocusStats(results: [], now: .now))
        #expect(stats.completedToday == 0 && stats.streakDays == 0 && stats.focusedTotal == 0)
    }

    @Test func 熄灭的不算进统计() {
        let stats = FocusStats(results: [done(day: 12, hour: 9), out(day: 12, hour: 8)], now: date(day: 12, hour: 10), calendar: calendar)
        #expect(stats.completedToday == 1)
        #expect(stats.completedTotal == 1)
        #expect(stats.focusedTotal == 25 * 60)
    }

    @Test func 连续天数_今天已烧() {
        let results = [done(day: 12, hour: 9), done(day: 11, hour: 20), done(day: 10, hour: 8), done(day: 8, hour: 8)]
        let stats = FocusStats(results: results, now: date(day: 12, hour: 23), calendar: calendar)
        #expect(stats.streakDays == 3)  // 12、11、10 日，9 日断开
    }

    @Test func 连续天数_今天还没烧不算断() {
        let results = [done(day: 11, hour: 9), done(day: 10, hour: 9)]
        #expect(FocusStats(results: results, now: date(day: 12, hour: 8), calendar: calendar).streakDays == 2)
        // 昨天也没烧，就断了。
        #expect(FocusStats(results: results, now: date(day: 13, hour: 8), calendar: calendar).streakDays == 0)
    }

    @Test func 只有熄灭的那天不算连续() {
        let results = [done(day: 12, hour: 9), out(day: 11, hour: 9), done(day: 10, hour: 9)]
        #expect(FocusStats(results: results, now: date(day: 12, hour: 10), calendar: calendar).streakDays == 1)
    }

    @Test func 跨零点的那炉算到烧完那天() {
        let stats = FocusStats(results: [done(day: 12, hour: 0, minute: 10)], now: date(day: 12, hour: 1), calendar: calendar)
        #expect(stats.completedToday == 1)
    }

    @Test func 按天分组_新的在前() {
        let groups = FocusStats.groupedByDay([done(day: 10, hour: 9), done(day: 12, hour: 8), done(day: 12, hour: 15)], calendar: calendar) { $0 }
        #expect(groups.map(\.records.count) == [2, 1])
        #expect(groups[0].day == date(day: 12, hour: 0))
        #expect(groups[0].records[0].endedAt == date(day: 12, hour: 15))
    }

    @Test func 分钟数_满一分钟才算() {
        #expect(FocusStats.wholeMinutes(25 * 60) == 25)
        #expect(FocusStats.wholeMinutes(12 * 60 + 59) == 12)
        #expect(FocusStats.wholeMinutes(40) == 0)
        // 时间点相减的误差不能让整 25 分钟变成 24。
        #expect(FocusStats.wholeMinutes(25 * 60 - 0.0001) == 25)
    }
}
