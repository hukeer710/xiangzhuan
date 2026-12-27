import FocusEngine
import SwiftData
import SwiftUI

/// 印谱：每一类印章一格。格里是这一类最近得到的一枚，下面叠着之前得到的小印。
struct ChopBookView: View {
    @Environment(FocusModel.self) private var focus
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ChopRecord.earnedAt, order: .reverse) private var records: [ChopRecord]
    /// 还没展示过的：补发的，或者烧完时没来得及看的。
    @State private var awards: ChopAwards?

    var body: some View {
        NavigationStack {
            cards
                .navigationTitle("印谱")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: ChopCategory.self) { ChopShelfView(category: $0) }
                .navigationDestination(for: ChopSlot.self) { ChopDetailView(slot: $0) }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { dismiss() }
                    }
                }
        }
        .onChange(of: records.filter { !$0.isSeen }.map(\.earned), initial: true) { _, unseen in
            if !unseen.isEmpty, awards == nil { awards = ChopAwards(unseen) }
        }
        .fullScreenCover(item: $awards) { awards in
            ChopAwardView(awards: awards) {
                focus.markChopsSeen()
                self.awards = nil
            }
        }
        // 收下印章的那一页是亮的，关掉以后要变回来。
        .preferredColorScheme(.dark)
    }

    private var cards: some View {
        ScrollView {
            LazyVGrid(columns: Self.columns(typeSize), spacing: Gap.pair) {
                ForEach(ChopCategory.allCases, id: \.self) { category in
                    NavigationLink(value: category) { card(category) }
                        .buttonStyle(.plain)
                }
            }
            .padding(Gap.block)
        }
    }

    static func columns(_ size: DynamicTypeSize) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Gap.pair, alignment: .top), count: size.isAccessibilitySize ? 1 : 2)
    }

    /// 除了最近的一枚，之前得到的三枚。月令印三档的印文一样，一个月只放一个。
    private static func earlier(_ mine: [EarnedChop]) -> [EarnedChop] {
        guard let first = mine.first else { return [] }
        var seen: Set = [first.issueID]
        return Array(mine.dropFirst().filter { $0.chop?.category.isDated != true || seen.insert($0.issueID).inserted }.prefix(3))
    }

    private func earned(_ category: ChopCategory) -> [EarnedChop] {
        records.map(\.earned).filter { $0.chop?.category == category }
    }

    private func card(_ category: ChopCategory) -> some View {
        let chops = ChopBook.chops(in: category), mine = earned(category)
        let issues = Set(mine.map(\.issueID)), count = issues.count
        // 有日子的年年有新的，没有总数。
        let total = category.isDated ? "\(count)" : "\(count)/\(chops.count)"
        let latest = mine.first
        // 同一排的两格一样高：旁边那张有小印，这张没有也留着位置；都没有就不留。
        let all = ChopCategory.allCases, place = all.firstIndex(of: category) ?? 0
        let neighbors = typeSize.isAccessibilitySize ? [category] : all.indices.filter { $0 / 2 == place / 2 }.map { all[$0] }
        let hasPrints = neighbors.contains { !Self.earlier(earned($0)).isEmpty }
        return VStack(alignment: .leading, spacing: Gap.pair) {
            HStack(alignment: .firstTextBaseline) {
                Text(category.title).textLevel(.name)
                Spacer()
                Text(total).monospacedDigit().textLevel(.note)
            }
            ChopPhoto(chop: latest?.chop ?? ChopSlot.current(category, earned: issues)?.chop ?? chops[0], level: latest?.level, again: records.again(latest))
            // 之前得到的三枚。
            if hasPrints {
                HStack(spacing: Gap.tight) {
                    ForEach(Self.earlier(mine)) { earned in
                        if let chop = earned.chop {
                            ChopPrint(chop: chop, level: earned.level, size: 26)
                                .padding(4)
                                .background(Color.xuan, in: .rect(cornerRadius: 6))
                        }
                    }
                }
                .frame(minHeight: 34)
            }
        }
        .padding(Gap.pair)
        .contentShape(.rect(cornerRadius: 20))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(category.title)，得到 \(count) 枚" + (category.isDated ? "" : "，共 \(chops.count) 枚"))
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
            LazyVStack(spacing: Gap.group) {
                ForEach(shelves) { shelf in
                    VStack(spacing: Gap.block) {
                        if let title = shelf.title {
                            Text(title).textLevel(.title)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityAddTraits(.isHeader)
                        }
                        LazyVGrid(columns: ChopBookView.columns(typeSize), spacing: Gap.group) {
                            ForEach(shelf.slots) { slot in
                                NavigationLink(value: slot) { tile(ChopHistory(slot, records)) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(Gap.block)
        }
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private struct Shelf: Identifiable {
        var title: String?
        var slots: [ChopSlot]
        var id: String { title ?? "" }
    }

    /// 常设的全部摆出来。有日子的只摆眼前这一枚和得到过的：错过的不提。
    private var shelves: [Shelf] {
        guard category.isDated else { return [Shelf(slots: ChopBook.chops(in: category).map { ChopSlot($0) })] }
        let mine = records.map(\.earned).filter { $0.chop?.category == category }.sorted { $0.date > $1.date }
        let current = ChopSlot.current(category, earned: Set(mine.map(\.issueID)))
        // 眼前这一枚不加标题：旁边写着哪天开始、还剩几天。
        var list = current.map { [Shelf(slots: [$0])] } ?? []
        for each in mine where each.issueID != current?.id {
            guard let chop = each.chop else { continue }
            let title = "\(each.occasion) 年", slot = ChopSlot(chop, occasion: each.occasion)
            if let i = list.firstIndex(where: { $0.title == title }) {
                if !list[i].slots.contains(slot) { list[i].slots.append(slot) }
            } else {
                list.append(Shelf(title: title, slots: [slot]))
            }
        }
        return list
    }

    private func tile(_ history: ChopHistory) -> some View {
        let chop = history.chop
        return VStack(alignment: .leading, spacing: Gap.pair) {
            ChopPhoto(chop: chop, level: history.earned.last?.level, again: records.again(history.earned.last))
                .saturation(history.level == nil ? 0.7 : 1)
                .brightness(history.level == nil ? -0.06 : 0)
            VStack(alignment: .leading, spacing: Gap.tight) { HStack(alignment: .firstTextBaseline) {
                Text(history.level.map { chop.levels[$0].name } ?? (chop.riddle == nil ? chop.levels[0].name : "锦盒"))
                    .textLevel(.name)
                Spacer(minLength: 4)
                Text(Self.aside(history)).monospacedDigit().textLevel(.detail)
            }
            // 得到了的写是怎么得到的；没得到的写条件，搭配类只给一句提示。
            Text(history.level.map { chop.levels[$0].rule } ?? chop.riddle ?? chop.levels[0].rule).textLevel(.detail) }
            // 数字点开再看，这里一条线就知道差多少。
            if history.isLive, let next = history.nextLevel, let progress = ChopText.progress(chop, next, focus.chopTally) {
                ProgressView(value: Double(progress.done), total: Double(progress.goal))
                    .tint(.brass)
                    .accessibilityLabel(ChopText.rank(chop, next))
                    .accessibilityValue(progress.text)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(history.level == nil ? "还没有得到" : "")
    }

    /// 名字右边那几个字：没得到的写日子，得过好几次的写次数。
    private static func aside(_ history: ChopHistory) -> String {
        if history.level == nil { return history.slot.issue.map { ChopText.window($0) } ?? "" }
        // 月令印的几次是升档，看印材就知道。
        let repeats = history.chop.renewal != .once && !history.chop.category.isDated && history.earned.count > 1
        return repeats ? "×\(history.earned.count)" : ""
    }
}
