import FocusEngine
import SwiftUI

/// 月历：烧完过香的日子涂成橙色，今天的数字下面有个小点。点一天可以只看那天的记录。
struct FocusCalendarView: View {
    var results: [FocusResult]
    @Binding var selectedDay: Date?

    /// 正在看的月份里的任意一刻。
    @State private var shownDate: Date = .now
    @Environment(\.calendar) private var calendar

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        let month = FocusMonth(containing: shownDate, results: results, calendar: calendar)
        VStack(spacing: 12) {
            header(month)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .accessibilityHidden(true)
                }
                // 编号从 -1 往回数，不和上面星期的编号重复。
                ForEach((0..<month.leadingBlanks).map { -1 - $0 }, id: \.self) { _ in
                    Color.clear.accessibilityHidden(true)
                }
                ForEach(month.days) { dayButton($0) }
            }
            // 一行要放下七格，再大两位数就挤不下了。标题和下面的列表照常放大。
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .padding(.vertical, 4)
    }

    /// 月份和前后翻页。最早翻到第一条记录那个月，最晚到这个月。
    private func header(_ month: FocusMonth) -> some View {
        HStack {
            pageButton("上个月", systemImage: "chevron.left", to: month.start.addingTimeInterval(-1))
                .disabled(!results.contains { $0.endedAt < month.start })
            Spacer()
            VStack(spacing: 2) {
                Text(month.start.formatted(.dateTime.year().month(.wide)))
                    .font(.headline)
                Text(month.focusedDays > 0 ? "专注了 \(month.focusedDays) 天" : "这个月还没有烧完的香")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer()
            pageButton("下个月", systemImage: "chevron.right", to: month.end)
                .disabled(month.end > .now)
        }
    }

    private func pageButton(_ title: String, systemImage: String, to date: Date) -> some View {
        Button {
            shownDate = date
            // 选中的那天翻走了，下面的列表也跟着恢复。
            selectedDay = nil
        } label: {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .fontWeight(.semibold)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        // 列表的一行里有好几个按钮，不用这个样式的话点哪里都会一起触发。
        .buttonStyle(.borderless)
        .tint(.orange)
    }

    private func dayButton(_ day: FocusMonth.Day) -> some View {
        let isToday = calendar.isDateInToday(day.date)
        let isSelected = selectedDay == day.date
        let isFuture = day.date > .now
        return Button {
            selectedDay = isSelected ? nil : day.date
        } label: {
            Text("\(day.number)")
                .font(.callout.monospacedDigit())
                .fontWeight(day.isFocused || isToday ? .semibold : .regular)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(day.isFocused ? AnyShapeStyle(.black) : isFuture ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background { if day.isFocused { Circle().fill(.orange) } }
                .overlay(alignment: .bottom) {
                    if isToday {
                        Circle()
                            .fill(day.isFocused ? AnyShapeStyle(.black) : AnyShapeStyle(.orange))
                            .frame(width: 4, height: 4)
                            .padding(.bottom, 4)
                    }
                }
                .padding(4)
                .overlay { if isSelected { Circle().strokeBorder(.primary, lineWidth: 2) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(Self.spokenLabel(day, isToday: isToday))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHidden(isFuture)
    }

    /// 从日历的每周第一天排起，比如 日 一 二 三 四 五 六。
    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private static func spokenLabel(_ day: FocusMonth.Day, isToday: Bool) -> String {
        var parts = [day.date.formatted(.dateTime.month().day().weekday(.wide))]
        if isToday { parts.append("今天") }
        parts.append(day.isFocused ? "烧完 \(day.completed) 炉，专注 \(Int(day.focused / 60)) 分钟" : "没有烧完的香")
        return parts.joined(separator: "，")
    }
}

#Preview {
    @Previewable @State var selectedDay: Date?
    let results = [0, 1, 2, 5, 9, 33].map { daysAgo in
        let end = Date.now.addingTimeInterval(-Double(daysAgo) * 86400)
        return FocusResult(outcome: .completed, startedAt: end - 1500, endedAt: end, plannedDuration: 1500)
    }
    List { FocusCalendarView(results: results, selectedDay: $selectedDay) }
        .preferredColorScheme(.dark)
}
