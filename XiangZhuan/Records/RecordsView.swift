import FocusEngine
import SwiftData
import SwiftUI

/// 专注记录：上面三个数字，中间是月历，下面按天列出每一炉。
/// 在月历上点一天，下面就只列那天的；再点一次恢复全部。
/// 左上角可以只看一个标签的，数字和月历也跟着只算它。
struct RecordsView: View {
    @Query(sort: \FocusRecord.endedAt, order: .reverse) private var records: [FocusRecord]
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @State private var selectedDay: Date?
    @Environment(FocusModel.self) private var focus
    /// 只看这个标签的；空字符串是没加标签的，nil 是全部。
    @State private var tagFilter: String?
    @State private var isReviewing = false

    var body: some View {
        NavigationStack {
            Group {
                if isReviewing { ReviewView(records: shown, showsTags: tagFilter == nil) } else { list }
            }
            .navigationDestination(for: FocusRecord.self) { RecordDetailView(record: $0) }
            .navigationTitle(isReviewing ? "统计" : "专注记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !usedTags.isEmpty { ToolbarItem(placement: .topBarLeading) { filterMenu } }
                ToolbarItem(placement: .principal) {
                    Picker("显示内容", selection: $isReviewing) {
                        Text("记录").tag(false)
                        Text("统计").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var list: some View {
        let records = shown
        let results = records.map(\.result)
        let groups = FocusStats.groupedByDay(records) { $0.result }
        let stats = FocusStats(results: results, now: .now)
        return Group {
            List {
                Section {
                    // 字调得很大时一行放不下三个数字，竖着排。
                    let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Gap.block)) : AnyLayout(HStackLayout())
                    row {
                        StatCell(value: "\(stats.completedToday)", unit: "炉", label: "今天")
                        StatCell(value: "\(stats.streakDays)", unit: "天", label: "连续")
                        let total = Self.duration(stats.focusedTotal)
                        StatCell(value: total.value, unit: total.unit, label: "累计专注")
                    }
                    .listRowBackground(Color.clear)
                }

                if results.isEmpty {
                    ContentUnavailableView(
                        "暂无记录",
                        systemImage: "flame",
                        description: Text(tagFilter == nil ? "烧完一炉香后，记录会显示在这里。" : "该标签下暂无记录。")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        FocusCalendarView(results: results, selectedDay: $selectedDay)
                    }
                }

                if let selectedDay {
                    Section {
                        if let group = groups.first(where: { $0.day == selectedDay }) {
                            rows(group.records)
                        } else {
                            Text("当天没有记录").textLevel(.note)
                        }
                    } header: {
                        HStack {
                            Text(Self.dayTitle(selectedDay)).fontWeight(.medium)
                            Spacer()
                            Button("显示全部") { self.selectedDay = nil }
                                .tint(.orange)
                        }
                        .font(TextLevel.note.font)
                        .listRowInsets(EdgeInsets(top: 0, leading: Gap.pair, bottom: Gap.pair, trailing: Gap.pair))
                    }
                } else {
                    ForEach(groups, id: \.day) { group in
                        Section {
                            rows(group.records)
                        } header: {
                            HStack {
                                Text(Self.dayTitle(group.day)).fontWeight(.medium)
                                Spacer()
                                Text(Self.dayTotal(group.records)).fontWeight(.regular)
                            }
                            // 日子只是分组，比每一炉的名字轻。
                            .font(TextLevel.note.font)
                            .foregroundStyle(.secondary)
                            .inked(15)
                            .listRowInsets(EdgeInsets(top: 0, leading: Gap.pair, bottom: Gap.pair, trailing: Gap.pair))
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .listSectionSpacing(Gap.block)
            .environment(\.defaultMinListHeaderHeight, 0)
            .contentMargins(.horizontal, Gap.block, for: .scrollContent)
            .contentMargins(.top, 0, for: .scrollContent)
        }
    }

    private var shown: [FocusRecord] {
        guard let tagFilter else { return records }
        return records.filter { tagID(of: $0) == tagFilter }
    }

    /// 记录上的标签；认不出来的当作没加。
    private func tagID(of record: FocusRecord) -> String { focus.tags.tag(record.tagID)?.id ?? "" }

    /// 记录里出现过的标签，删掉的也在：旧记录还写着它。
    private var usedTags: [FocusTag] {
        let used = Set(records.map(\.tagID))
        return focus.tags.tags.filter { used.contains($0.id) || $0.id == tagFilter }
    }

    private var filterMenu: some View {
        let name = tagFilter.map { focus.tags.tag($0)?.name ?? "无标签" }
        return Menu {
            Picker("标签", selection: $tagFilter) {
                Text("全部").tag(String?.none)
                ForEach(usedTags) { Text($0.name).tag(String?.some($0.id)) }
                Text("无标签").tag(String?.some(""))
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: Gap.tight) {
                Image(systemName: name == nil ? "tag" : "tag.fill")
                if let name { Text(name).lineLimit(1) }
            }
        }
        .accessibilityLabel("按标签筛选")
        .accessibilityValue(name ?? "全部")
    }

    private func rows(_ records: [FocusRecord]) -> some View {
        ForEach(records) { record in
            NavigationLink(value: record) { RecordRow(record: record, tag: focus.tags.tag(record.tagID)?.name) }
        }
    }

    /// 这天一共多久。只烧完一炉的不用再加。和上面的累计一样，熄灭的不算。
    private static func dayTotal(_ records: [FocusRecord]) -> String {
        let completed = records.map(\.result).filter { $0.outcome == .completed }
        guard completed.count > 1 else { return "" }
        return RecordText.duration(completed.reduce(0) { $0 + $1.burnedDuration })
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

struct StatCell: View {
    var value: String
    var unit: String
    var label: String

    var body: some View {
        VStack(spacing: Gap.pair) {
            Quantity("\(value) \(unit)", size: .stat)
            // 字很大时缩一点，数字不拆成两行。
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            Text(label).textLevel(.detail).lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// 一炉香：烧的什么图案、什么香，烧了多久。灭了的写明本来要烧多久。
private struct RecordRow: View {
    var record: FocusRecord
    var tag: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let result = record.result
        let completed = result.outcome == .completed
        // 字很大时一行放不下左右两边，改成上下排。
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: Gap.pair))
        layout {
            icon
                .saturation(completed ? 1 : 0.4)
                .opacity(completed ? 1 : 0.6)
            VStack(alignment: .leading, spacing: Gap.tight) {
                Text(RecordText.title(record)).font(TextLevel.name.font).foregroundStyle(completed ? .primary : .secondary).inked(17)
                Text(caption(result)).textLevel(.detail)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            // 灭了的整行是灰的，写着"12 / 25 分钟"，不用再说一遍。
            Quantity(RecordText.burned(result), isMuted: !completed)
                .accessibilityLabel("\(RecordText.spokenBurned(result))，\(completed ? "已烧完" : "已熄灭")")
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
        return [time, record.item(.incense)?.name, tag].compactMap(\.self).joined(separator: " · ")
    }
}

/// 烧完了还是灭了。不用 `Label`：它在列表里会把图标和文字拉得很开。
struct OutcomeLabel: View {
    var outcome: FocusResult.Outcome

    var body: some View {
        let completed = outcome == .completed
        HStack(spacing: Gap.tight) {
            Image(systemName: completed ? "flame.fill" : "smoke")
                .accessibilityHidden(true)
            Text(completed ? "已烧完" : "已熄灭")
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
        return "燃烧 \(minutes(result.burnedDuration))，计划 \(minutes(result.plannedDuration))"
    }

    /// 单独一炉：模具上标的就是分钟，所以再长也写分钟。不到一分钟的写秒。
    static func minutes(_ seconds: TimeInterval) -> String {
        let m = FocusStats.wholeMinutes(seconds)
        return m > 0 ? "\(m) 分钟" : "\(Int(seconds.rounded())) 秒"
    }

    /// 几炉加起来：满一小时写"2 小时 30 分钟"。
    static func duration(_ seconds: TimeInterval, zero: String? = nil) -> String {
        if let zero, seconds <= 0 { return zero }
        let m = FocusStats.wholeMinutes(seconds)
        guard m >= 60 else { return minutes(seconds) }
        return m % 60 == 0 ? "\(m / 60) 小时" : "\(m / 60) 小时 \(m % 60) 分钟"
    }
}
