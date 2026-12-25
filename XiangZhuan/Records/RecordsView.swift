import FocusEngine
import SwiftData
import SwiftUI

/// 专注记录：上面三个数字，中间是月历，下面按天列出每一炉。
/// 在月历上点一天，下面就只列那天的；再点一次恢复全部。
struct RecordsView: View {
    @Query(sort: \FocusRecord.endedAt, order: .reverse) private var records: [FocusRecord]
    @Environment(\.dismiss) private var dismiss
    @State private var selectedDay: Date?

    var body: some View {
        let results = records.map(\.result)
        let groups = FocusStats.groupedByDay(results)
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

                if let selectedDay {
                    Section {
                        if let group = groups.first(where: { $0.day == selectedDay }) {
                            ForEach(group.results, id: \.startedAt) { RecordRow(result: $0) }
                        } else {
                            Text("这天没有记录").foregroundStyle(.secondary)
                        }
                    } header: {
                        HStack {
                            Text(Self.dayTitle(selectedDay))
                            Spacer()
                            Button("显示全部") { self.selectedDay = nil }
                                .font(.footnote)
                                .tint(.orange)
                        }
                    }
                } else {
                    ForEach(groups, id: \.day) { group in
                        Section(Self.dayTitle(group.day)) {
                            ForEach(group.results, id: \.startedAt) { RecordRow(result: $0) }
                        }
                    }
                }
            }
            .navigationTitle("专注记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    /// 不到一小时显示分钟，否则显示一位小数的小时数，比如 2.5 小时。
    private static func duration(_ seconds: TimeInterval) -> (value: String, unit: String) {
        if seconds < 3600 { return ("\(Int(seconds / 60))", "分钟") }
        return ((seconds / 3600).formatted(.number.precision(.fractionLength(0...1))), "小时")
    }

    private static func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "今天" }
        if calendar.isDateInYesterday(day) { return "昨天" }
        return day.formatted(.dateTime.month().day().weekday())
    }
}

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

private struct RecordRow: View {
    var result: FocusResult

    var body: some View {
        let completed = result.outcome == .completed
        HStack {
            Image(systemName: completed ? "flame.fill" : "smoke")
                .foregroundStyle(completed ? .orange : .secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(completed ? "烧完一炉" : "香灭了")
                Text(result.startedAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(Self.minutes(result.burnedDuration))
                .monospacedDigit()
                .foregroundStyle(completed ? .primary : .secondary)
        }
    }

    private static func minutes(_ seconds: TimeInterval) -> String {
        let m = Int((seconds / 60).rounded(.down))
        return m > 0 ? "\(m) 分钟" : "\(Int(seconds)) 秒"
    }
}

#Preview {
    RecordsView().modelContainer(for: FocusRecord.self, inMemory: true)
}
