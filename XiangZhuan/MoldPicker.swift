import FocusEngine
import IncenseGeometry
import SwiftUI

/// 开始之前：挑一块篆模，再在它烧得到的范围里调时长。
///
/// 模具按真实比例一字排开，越大的烧得越久，所以选大小就是选时长。停在圈里的就是选中的。
struct MoldPicker: View {
    @Environment(FocusModel.self) private var focus
    /// 圈里是哪块。
    @State private var ringed: String?

    var body: some View {
        let current = focus.loadout[.mold]
        let mold = molds.first { $0.id == ringed } ?? current
        let choices = current.minuteChoices
        VStack(spacing: Gap.block) {
            // 时长一行的按钮比数字高 7，这一截算在间距里。
            VStack(spacing: Gap.pair - 7) {
                HStack(spacing: Gap.block) {
                    step("minus", "缩短时间", to: focus.minutes - 5, isOn: focus.minutes > (choices.first ?? 0))
                    Quantity("\(focus.minutes) 分钟", size: .hero)
                        .contentTransition(.numericText(value: Double(focus.minutes)))
                        .frame(minWidth: 140)
                    step("plus", "延长时间", to: focus.minutes + 5, isOn: focus.minutes < (choices.last ?? 0))
                }
                Text("\(mold.name) · \(mold.minutes!.lowerBound)–\(mold.minutes!.upperBound) 分钟\(focus.isOnLoan(mold) ? " · 节日限时" : "")").textLevel(.note)
                    .multilineTextAlignment(.center)
            }
            RingStrip(items: molds, ringed: $ringed) { "\($0.name)篆，\($0.minutes!.lowerBound) 到 \($0.minutes!.upperBound) 分钟\(focus.isOnLoan($0) ? "，节日限时" : "")" }
        }
        .onAppear { ringed = current.id }
        // 在收藏柜里换了，回来时圈里也跟着换。
        .onChange(of: current) { _, new in if ringed != new.id { ringed = new.id } }
        .task(id: ringed) { await MoldModel.prepare(around: ringed, in: molds) }
        .task(id: mold) {
            // 停稳了再换，一路滑过去的不算。
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled, ringed == mold.id, focus.loadout[.mold] != mold else { return }
            withAnimation(.snappy) { focus.equip(mold) }
        }
    }

    /// 有了的篆模，从短到长；一样长的先黄铜，再白铜、乌铜。
    private var molds: [CollectionItem] {
        Catalog.items(in: .mold).filter(focus.isUnlocked).sorted {
            ($0.minutes!.lowerBound, Appearance.mold($0).metal.rawValue, $0.id)
                < ($1.minutes!.lowerBound, Appearance.mold($1).metal.rawValue, $1.id)
        }
    }

    private func step(_ symbol: String, _ label: String, to minutes: Int, isOn: Bool) -> some View {
        Button {
            withAnimation(.snappy) { focus.minutes = minutes }
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .frame(width: 40, height: 40)
                .background(.white.opacity(0.08), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .opacity(isOn ? 1 : 0.25)
        .disabled(!isOn)
        .accessibilityLabel(label)
    }
}
