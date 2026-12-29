import Foundation
import Testing
@testable import FocusEngine

@Suite("统计")
struct FocusReviewTests {
    let calendar = FocusMonthTests.calendar()

    func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func burned(_ minutes: Double = 25, _ outcome: FocusResult.Outcome = .completed, endedAt end: Date) -> FocusResult {
        FocusResult(outcome: outcome, startedAt: end - minutes * 60, endedAt: end, plannedDuration: minutes * 60)
    }

    func review(_ span: FocusReview.Span, at date: Date, now: Date? = nil, _ results: [FocusResult]) -> FocusReview {
        FocusReview(span, containing: date, results: results, now: now ?? date, calendar: calendar)
    }

    @Test func 一周七根一月按天一年十二根() {
        let day = date(2026, 12, 29)
        #expect(review(.week, at: day, []).bars.count == 7)
        #expect(review(.month, at: day, []).bars.count == 31)
        #expect(review(.month, at: date(2028, 2, 3), []).bars.count == 29)
        #expect(review(.year, at: day, []).bars.count == 12)
    }

    @Test func 一周从哪天开始跟着日历走() {
        // 2026-12-29 是星期二。
        #expect(review(.week, at: date(2026, 12, 29), []).start == date(2026, 12, 27, hour: 0))
        let monday = FocusReview(.week, containing: date(2026, 12, 29), results: [], now: date(2026, 12, 29), calendar: FocusMonthTests.calendar(firstWeekday: 2))
        #expect(monday.start == date(2026, 12, 28, hour: 0))
    }

    @Test func 只算烧完的() {
        let day = date(2026, 12, 29)
        let r = review(.week, at: day, [burned(endedAt: day), burned(10, .extinguished, endedAt: day)])
        #expect(r.completed == 1)
        #expect(r.focused == 25 * 60)
        #expect(r.focusedDays == 1)
    }

    @Test func 同一天几炉加在一根上天数只算一天() {
        let r = review(.week, at: date(2026, 12, 29), [
            burned(25, endedAt: date(2026, 12, 28, hour: 9)), burned(40, endedAt: date(2026, 12, 28, hour: 21)), burned(10, endedAt: date(2026, 12, 29, hour: 8)),
        ])
        #expect(r.bars.map(\.completed) == [0, 2, 1, 0, 0, 0, 0])
        #expect(r.bars[1].focused == 65 * 60)
        #expect(r.focusedDays == 2)
    }

    @Test func 跨过半夜的算在烧完那天() {
        // 23:50 点燃，第二天 00:15 烧完，正好跨进新的一周。
        let r = review(.week, at: date(2026, 12, 29), [burned(endedAt: date(2026, 12, 27, hour: 0) + 15 * 60)])
        #expect(r.bars[0].completed == 1)
    }

    @Test func 刚好在交界上的只算进后一段() {
        let edge = [burned(endedAt: date(2026, 12, 1, hour: 0))]
        #expect(review(.month, at: date(2026, 12, 5), edge).completed == 1)
        #expect(review(.month, at: date(2026, 11, 5), now: date(2026, 12, 5), edge).completed == 0)
    }

    @Test func 看一年时按月加起来() {
        let r = review(.year, at: date(2026, 12, 29), [burned(endedAt: date(2026, 1, 1)), burned(endedAt: date(2026, 1, 31)), burned(endedAt: date(2026, 12, 2)), burned(endedAt: date(2025, 12, 31))])
        #expect(r.bars.map(\.completed) == [2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1])
        #expect(r.completed == 3)
    }

    @Test func 图上每一根加起来等于总数() {
        let results = (0..<400).map { burned(Double(10 + $0 % 50), endedAt: date(2026, 12, 29) - Double($0) * 86400) }
        for span in FocusReview.Span.allCases {
            let r = review(span, at: date(2026, 12, 29), results)
            #expect(r.bars.reduce(0) { $0 + $1.focused } == r.focused)
            #expect(r.bars.reduce(0) { $0 + $1.completed } == r.completed)
        }
    }

    @Test func 没过完时只和前一段的同一时刻比() {
        let now = date(2026, 12, 29)
        let earlier = burned(10, endedAt: date(2026, 12, 22, hour: 11)), later = burned(40, endedAt: date(2026, 12, 22, hour: 13))
        let r = review(.week, at: now, [earlier, later])
        #expect(r.isCurrent)
        #expect(r.previousFocused == 10 * 60)
    }

    @Test func 过完的和前一整段比() {
        let r = review(.week, at: date(2026, 12, 22), now: date(2026, 12, 29), [burned(10, endedAt: date(2026, 12, 13)), burned(40, endedAt: date(2026, 12, 19, hour: 23))])
        #expect(!r.isCurrent)
        #expect(r.previousFocused == 50 * 60)
    }

    @Test(arguments: [30, 31]) func 上个月天数不够时算到月底(day: Int) {
        let r = review(.month, at: date(2026, 3, day, hour: 9), [burned(endedAt: date(2026, 2, 28, hour: 22))])
        #expect(r.previousFocused == 25 * 60)
    }

    @Test func 今年和去年同月同日比() {
        let r = review(.year, at: date(2026, 6, 15), [burned(10, endedAt: date(2025, 6, 15, hour: 11)), burned(40, endedAt: date(2025, 6, 15, hour: 13))])
        #expect(r.previousFocused == 10 * 60)
    }

    @Test func 换夏令时那周还是七根() {
        // 纽约 2026-03-08 少一小时，2026-11-01 多一小时。
        let newYork = FocusMonthTests.calendar("America/New_York")
        for (month, day) in [(3, 10), (11, 3)] {
            let now = newYork.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
            let r = FocusReview(.week, containing: now, results: [burned(endedAt: now)], now: now, calendar: newYork)
            #expect(r.bars.count == 7)
            #expect(r.bars[2].completed == 1)
        }
    }
}
