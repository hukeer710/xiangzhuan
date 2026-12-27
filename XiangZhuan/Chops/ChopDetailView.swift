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
        .tint(.brass)
        .onAppear {
            stage.onContact = { haptics.thud() }
            // 视图更新到一半时不能改状态，等这一轮结束。
            stage.onTurnOver = { up in Task { @MainActor in isFaceUp = up } }
        }
    }

    private func title(_ shown: EarnedChop?) -> some View {
        VStack(spacing: 6) {
            if let level = shown.map({ chop.levels[$0.level] }) {
                Text(level.name).font(.title.bold())
                Text(level.rule).font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text(chop.riddle == nil ? chop.levels[0].name : "锦盒").font(.title.bold())
                Text(chop.riddle ?? chop.levels[0].rule).font(.subheadline).foregroundStyle(.secondary)
                // 有进度条的，写在进度条上面。
                if let issue = slot.issue, progress(history) == nil { Text(ChopText.window(issue)).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        // 日期写在纸上，读屏读不到，在这里补上。
        .accessibilityValue(shown.map { "\(ChopText.day($0.date))得到" } ?? "还没有得到")
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button(isFaceUp ? "立起来" : "看印面") { stage.turnOver(!stage.isFaceUp) }
                .buttonStyle(.bordered)
                .tint(.white)
            Button("盖印") { stage.stamp() }
                .buttonStyle(.borderedProminent)
        }
        .controlSize(.large)
    }

    /// 得到过好几次的，或者升过级的，一次一个印文。点一下看那一次的印章。
    private func prints(_ earned: [EarnedChop], _ shown: EarnedChop?) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(earned.reversed()) { each in
                    Button { pickedID = each.id } label: {
                        VStack(spacing: 4) {
                            ChopPrint(chop: chop, level: each.level, size: 56)
                            // 月令印三档的印文一样，写印材才分得清；别的写日期。
                            Text(chop.category == .monthly ? ChopText.rank(chop, each.level) : ChopText.day(each.date))
                                .font(.caption2)
                                .foregroundStyle(.black.opacity(0.65))
                        }
                        .padding(10)
                        .background(Color.xuan, in: .rect(cornerRadius: 10))
                        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.brass, lineWidth: each.id == shown?.id ? 2.5 : 0) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(ChopText.rank(chop, each.level))，\(ChopText.day(each.date))")
                    .accessibilityAddTraits(each.id == shown?.id ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    /// 正在往哪一档走、做到了多少。到顶了又不能再得的、过了日子的，没有。
    private func progress(_ history: ChopHistory) -> (level: Int, done: Int, goal: Int, text: String)? {
        guard history.isLive, let level = history.nextLevel ?? (chop.renewal == .once || chop.category.isDated ? nil : 0) else { return nil }
        return ChopText.progress(chop, level, focus.chopTally).map { (level, $0.done, $0.goal, $0.text) }
    }

    /// 还差多少：左边是下一档的名字，或者还剩几天；右边是数字。
    @ViewBuilder private func next(_ history: ChopHistory) -> some View {
        if let progress = progress(history) {
            VStack(spacing: 8) {
                HStack {
                    // 没得到过的，名字就在上面；再得一次的，还是这一枚。
                    if history.level != nil, history.nextLevel != nil {
                        Text(ChopText.rank(chop, progress.level))
                    } else if let issue = slot.issue {
                        Text(ChopText.window(issue)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(progress.text).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.subheadline)
                ProgressView(value: Double(progress.done), total: Double(progress.goal))
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
