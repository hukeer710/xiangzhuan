import Charts
import FocusEngine
import SwiftUI

/// 统计：按周、月、年回头看，一共专注多久，哪天多哪天少，时间花在什么上。只摆数字，不打分。
struct ReviewView: View {
    var records: [FocusRecord]
    /// 只看一个标签时，就不用再按标签分了。
    var showsTags: Bool
    @Environment(FocusModel.self) private var focus
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var span = FocusReview.Span.week
    /// 正在看的那一段里的任意一刻。
    @State private var shownDate: Date = .now
    /// 按着图上的第几根。
    @State private var picked: Int?

    var body: some View {
        let review = FocusReview(span, containing: shownDate, results: records.map(\.result), now: .now, calendar: calendar)
        List {
            Section {
                VStack(spacing: Gap.block) {
                    header(review)
                    summary(review)
                    chart(review).padding(.top, Gap.tight)
                }
                .padding(.vertical, 4)
            } header: {
                Picker("时间范围", selection: $span) {
                    Text("周").tag(FocusReview.Span.week)
                    Text("月").tag(FocusReview.Span.month)
                    Text("年").tag(FocusReview.Span.year)
                }
                .pickerStyle(.segmented)
                .textCase(nil)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: Gap.block, trailing: 0))
            }

            Section {
                let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Gap.block)) : AnyLayout(HStackLayout())
                row {
                    StatCell(value: "\(review.completed)", unit: "炉", label: "烧完")
                    StatCell(value: "\(review.focusedDays)", unit: "天", label: "专注天数")
                    StatCell(value: "\(review.completed == 0 ? 0 : FocusStats.wholeMinutes(review.focused / Double(review.completed)))", unit: "分钟", label: "平均每炉")
                }
                .listRowBackground(Color.clear)
            }

            if showsTags, review.focused > 0 {
                Section {
                    let shares = tagShares(review)
                    ForEach(shares, id: \.name) { TagShareRow(share: $0, longest: shares.map(\.focused).max() ?? 1) }
                        .listRowSeparator(.hidden)
                } header: {
                    Text("标签分布").font(TextLevel.note.font).foregroundStyle(.secondary).inked(15)
                        .textCase(nil)
                        .listRowInsets(EdgeInsets(top: 0, leading: Gap.pair, bottom: Gap.pair, trailing: Gap.pair))
                }
            }
        }
        .listSectionSpacing(Gap.block)
        .environment(\.defaultMinListHeaderHeight, 0)
        .contentMargins(.horizontal, Gap.block, for: .scrollContent)
        .contentMargins(.top, Gap.pair, for: .scrollContent)
        .onChange(of: span) { (shownDate, picked) = (.now, nil) }
    }

    // MARK: 哪一段

    private func header(_ review: FocusReview) -> some View {
        HStack {
            pageButton("上一\(unit(review))", systemImage: "chevron.left", to: review.start.addingTimeInterval(-1))
                .disabled(!records.contains { $0.endedAt < review.start })
            Spacer()
            Text(title(review)).textLevel(.title).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Spacer()
            pageButton("下一\(unit(review))", systemImage: "chevron.right", to: review.end).disabled(review.end > .now)
        }
    }

    private func unit(_ review: FocusReview) -> String {
        switch review.span {
        case .week: "周"
        case .month: "月"
        case .year: "年"
        }
    }

    private func pageButton(_ title: String, systemImage: String, to date: Date) -> some View {
        Button { (shownDate, picked) = (date, nil) } label: {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly).fontWeight(.semibold)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .tint(.orange)
    }

    private func title(_ review: FocusReview) -> String {
        switch review.span {
        case .week:
            if review.isCurrent { return "本周" }
            let last = review.end.addingTimeInterval(-1)
            return "\(review.start.formatted(.dateTime.month().day())) – \(last.formatted(.dateTime.month().day()))"
        case .month: return review.start.formatted(.dateTime.year().month(.wide))
        case .year: return review.start.formatted(.dateTime.year())
        }
    }

    // MARK: 总数

    /// 平时是这一段的总数；按着图上的一根时，换成那一根的。
    private func summary(_ review: FocusReview) -> some View {
        let bar = picked.flatMap { review.bars.indices.contains($0) ? review.bars[$0] : nil }
        return VStack(spacing: Gap.pair) {
            Quantity(RecordText.duration(bar?.focused ?? review.focused, zero: "0 分钟"), size: .hero)
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(bar.map { barName($0, review) } ?? comparison(review)).textLevel(.note).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// 这一段还没过完时，只和上一段的同一时刻比，不拿半年去比一整年。
    private func comparison(_ review: FocusReview) -> String {
        guard review.focused > 0 else { return review.isCurrent ? "暂无烧完的香" : "没有烧完的香" }
        guard review.previousFocused > 0 else { return "累计专注" }
        let other = switch review.span {
        case .week: review.isCurrent ? "上周" : "前一周"
        case .month: review.isCurrent ? "上个月" : "前一个月"
        case .year: review.isCurrent ? "去年" : "前一年"
        }
        let change = FocusStats.wholeMinutes(review.focused) - FocusStats.wholeMinutes(review.previousFocused)
        guard change != 0 else { return "与\(other)持平" }
        return "相比\(other)\(change > 0 ? "多" : "少")专注了 \(RecordText.duration(TimeInterval(abs(change) * 60)))"
    }

    private func barName(_ bar: FocusReview.Bar, _ review: FocusReview) -> String {
        let when = review.span == .year ? bar.start.formatted(.dateTime.month(.wide)) : bar.start.formatted(.dateTime.month().day().weekday())
        return bar.completed > 0 ? "\(when) · \(bar.completed) 炉" : when
    }

    // MARK: 趋势

    /// 一根根像插着的线香。没烧的日子留一小截灰，还没到的日子空着。
    private func chart(_ review: FocusReview) -> some View {
        let scale = Scale(review.bars.map(\.focused).max() ?? 0)
        let width: CGFloat = review.span == .month ? 5 : 10
        return Chart(Array(review.bars.enumerated()), id: \.element.id) { index, bar in
            let isPast = bar.start <= .now
            BarMark(x: .value("日期", index), y: .value("时长", max(bar.focused / scale.unit, isPast ? scale.top * 0.018 : 0)), width: .fixed(width))
                .cornerRadius(width / 2)
                .foregroundStyle(bar.focused > 0 ? Color.orange : .white.opacity(0.22))
                .opacity(picked == nil || picked == index ? 1 : 0.35)
        }
        .chartXScale(domain: -0.5...Double(review.bars.count) - 0.5)
        .chartYScale(domain: 0...scale.top)
        .chartXAxis {
            AxisMarks(values: labelled(review)) { value in
                AxisValueLabel(anchor: .top) {
                    if let i = value.as(Int.self), review.bars.indices.contains(i) { Text(axisName(i, review)) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, scale.top / 2, scale.top]) { value in
                AxisGridLine().foregroundStyle(.white.opacity(0.09))
                AxisValueLabel {
                    if let y = value.as(Double.self), y > 0 { Text("\(y.formatted(.number.precision(.fractionLength(0...1)))) \(scale.name)") }
                }
            }
        }
        // 按住显示那一根，左右滑着看，松手恢复。
        .chartXSelection(value: $picked)
        .frame(height: 180)
        // 旁白一根根读。交给图表自己的话，根数多时会并成几组，只报波动。
        .accessibilityChildren {
            HStack(spacing: 0) {
                ForEach(review.bars) { bar in
                    Rectangle()
                        .accessibilityLabel(barName(bar, review))
                        .accessibilityValue(RecordText.duration(bar.focused, zero: "没有烧完的香"))
                        .accessibilityHidden(bar.start > .now)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func labelled(_ review: FocusReview) -> [Int] {
        review.span == .month ? Array(stride(from: 0, to: review.bars.count, by: 7)) : Array(review.bars.indices)
    }

    private func axisName(_ index: Int, _ review: FocusReview) -> String {
        let date = review.bars[index].start
        switch review.span {
        case .week: return calendar.veryShortStandaloneWeekdaySymbols[calendar.component(.weekday, from: date) - 1]
        case .month: return "\(calendar.component(.day, from: date))"
        case .year: return "\(calendar.component(.month, from: date))"
        }
    }

    /// 竖着的刻度取整：两小时以内按分钟，再多按小时。
    private struct Scale {
        var unit: TimeInterval, top: Double, name: String
        init(_ longest: TimeInterval) {
            let minutes = longest / 60
            if minutes <= 120 {
                (unit, name) = (60, "分钟")
                top = [30, 60, 120].first { $0 >= minutes }!
            } else {
                (unit, name) = (3600, "小时")
                let hours = minutes / 60
                top = [4, 6, 8, 10, 12, 16, 20, 30, 40, 60, 80, 100].first { $0 >= hours } ?? (hours / 50).rounded(.up) * 50
            }
        }
    }

    // MARK: 标签

    struct TagShare { var name: String, focused: TimeInterval, isTagged: Bool }

    /// 从多到少，没加标签的放最后。
    private func tagShares(_ review: FocusReview) -> [TagShare] {
        let inside = records.map { (tag: focus.tags.tag($0.tagID), result: $0.result) }
            .filter { $0.result.outcome == .completed && $0.result.endedAt >= review.start && $0.result.endedAt < review.end }
        return Dictionary(grouping: inside) { $0.tag?.id ?? "" }.values
            .map { group in TagShare(name: group[0].tag?.name ?? "无标签", focused: group.reduce(0) { $0 + $1.result.burnedDuration }, isTagged: group[0].tag != nil) }
            .sorted { $0.isTagged == $1.isTagged ? $0.focused > $1.focused : $0.isTagged }
    }
}

private struct TagShareRow: View {
    var share: ReviewView.TagShare
    var longest: TimeInterval
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // 字调得很大时一行放不下名字和时长，分两行。
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Gap.pair)) : AnyLayout(HStackLayout())
        VStack(alignment: .leading, spacing: Gap.pair) {
            row {
                Text(share.name).font(TextLevel.note.font).foregroundStyle(share.isTagged ? .primary : .secondary).inked(15)
                if !typeSize.isAccessibilitySize { Spacer() }
                Quantity(RecordText.duration(share.focused), isMuted: !share.isTagged)
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            Capsule().fill(.quaternary.opacity(0.5)).frame(height: 5)
                .overlay {
                    GeometryReader { space in
                        Capsule().fill(share.isTagged ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                            .frame(width: max(space.size.width * share.focused / longest, 5))
                    }
                }
                .accessibilityHidden(true)
        }
        .padding(.vertical, Gap.tight)
        .accessibilityElement(children: .combine)
    }
}
