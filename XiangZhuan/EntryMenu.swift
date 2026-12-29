import SwiftUI

/// 首页左上角的按钮：点一下，四个入口从它那里一个个落下来，在它下面排成一列，只有图案；再点或者点别处就收回去。
struct EntryMenu: View {
    enum Choice: CaseIterable { case records, collection, book, settings }

    @Binding var isOpen: Bool
    /// 有得到了还没看过的印章：收着时红点挂在按钮上，打开后挂在印谱上。
    var hasNewChop: Bool
    var onChoose: (Choice) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 上下两个中心隔多远：按钮高 38，缝 9。
    private static let pitch: CGFloat = 47

    var body: some View {
        ZStack(alignment: .topLeading) {
            // 点别处只是收起来，不会同时转动香炉、按到"开始"。
            // 一直留着，只切换接不接触摸：放在 if 里的话，收起的动画没走完时它还在，会吃掉紧接着的一次点按。
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .gesture(DragGesture(minimumDistance: 0).onEnded { _ in set(false) })
                .allowsHitTesting(isOpen)
                .accessibilityHidden(true)
            ZStack {
                shade
                ForEach(Array(Choice.allCases.enumerated()), id: \.element) { index, choice in
                    entry(choice)
                        .scaleEffect(isOpen || reduceMotion ? 1 : 0.5)
                        .opacity(isOpen ? 1 : 0)
                        .offset(y: isOpen || reduceMotion ? Self.pitch * CGFloat(index + 1) : 0)
                        // 一个跟着一个出来，收的时候一起收。
                        .animation(motion.delay(isOpen && !reduceMotion ? Double(index) * 0.035 : 0), value: isOpen)
                }
                toggle
            }
            .buttonStyle(.plain)
            // 和声音按钮一样亮，不抢眼。
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isOpen ? .isModal : [])
        .accessibilityAction(.escape) { set(false) }
    }

    /// 打开时这一列背后的桌子和香瓶暗下去，图案才看得清。四周慢慢化开，看不出边，也不碰中间的标签。
    private var shade: some View {
        EllipticalGradient(stops: (0...8).map { i in
            let t = Double(i) / 8
            return .init(color: Color.dusk.opacity(0.85 * (1 - t * t * (3 - 2 * t))), location: 0.2 + 0.8 * t)
        })
        .frame(width: 230, height: 510)
        .opacity(isOpen ? 1 : 0)
        .frame(width: 0, height: 0)
        .offset(y: Self.pitch * 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var toggle: some View {
        Button { set(!isOpen) } label: {
            Image(systemName: isOpen ? "xmark" : "line.3.horizontal")
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                .topButton()
        }
        .overlay(alignment: .topTrailing) { if hasNewChop { dot.opacity(isOpen ? 0 : 1) } }
        .accessibilityLabel(isOpen ? "收起" : "菜单")
        .accessibilityValue(hasNewChop && !isOpen ? "有新印章" : "")
    }

    private func entry(_ choice: Choice) -> some View {
        let isNew = choice == .book && hasNewChop
        return Button {
            set(false)
            onChoose(choice)
        } label: {
            Group {
                switch choice {
                case .records: Image(systemName: "calendar")
                case .collection: DrawnIcon(kind: .cabinet)
                case .book: DrawnIcon(kind: .chop)
                case .settings: Image(systemName: "slider.horizontal.3")
                }
            }
            .topButton()
        }
        .overlay(alignment: .topTrailing) { if isNew { dot } }
        .allowsHitTesting(isOpen)
        .accessibilityHidden(!isOpen)
        .accessibilityLabel(name(of: choice))
        .accessibilityValue(isNew ? "有新印章" : "")
    }

    private func name(of choice: Choice) -> String {
        switch choice {
        case .records: "专注记录"
        case .collection: "收藏柜"
        case .book: "印谱"
        case .settings: "设置"
        }
    }

    /// 正好压在右上角的边上。
    private var dot: some View {
        Circle().fill(.red).frame(width: 9, height: 9).offset(x: -1, y: 1).allowsHitTesting(false)
    }

    private var motion: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : isOpen ? .bouncy(duration: 0.42, extraBounce: 0.08) : .smooth(duration: 0.28)
    }

    private func set(_ open: Bool) {
        withAnimation(.smooth(duration: 0.28)) { isOpen = open }
    }
}

extension View {
    /// 首页顶上的按钮：宽一点的长圆形。大小固定，字调得再大，顶上一排也放得下。
    func topButton() -> some View {
        font(.system(size: 17, weight: .medium))
            .frame(width: 54, height: 38)
            .background(.white.opacity(0.08), in: .capsule)
            // 看着不大，能点的范围往外多一圈，正好用上按钮之间的空。
            .contentShape(Rectangle().inset(by: -4.5))
    }
}
