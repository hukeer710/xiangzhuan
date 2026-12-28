import FocusEngine
import SwiftData
import SwiftUI

/// 点开一枚印章：转着看，翻过来看印面，按住盖一个印；下面写着条件、日期和进度。
struct ChopDetailView: View {
    var slot: ChopSlot
    private var chop: Chop { slot.chop }
    @Environment(FocusModel.self) private var focus
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query private var records: [ChopRecord]
    @State private var stage = ChopStage()
    @State private var haptics = Haptics()
    @State private var isFaceUp = false
    @State private var isReady = false
    @State private var isOpen = false
    @State private var showsBack = false
    @State private var opened = Date.now
    /// 正在看哪一次得到的；没选过就看最新的。
    @State private var pickedID: String?

    private var history: ChopHistory { ChopHistory(slot, records) }

    var body: some View {
        let history = history
        let shown = history.earned.first { $0.id == pickedID } ?? history.earned.last
        DeskPage(isPaper: true) { clear in
            ChopStageView(exhibit: shown.flatMap { ChopExhibit($0, isFirst: records.isFirst($0)) } ?? ChopExhibit(blank: chop), clear: clear, stage: stage, scene: focus.scene, isOpen: isOpen) { isReady = true }
        } panel: {
            if typeSize.isAccessibilitySize {
                // 字调得很大时放不下，下半页自己滚，不盖住印章。
                ScrollView { words(history, shown) }
                    .containerRelativeFrame(.vertical) { height, _ in height * 0.55 }
            } else {
                words(history, shown)
            }
        }
        // 存过的一眨眼就好，不放线条。
        .logoLoading(until: isReady, isOpen: $isOpen, isPaper: true, grace: 0.3)
        // 标题一直占着位置，加载时只是看不见：收起来的话，导航栏会变矮，出来时整页往下跳。
        .navigationTitle(chop.category.title)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(chop.category.title)
                    .font(.headline)
                    .opacity(isOpen ? 1 : 0)
                    .animation(.easeOut(duration: 0.3).delay(0.2), value: isOpen)
            }
        }
        .navigationBarBackButtonHidden(!showsBack)
        .task(id: isOpen) {
            guard isOpen else { return }
            // 页面还在滑进来，等它停稳了、线条也走了，再让返回按钮出来。
            try? await Task.sleep(for: .seconds(max(0.6 - Date.now.timeIntervalSince(opened), 0.3)))
            withAnimation { showsBack = true }
        }
        .navigationBarTitleDisplayMode(.inline)
        .tint(.brass)
        .onAppear {
            // 只抓要用的东西。直接写 `haptics` 会抓住整个页面，页面又抓着 `stage`，关掉以后谁也放不掉，看一枚多占几十兆。
            let isFaceUp = $isFaceUp
            stage.onContact = { [haptics] in haptics.thud() }
            // 视图更新到一半时不能改状态，等这一轮结束。
            stage.onTurnOver = { up in Task { @MainActor in isFaceUp.wrappedValue = up } }
        }
    }

    private func words(_ history: ChopHistory, _ shown: EarnedChop?) -> some View {
        VStack(spacing: Gap.group) {
            VStack(spacing: Gap.block) {
                title(shown)
                if shown != nil { actions }
            }
            if history.earned.count > 1 { prints(history.earned, shown) }
            next(history)
        }
        .padding(.horizontal, Gap.block)
    }

    private func title(_ shown: EarnedChop?) -> some View {
        VStack(spacing: Gap.pair) {
            if let level = shown.map({ chop.levels[$0.level] }) {
                Text(level.name).textLevel(.hero)
                Text(level.rule).textLevel(.note)
                if shown?.level == 0, let reward = Unlocks.reward(of: chop.id) { Text("解锁了\(reward.spokenName)").textLevel(.note) }
            } else {
                Text(chop.riddle == nil ? chop.levels[0].name : "锦盒").textLevel(.hero)
                Text(chop.riddle ?? chop.levels[0].rule).textLevel(.note)
                // 有进度条的，写在进度条上面。
                if let issue = slot.issue, progress(history) == nil { Text(ChopText.window(issue)).textLevel(.note) }
            }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        // 日期写在纸上，读屏读不到，在这里补上。
        .accessibilityValue(shown.map { "\(ChopText.day($0.date))得到" } ?? "还没有得到")
    }

    private var actions: some View {
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Gap.pair)) : AnyLayout(HStackLayout(spacing: Gap.pair))
        return row {
            Button(isFaceUp ? "立起来" : "看印面") { stage.turnOver(!stage.isFaceUp) }
                .buttonStyle(.bordered)
                .tint(Color.ink)
            Button { stage.stamp() } label: { Text("盖印").fontWeight(.semibold).foregroundStyle(.white) }
                .buttonStyle(.borderedProminent)
        }
        .controlSize(.large)
    }

    /// 得到过好几次的，或者升过级的，一次一个印文。点一下看那一次的印章。
    private func prints(_ earned: [EarnedChop], _ shown: EarnedChop?) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Gap.pair) {
                ForEach(earned.reversed()) { each in
                    Button { pickedID = each.id } label: {
                        VStack(spacing: Gap.tight) {
                            ChopPrint(chop: chop, level: each.level, size: 56)
                            // 月令印三档的印文一样，写印材才分得清；别的写日期。
                            Text(chop.category == .monthly ? ChopText.rank(chop, each.level) : ChopText.day(each.date))
                                .font(.caption2)
                                .foregroundStyle(.black.opacity(0.65))
                                .inked(11)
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
            VStack(spacing: Gap.pair) {
                HStack(alignment: .firstTextBaseline) {
                    // 没得到过的，名字就在上面；再得一次的，还是这一枚。
                    if history.level != nil, history.nextLevel != nil {
                        Text(ChopText.rank(chop, progress.level)).textLevel(.name)
                    } else if let issue = slot.issue {
                        Text(ChopText.window(issue)).textLevel(.note)
                    }
                    Spacer()
                    Quantity(progress.text)
                }
                ProgressView(value: Double(progress.done), total: Double(progress.goal))
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
