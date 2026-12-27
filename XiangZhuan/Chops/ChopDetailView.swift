import FocusEngine
import SwiftData
import SwiftUI

/// 点开一枚印章：转着看，翻过来看印面，按住盖一个印；下面写着条件、日期和进度。
struct ChopDetailView: View {
    var slot: ChopSlot
    private var chop: Chop { slot.chop }
    @Environment(FocusModel.self) private var focus
    @Query private var records: [ChopRecord]
    @State private var stage = ChopStage()
    @State private var haptics = Haptics()
    @State private var isFaceUp = false
    /// 正在看哪一次得到的；没选过就看最新的。
    @State private var pickedID: String?

    private var history: ChopHistory { ChopHistory(slot, records) }

    var body: some View {
        let history = history
        let shown = history.earned.first { $0.id == pickedID } ?? history.earned.last
        GeometryReader { space in
            VStack(spacing: 0) {
                // 印章固定在上半边，不跟着滚：上下拖是翻印面。字再大也看得到它。
                ChopStageView(exhibit: shown.flatMap(ChopExhibit.init) ?? ChopExhibit(blank: chop), stage: stage, scene: focus.scene)
                    .frame(height: space.size.height * 0.5)
                ScrollView {
                    VStack(spacing: 18) {
                        title(shown)
                        if shown != nil { actions }
                        if history.earned.count > 1 { prints(history.earned, shown) }
                        next(history)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 20)
                }
            }
        }
        .background(Color(red: 0.07, green: 0.055, blue: 0.045))
        .navigationTitle(chop.category.title)
        .navigationBarTitleDisplayMode(.inline)
        .tint(.cinnabar)
        .onAppear {
            stage.onContact = { haptics.thud() }
            // 视图更新到一半时不能改状态，等这一轮结束。
            stage.onTurnOver = { up in Task { @MainActor in isFaceUp = up } }
        }
    }

    private func title(_ shown: EarnedChop?) -> some View {
        VStack(spacing: 6) {
            if let shown {
                let level = chop.levels[shown.level]
                Text(level.name + (slot.occasion.map { " · \($0) 年" } ?? "")).font(.title.bold())
                Text(level.rule).font(.subheadline).foregroundStyle(.secondary)
                Text("\(ChopText.day(shown.date))得到" + (chop.levels.count > 1 ? " · \(ChopGrade(rawValue: shown.level)?.name ?? "")" : ""))
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text(chop.riddle == nil ? chop.levels[0].name : "锦盒").font(.title.bold())
                Text(chop.riddle ?? chop.levels[0].rule).font(.subheadline).foregroundStyle(.secondary)
                Text(slot.issue.map { ChopText.window($0) } ?? "还没有得到").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button(isFaceUp ? "立起来" : "看印面", systemImage: "rotate.3d") { stage.turnOver(!stage.isFaceUp) }
                .buttonStyle(.bordered)
                .tint(.white)
            Button("盖印", systemImage: "arrow.down.to.line") { stage.stamp() }
                .buttonStyle(.borderedProminent)
        }
        .controlSize(.large)
    }

    /// 得到过好几次的，或者升过级的，一次一个印文。点一下看那一次的印章。
    private func prints(_ earned: [EarnedChop], _ shown: EarnedChop?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(chop.levels.count > 1 ? "每一档的印文" : "得过 \(earned.count) 次").font(.footnote).foregroundStyle(.secondary)
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(earned.reversed()) { each in
                        Button { pickedID = each.id } label: {
                            VStack(spacing: 4) {
                                ChopPrint(chop: chop, level: each.level, size: 56)
                                // 月令印三档的印文一样，写上印材才分得清。
                                if chop.category == .monthly {
                                    Text(ChopText.rank(chop, each.level)).font(.caption.weight(.semibold)).foregroundStyle(.black.opacity(0.8))
                                }
                                Text(ChopText.day(each.date))
                                    .font(.caption2)
                                    .foregroundStyle(.black.opacity(0.65))
                            }
                            .padding(10)
                            .background(Color.xuan, in: .rect(cornerRadius: 10))
                            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.cinnabar, lineWidth: each.id == shown?.id ? 2.5 : 0) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(ChopText.rank(chop, each.level))，\(ChopText.day(each.date))")
                        .accessibilityAddTraits(each.id == shown?.id ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 还差多少；升得了级的写下一档，能再得的写怎样再得。
    @ViewBuilder private func next(_ history: ChopHistory) -> some View {
        let isEarned = history.level != nil
        let level = history.isLive ? history.nextLevel ?? (chop.renewal == .once || chop.category.isDated ? nil : 0) : nil
        if let level, let progress = ChopText.progress(chop, level, focus.chopTally) {
            VStack(alignment: .leading, spacing: 8) {
                if isEarned {
                    Text(history.nextLevel == nil ? Self.again(chop) : "再升「\(ChopText.rank(chop, level))」：\(chop.levels[level].rule)").font(.subheadline)
                }
                ProgressView(value: Double(progress.done), total: Double(progress.goal))
                    .accessibilityHidden(true)
                Text((slot.occasion == nil ? Self.since(chop) : chop.category == .monthly ? "这个月 " : "已经 ") + progress.text).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.white.opacity(0.06), in: .rect(cornerRadius: 14))
            .accessibilityElement(children: .combine)
        }
    }

    private static func again(_ chop: Chop) -> String {
        switch chop.renewal {
        case .once: ""
        case .anew: "得到后重新数，满了可以再得"
        case .monthly: "每个月可以得一次"
        case .yearly: "每年可以得一次"
        }
    }

    /// 进度是从什么时候数起的。
    private static func since(_ chop: Chop) -> String {
        switch chop.renewal {
        case .monthly: "这个月 "
        case .yearly: "今年 "
        case .once, .anew: ["breath", "days", "unbroken"].contains(chop.id) ? "现在连续 " : "已经 "
        }
    }
}
