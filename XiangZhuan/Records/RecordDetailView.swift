import FocusEngine
import SwiftUI

/// 一炉香的详情：图案、烧了多久，和当时用的香、炉、工具。
/// 早先的记录没有存全，没存的就不列，不拿默认款充数。
struct RecordDetailView: View {
    var record: FocusRecord
    @Environment(FocusModel.self) private var focus

    var body: some View {
        let result = record.result
        let used = CollectionCategory.allCases.filter { $0 != .mold }.compactMap(record.item)
        List {
            Section {
                header(result)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            Section { tagRow }
            Section("时间") {
                row("开始", Self.moment(result.startedAt))
                row(result.outcome == .completed ? "烧完" : "熄灭", Self.moment(result.endedAt))
                row("燃烧时长", RecordText.minutes(result.burnedDuration))
                if result.outcome == .extinguished {
                    row("计划时长", RecordText.minutes(result.plannedDuration))
                    row("剩余时长", RecordText.minutes(Self.missing(result)))
                }
                // 存篆模和存打法是同时开始的：没有篆模，也就不知道是怎么打的。
                if record.item(.mold) != nil {
                    row("打篆方式", record.isHandmade ? "手工打篆" : "快速打篆")
                }
            }
            Section {
                ForEach(used) { item in
                    HStack(spacing: Gap.pair) {
                        ItemIcon(item: item)
                        VStack(alignment: .leading, spacing: Gap.tight) {
                            Text(item.category.title).textLevel(.detail)
                            Text(item.name).textLevel(.name)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                if !used.isEmpty { Text("所用器物") }
            } footer: {
                if used.isEmpty { Text("这条记录较早，未保存香粉、香炉和工具。") }
            }
        }
        .contentMargins(.top, 4, for: .scrollContent)
        .navigationTitle(RecordText.title(record))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// 标签随时能补、能改，早先的记录也一样。
    private var tagRow: some View {
        let name = focus.tags.tag(record.tagID)?.name
        return LabeledContent {
            TagMenu(selection: Binding { record.tagID } set: { focus.setTag($0, on: record) }) {
                HStack(spacing: Gap.tight) {
                    Text(name ?? "无标签")
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                }
                .foregroundStyle(name == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
            }
            .accessibilityLabel("标签")
            .accessibilityValue(name ?? "无标签")
        } label: {
            Text("标签").foregroundStyle(.secondary)
        }
    }

    /// 左边是项目，右边是内容：内容才是要看的。
    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent {
            Text(value).monospacedDigit().foregroundStyle(.primary)
        } label: {
            Text(title).foregroundStyle(.secondary)
        }
    }

    private func header(_ result: FocusResult) -> some View {
        let completed = result.outcome == .completed
        return VStack(spacing: Gap.block) {
            if let mold = record.item(.mold) {
                SealFace(pattern: Appearance.mold(mold), size: 168)
                    .saturation(completed ? 1 : 0.4)
                    .opacity(completed ? 1 : 0.6)
            }
            VStack(spacing: Gap.pair) {
                Quantity(RecordText.burned(result), size: .hero, isMuted: !completed)
                    .accessibilityLabel(RecordText.spokenBurned(result))
                OutcomeLabel(outcome: result.outcome)
                    .font(.subheadline)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// 按显示出来的分钟数相减，"烧了"和"还差"加起来正好是"原定"。
    private static func missing(_ result: FocusResult) -> TimeInterval {
        let burned = FocusStats.wholeMinutes(result.burnedDuration)
        guard burned > 0 else { return result.plannedDuration - result.burnedDuration }
        return result.plannedDuration - TimeInterval(burned * 60)
    }

    private static func moment(_ date: Date) -> String {
        date.formatted(.dateTime.month().day().hour().minute())
    }
}
