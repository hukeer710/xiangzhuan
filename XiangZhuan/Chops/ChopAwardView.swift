import FocusEngine
import SwiftData
import SwiftUI

/// 一次要展示的印章：最多依次展示三枚，其余在印谱里看。
struct ChopAwards: Identifiable, Equatable {
    let id = UUID()
    var shown: [EarnedChop]

    init(_ all: [EarnedChop]) {
        // 同一枚连升几档，只展示最高的那档；重复得到的，只展示最近一次。月令印每个月是单独的一枚。
        let best = Dictionary(grouping: all, by: \.issueID).values.compactMap { $0.max { ($0.level, $0.date) < ($1.level, $1.date) } }
        shown = Array(best.sorted { ($0.date, $0.level) > ($1.date, $1.level) }.prefix(3))
    }
}

/// 得到印章的时刻：印章落到纸上盖出印文，看清楚了点"收下"。这时就可以转着看。
struct ChopAwardView: View {
    var awards: ChopAwards
    var onDone: () -> Void
    @Environment(FocusModel.self) private var focus
    @Query private var records: [ChopRecord]
    @State private var stage = ChopStage()
    @State private var haptics = Haptics()
    @State private var index = 0
    @State private var isReady = false
    @State private var isOpen = false

    var body: some View {
        let earned = awards.shown[index]
        DeskPage(isPaper: true) { clear in
            if let exhibit = ChopExhibit(earned, isFirst: records.isFirst(earned)) {
                ChopStageView(exhibit: exhibit, stamping: true, clear: clear, stage: stage, scene: focus.scene, isOpen: isOpen) { isReady = true }
            }
        } panel: {
            VStack(spacing: Gap.group) {
                if let chop = earned.chop {
                    let level = chop.levels[earned.level]
                    VStack(spacing: Gap.pair) {
                        Text(level.name).textLevel(.hero)
                        Text(level.rule).textLevel(.note)
                        // 只有头一次得到时才换来东西。
                        if earned.level == 0, records.isFirst(earned), let reward = Unlocks.reward(of: chop.id) {
                            Text("解锁了\(reward.spokenName)").textLevel(.note)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .accessibilityElement(children: .combine)
                }
                VStack(spacing: Gap.block) {
                    if awards.shown.count > 1 {
                        HStack(spacing: Gap.tight) {
                            ForEach(awards.shown.indices, id: \.self) { Circle().fill(Color.ink.opacity($0 == index ? 0.9 : 0.25)).frame(width: 7, height: 7) }
                        }
                        .accessibilityElement()
                        .accessibilityLabel("第 \(index + 1) 枚，共 \(awards.shown.count) 枚")
                    }
                    Button {
                        if index == awards.shown.count - 1 { onDone() } else { index += 1 }
                    } label: {
                        Text("收下").fontWeight(.semibold).foregroundStyle(.white).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
            .padding(.horizontal, Gap.block)
        }
        .logoLoading(until: isReady, isOpen: $isOpen, isPaper: true)
        .statusBarHidden(!isOpen)
        .tint(.brass)
        // 状态栏的字也要是深色的。
        .preferredColorScheme(.light)
        // 只抓 `haptics`，不抓整个页面，不然关掉以后印章还留在内存里。
        .onAppear { stage.onContact = { [haptics] in haptics.thud() } }
    }
}
