import FocusEngine
import SwiftData
import SwiftUI

/// 印谱：每一类印章一张卡片。卡片上是这一类最近得到的一枚，下面叠着之前得到的小印。
struct ChopBookView: View {
    @Environment(FocusModel.self) private var focus
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \ChopRecord.earnedAt, order: .reverse) private var records: [ChopRecord]
    /// 还没展示过的：补发的，或者烧完时没来得及看的。
    @State private var awards: ChopAwards?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Self.columns(typeSize), spacing: 16) {
                ForEach(ChopCategory.allCases, id: \.self) { category in
                    NavigationLink(value: category) { card(category) }
                        .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .navigationTitle("印谱")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: ChopCategory.self) { ChopShelfView(category: $0) }
        .navigationDestination(for: Chop.self) { ChopDetailView(chop: $0) }
        .onAppear {
            let unseen = records.filter { !$0.isSeen }.map(\.earned)
            if !unseen.isEmpty { awards = ChopAwards(unseen) }
        }
        .fullScreenCover(item: $awards) { awards in
            ChopAwardView(awards: awards) {
                focus.markChopsSeen()
                self.awards = nil
            }
        }
    }

    static func columns(_ size: DynamicTypeSize) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: size.isAccessibilitySize ? 1 : 2)
    }

    private func card(_ category: ChopCategory) -> some View {
        let chops = ChopBook.chops(in: category), ids = Set(chops.map(\.id))
        let mine = records.map(\.earned).filter { ids.contains($0.chopID) }
        let count = Set(mine.map(\.chopID)).count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(category.title).font(.headline)
                Spacer()
                Text("\(count)/\(chops.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if let latest = mine.first, let chop = latest.chop {
                ChopPhoto(chop: chop, level: latest.level)
                Text(chop.levels[latest.level].name).font(.subheadline.weight(.semibold))
                Text(ChopText.day(latest.date)).font(.caption).foregroundStyle(.secondary)
            } else {
                ChopPhoto(chop: chops[0], level: nil)
                Text("还没有得到").font(.subheadline).foregroundStyle(.secondary)
                Text(" ").font(.caption)
            }
            // 之前得到的三枚。没有也留着位置，两列才对得齐。
            HStack(spacing: 6) {
                ForEach(mine.dropFirst().prefix(3)) { earned in
                    if let chop = earned.chop {
                        ChopPrint(chop: chop, level: earned.level, size: 26)
                            .padding(4)
                            .background(Color.xuan, in: .rect(cornerRadius: 6))
                    }
                }
            }
            .frame(minHeight: 34)
        }
        .padding(12)
        .background(.white.opacity(0.06), in: .rect(cornerRadius: 20))
        .contentShape(.rect(cornerRadius: 20))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(category.title)，得到 \(count) 枚，共 \(chops.count) 枚")
        .accessibilityValue(mine.first.flatMap { e in e.chop.map { "最近得到\($0.levels[e.level].name)，\(ChopText.day(e.date))" } } ?? "")
        .accessibilityAddTraits(.isButton)
    }
}

/// 一类里的全部印章。
struct ChopShelfView: View {
    var category: ChopCategory
    @Environment(FocusModel.self) private var focus
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query private var records: [ChopRecord]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: ChopBookView.columns(typeSize), spacing: 20) {
                ForEach(ChopBook.chops(in: category)) { chop in
                    NavigationLink(value: chop) { tile(ChopHistory(chop, records)) }
                        .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tile(_ history: ChopHistory) -> some View {
        let chop = history.chop
        return VStack(alignment: .leading, spacing: 6) {
            ChopPhoto(chop: chop, level: history.level)
                .saturation(history.level == nil ? 0.7 : 1)
                .brightness(history.level == nil ? -0.06 : 0)
            if let level = history.level, let latest = history.earned.last {
                Text(chop.levels[level].name).font(.subheadline.weight(.semibold))
                Text(history.earned.count > 1 && chop.renewal != .once ? "得过 \(history.earned.count) 次" : ChopText.day(latest.date))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(chop.riddle == nil ? chop.levels[0].name : "锦盒").font(.subheadline.weight(.semibold))
                Text(chop.riddle ?? chop.levels[0].rule).font(.caption).foregroundStyle(.secondary)
            }
            if let next = history.nextLevel, let progress = ChopText.progress(chop, next, focus.chopTally) {
                ProgressView(value: Double(progress.done), total: Double(progress.goal)).tint(.cinnabar)
                Text(history.level == nil ? progress.text : "\(chop.levels[next].name)：\(progress.text)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(history.level == nil ? "还没有得到" : "")
    }
}
