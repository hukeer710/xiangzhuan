import FocusEngine
import SwiftData
import SwiftUI

/// 专注记录：上面三个数字，中间是月历，下面按天列出每一炉。
/// 在月历上点一天，下面就只列那天的；再点一次恢复全部。
struct RecordsView: View {
    @Query(sort: \FocusRecord.endedAt, order: .reverse) private var records: [FocusRecord]
    @Query(sort: \ChopRecord.earnedAt, order: .reverse) private var chops: [ChopRecord]
    @Environment(FocusModel.self) private var focus
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @State private var selectedDay: Date?

    var body: some View {
        let results = records.map(\.result)
        let groups = FocusStats.groupedByDay(records) { $0.result }
        let stats = FocusStats(results: results, now: .now)
        NavigationStack {
            List {
                Section {
                    HStack {
                        StatCell(value: "\(stats.completedToday)", unit: "炉", label: "今天")
                        StatCell(value: "\(stats.streakDays)", unit: "天", label: "连续")
                        let total = Self.duration(stats.focusedTotal)
                        StatCell(value: total.value, unit: total.unit, label: "累计专注")
                    }
                    .listRowBackground(Color.clear)
                }

                if results.isEmpty {
                    ContentUnavailableView(
                        "还没有记录",
                        systemImage: "flame",
                        description: Text("烧完一炉香，这里就会记下来。")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        FocusCalendarView(results: results, selectedDay: $selectedDay)
                    }
                }

                Section { bookLink }

                if let selectedDay {
                    Section {
                        if let group = groups.first(where: { $0.day == selectedDay }) {
                            rows(group.records)
                        } else {
                            Text("这天没有记录").foregroundStyle(.secondary)
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(Self.dayTitle(selectedDay))
                                Spacer()
                                Button("显示全部") { self.selectedDay = nil }
                                    .font(.footnote)
                                    .tint(.orange)
                            }
                            if let group = groups.first(where: { $0.day == selectedDay }) {
                                Text(Self.dayTotal(group.records)).font(.footnote)
                            }
                        }
                    }
                } else {
                    ForEach(groups, id: \.day) { group in
                        Section {
                            rows(group.records)
                        } header: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Self.dayTitle(group.day))
                                Text(Self.dayTotal(group.records)).font(.footnote)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .navigationDestination(for: ChopBookLink.self) { _ in ChopBookView() }
            .navigationDestination(for: FocusRecord.self) { RecordDetailView(record: $0) }
            .navigationTitle("专注记录")
            .onAppear { focus.reviewChops() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    /// 印谱的入口：最近得到的三枚，和一共得到几枚。
    private var bookLink: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        return NavigationLink(value: ChopBookLink()) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text("印谱")
                    Text(Self.bookCount(chops.map(\.earned)))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                HStack(spacing: 12) {
                    if focus.hasUnseenChops {
                        Text("新").font(.caption.bold()).fixedSize().padding(.horizontal, 8).padding(.vertical, 3).background(Color.cinnabar, in: .capsule)
                    }
                    ForEach(chops.prefix(3)) { record in
                        if let chop = record.earned.chop {
                            ChopPrint(chop: chop, level: record.level, size: 28)
                                .padding(4)
                                .background(Color.xuan, in: .rect(cornerRadius: 6))
                        }
                    }
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// 有日子的年年有新的，不算在 15 枚里。
    private static func bookCount(_ earned: [EarnedChop]) -> String {
        let dated = Set(earned.filter { $0.chop?.category.isDated == true }.map(\.issueID)).count
        let permanent = Set(earned.map(\.issueID)).count - dated
        return "\(permanent) / \(ChopBook.all.count) 枚" + (dated > 0 ? "，月令节令 \(dated) 枚" : "")
    }

    private func rows(_ records: [FocusRecord]) -> some View {
        ForEach(records) { record in
            NavigationLink(value: record) { RecordRow(record: record) }
        }
    }

    /// 这天烧完了几炉、一共多久。和上面的累计一样，熄灭的不算。
    private static func dayTotal(_ records: [FocusRecord]) -> String {
        let completed = records.map(\.result).filter { $0.outcome == .completed }
        guard !completed.isEmpty else { return "没有烧完的香" }
        return "烧完 \(completed.count) 炉 · 专注 \(RecordText.duration(completed.reduce(0) { $0 + $1.burnedDuration }))"
    }

    /// 不到一小时显示分钟，否则显示一位小数的小时数，比如 2.5 小时。
    private static func duration(_ seconds: TimeInterval) -> (value: String, unit: String) {
        if seconds < 3600 { return ("\(FocusStats.wholeMinutes(seconds))", "分钟") }
        return ((seconds / 3600).formatted(.number.precision(.fractionLength(0...1))), "小时")
    }

    private static func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "今天" }
        if calendar.isDateInYesterday(day) { return "昨天" }
        return day.formatted(.dateTime.month().day().weekday())
    }
}

private struct ChopBookLink: Hashable {}

private struct StatCell: View {
    var value: String
    var unit: String
    var label: String

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.title.bold().monospacedDigit())
                Text(unit).font(.footnote).foregroundStyle(.secondary)
            }
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// 一炉香：烧的什么图案、什么香，烧了多久。灭了的写明本来要烧多久。
private struct RecordRow: View {
    var record: FocusRecord
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let result = record.result
        let completed = result.outcome == .completed
        // 字很大时一行放不下左右两边，改成上下排。
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            icon
                .saturation(completed ? 1 : 0.4)
                .opacity(completed ? 1 : 0.6)
            VStack(alignment: .leading, spacing: 2) {
                Text(RecordText.title(record))
                Text(caption(result))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                Text(RecordText.burned(result))
                    .monospacedDigit()
                    .accessibilityLabel(RecordText.spokenBurned(result))
                    .foregroundStyle(completed ? .primary : .secondary)
                OutcomeLabel(outcome: result.outcome)
                    .font(.caption)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var icon: some View {
        if let mold = record.item(.mold) {
            // 大小不按比例：这里要认的是图案，小模具也得看得清。
            SealFace(pattern: Appearance.mold(mold), size: 44)
        } else {
            Image(systemName: "flame")
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
        }
    }

    private func caption(_ result: FocusResult) -> String {
        let time = result.startedAt.formatted(date: .omitted, time: .shortened)
        return [time, record.item(.incense)?.name].compactMap(\.self).joined(separator: " · ")
    }
}

/// 烧完了还是灭了。不用 `Label`：它在列表里会把图标和文字拉得很开。
struct OutcomeLabel: View {
    var outcome: FocusResult.Outcome

    var body: some View {
        let completed = outcome == .completed
        HStack(spacing: 4) {
            Image(systemName: completed ? "flame.fill" : "smoke")
                .accessibilityHidden(true)
            Text(completed ? "烧完了" : "香灭了")
        }
        .foregroundStyle(completed ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
    }
}

/// 列表和详情共用的说法。
enum RecordText {
    /// 早先的记录没有存模具，不知道是什么图案。
    static func title(_ record: FocusRecord) -> String {
        record.item(.mold).map { "\($0.name)篆" } ?? "一炉香"
    }

    /// 烧完的只写时长；灭了的写"12 / 25 分钟"。
    static func burned(_ result: FocusResult) -> String {
        guard result.outcome == .extinguished else { return minutes(result.burnedDuration) }
        let burned = FocusStats.wholeMinutes(result.burnedDuration), planned = FocusStats.wholeMinutes(result.plannedDuration)
        return burned > 0 && planned > 0
            ? "\(burned) / \(planned) 分钟"
            : "\(minutes(result.burnedDuration)) / \(minutes(result.plannedDuration))"
    }

    /// "12 / 25 分钟"读出来听不懂，换成整句。
    static func spokenBurned(_ result: FocusResult) -> String {
        guard result.outcome == .extinguished else { return burned(result) }
        return "烧了 \(minutes(result.burnedDuration))，原定 \(minutes(result.plannedDuration))"
    }

    /// 单独一炉：模具上标的就是分钟，所以再长也写分钟。不到一分钟的写秒。
    static func minutes(_ seconds: TimeInterval) -> String {
        let m = FocusStats.wholeMinutes(seconds)
        return m > 0 ? "\(m) 分钟" : "\(Int(seconds.rounded())) 秒"
    }

    /// 几炉加起来：满一小时写"2 小时 30 分钟"。
    static func duration(_ seconds: TimeInterval) -> String {
        let m = FocusStats.wholeMinutes(seconds)
        guard m >= 60 else { return minutes(seconds) }
        return m % 60 == 0 ? "\(m / 60) 小时" : "\(m / 60) 小时 \(m % 60) 分钟"
    }
}
