import FocusEngine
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
    @State private var stage = ChopStage()
    @State private var haptics = Haptics()
    @State private var index = 0

    var body: some View {
        let earned = awards.shown[index]
        VStack(spacing: 0) {
            if let exhibit = ChopExhibit(earned) {
                ChopStageView(exhibit: exhibit, stamping: true, stage: stage, scene: focus.scene)
                    .ignoresSafeArea(edges: .top)
            }
            VStack(spacing: 16) {
                if let chop = earned.chop {
                    let level = chop.levels[earned.level]
                    VStack(spacing: 6) {
                        Text(level.name).font(.largeTitle.bold())
                        Text(level.rule).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .accessibilityElement(children: .combine)
                }
                let isLast = index == awards.shown.count - 1
                if awards.shown.count > 1 {
                    HStack(spacing: 8) {
                        ForEach(awards.shown.indices, id: \.self) { Circle().fill(.white.opacity($0 == index ? 0.9 : 0.25)).frame(width: 7, height: 7) }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("第 \(index + 1) 枚，共 \(awards.shown.count) 枚")
                }
                Button {
                    if isLast { onDone() } else { index += 1 }
                } label: {
                    Text("收下").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            // 字很大时让印章小一点，条件要写全。
            .fixedSize(horizontal: false, vertical: true)
            .padding(24)
        }
        .background(Color(red: 0.07, green: 0.055, blue: 0.045))
        .tint(.brass)
        .onAppear { stage.onContact = { haptics.thud() } }
    }
}
