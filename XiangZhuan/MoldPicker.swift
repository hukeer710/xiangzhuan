import FocusEngine
import IncenseGeometry
import SwiftUI

/// 开始之前：挑一块篆模，再在它烧得到的范围里调时长。
///
/// 模具按真实比例一字排开，越大的烧得越久，所以选大小就是选时长。
struct MoldPicker: View {
    @Environment(FocusModel.self) private var focus

    var body: some View {
        let mold = focus.loadout[.mold]
        let choices = mold.minuteChoices
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                HStack(spacing: 22) {
                    step("minus", "短一点", to: focus.minutes - 5, isOn: focus.minutes > (choices.first ?? 0))
                    Text("\(focus.minutes) 分钟")
                        .font(.title2.monospacedDigit())
                        .contentTransition(.numericText(value: Double(focus.minutes)))
                        .frame(minWidth: 116)
                    step("plus", "长一点", to: focus.minutes + 5, isOn: focus.minutes < (choices.last ?? 0))
                }
                Text(Self.caption(mold))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
            strip
        }
    }

    static func caption(_ mold: CollectionItem) -> String { "\(mold.name)篆 · \(measure(mold))" }

    /// 多大、能烧多久。
    static func measure(_ mold: CollectionItem) -> String {
        let size = Appearance.mold(mold).sizeText
        guard let range = mold.minutes else { return size }
        return "\(size) · 能烧 \(range.lowerBound)–\(range.upperBound) 分钟"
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

    private var strip: some View {
        // 从短到长；一样长的先黄铜，再白铜、乌铜。
        let molds = Catalog.items(in: .mold).filter(focus.isUnlocked).sorted {
            ($0.minutes!.lowerBound, Appearance.mold($0).metal.rawValue, $0.id)
                < ($1.minutes!.lowerBound, Appearance.mold($1).metal.rawValue, $1.id)
        }
        let current = focus.loadout[.mold]
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(molds) { mold in
                        let pattern = Appearance.mold(mold)
                        Button {
                            withAnimation(.snappy) {
                                focus.equip(mold)
                                proxy.scrollTo(mold.id, anchor: .center)
                            }
                        } label: {
                            VStack(spacing: 5) {
                                SealFace(pattern: pattern, size: CGFloat(pattern.diameter) * 370)
                                    .padding(4)
                                    .overlay { Circle().stroke(.orange, lineWidth: mold == current ? 2 : 0) }
                                    .frame(height: 74)
                                Text(mold.name)
                                    .font(.caption)
                                    .foregroundStyle(mold == current ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
                                Text("\(mold.minutes!.lowerBound)–\(mold.minutes!.upperBound) 分")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(mold == current ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                            }
                        }
                        .buttonStyle(.plain)
                        .id(mold.id)
                        .accessibilityLabel("\(mold.name)篆，\(mold.minutes!.lowerBound) 到 \(mold.minutes!.upperBound) 分钟")
                        .accessibilityAddTraits(mold == current ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.center, for: .alignment)
            .onAppear { proxy.scrollTo(current.id, anchor: .center) }
        }
    }
}
