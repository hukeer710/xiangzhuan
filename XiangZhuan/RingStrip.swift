import FocusEngine
import SwiftUI

/// 一排东西左右滑，中间一个固定的圈：停在圈里的就是选中的。首页挑篆模、收藏柜都用它。
struct RingStrip: View {
    var items: [CollectionItem]
    /// 圈里那件的 id。
    @Binding var ringed: String?
    /// 圈亮到几成：有了的是整圈，还没有的是做到了几成。
    var progress: Double = 1
    var isLocked: (CollectionItem) -> Bool = { _ in false }
    var spoken: (CollectionItem) -> String

    /// 圈的大小；从圈里往外，一件比一件小，离圈心多远也一件件排好。
    private static let ring: CGFloat = 122, big: CGFloat = 104
    private static let sizes: [CGFloat] = [104, 60, 56, 52, 48], places: [CGFloat] = [0, 107, 181, 249, 313]
    /// 滑动时每件占多宽。
    private static let pitch: CGFloat = 72

    /// 排在第几位（可以是半位）时，查表里的数。
    nonisolated private static func between(_ list: [CGFloat], _ away: CGFloat) -> CGFloat {
        let i = min(Int(away), list.count - 2)
        return list[i] + (list[i + 1] - list[i]) * (away - CGFloat(i))
    }

    var body: some View {
        GeometryReader { space in
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(items) { item in
                            Button { withAnimation(.snappy) { ringed = item.id } } label: { tile(item, middle: space.frame(in: .global).midX) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(spoken(item))
                                .accessibilityAddTraits(item.id == ringed ? .isSelected : [])
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .safeAreaPadding(.horizontal, (space.size.width - Self.pitch) / 2)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $ringed, anchor: .center)
                .overlay { ringView.allowsHitTesting(false) }
                // 绑定的位置在第一次排版时不起作用，要自己滑到选中的那件。
                .task { if let ringed { proxy.scrollTo(ringed, anchor: .center) } }
            }
        }
        .frame(height: Self.ring)
        .sensoryFeedback(.selection, trigger: ringed)
    }

    private var ringView: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.2), lineWidth: 2.5)
            Arc(to: progress).stroke(.orange, style: .init(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .frame(width: Self.ring - 3, height: Self.ring - 3)
        .animation(.snappy, value: progress)
        .accessibilityHidden(true)
    }

    /// - Parameter middle: 圈的正中在屏幕上的位置。
    private func tile(_ item: CollectionItem, middle: CGFloat) -> some View {
        ItemIcon(item: item, size: Self.big)
            .clipShape(.circle)
            .saturation(isLocked(item) ? 0.4 : 1)
            .opacity(isLocked(item) ? 0.45 : 1)
            .contentShape(.circle)
            // 离圈越近越大越亮，眼睛自然落在圈里。
            .visualEffect { [pitch = Self.pitch, big = Self.big, sizes = Self.sizes, places = Self.places] view, space in
                let slot = (space.frame(in: .global).midX - middle) / pitch, away = min(abs(slot), CGFloat(sizes.count - 1))
                return view
                    .scaleEffect(Self.between(sizes, away) / big)
                    .offset(x: (slot < 0 ? -1 : 1) * (Self.between(places, away) - away * pitch))
                    .opacity(1 - 0.35 * min(away, 1) - 0.12 * max(away - 1, 0))
            }
            .frame(width: Self.pitch, height: Self.ring)
    }
}

/// 从起点画到几成的圆。
private struct Arc: Shape {
    var to: Double
    var animatableData: Double {
        get { to }
        set { to = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // 动画缩过了零还会弹回来一丝，圆头的线再短也是一个点，所以这么短就不画。
        to > 0.0002 ? Circle().path(in: rect).trimmedPath(from: 0, to: min(to, 1)) : Path()
    }
}
