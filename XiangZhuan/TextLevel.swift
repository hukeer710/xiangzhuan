import SwiftUI

/// 全 App 的字分五级，大小、粗细、颜色一起定。橙色和黄铜色不表示层级：只给选中的和能按的。
enum TextLevel {
    /// 一页里最要紧的一样：印章的名字、倒计时。
    case hero
    /// 一段内容的标题：2027 年、黄铜、月历上的月份。
    case title
    /// 一样东西的名字：一炉香、一枚印章。
    case name
    /// 名字下面的一句话：怎么得到、怎么做。
    case note
    /// 顺带一提：时间、范围、件数。
    case detail

    var font: Font {
        switch self {
        case .hero: .largeTitle.bold()
        case .title: .title3.weight(.semibold)
        case .name: .headline
        case .note: .subheadline
        case .detail: .footnote
        }
    }

    /// 默认字号下字有多高。
    var em: CGFloat {
        switch self {
        case .hero: 34
        case .title: 20
        case .name: 17
        case .note: 15
        case .detail: 13
        }
    }

    var isQuiet: Bool { self == .note || self == .detail }
}

extension View {
    func textLevel(_ level: TextLevel) -> some View {
        font(level.font).foregroundStyle(level.isQuiet ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)).inked(level.em)
    }
}

/// 带单位的数字：数字是主角，单位小一号、灰一些。"60 / 100 天"里做到的 60 是主角，后面都算陪衬。
struct Quantity: View {
    enum Size { case hero, stat, row }

    var text: String
    var size = Size.row
    /// 整个都灰着，比如灭了的那炉。
    var isMuted = false

    init(_ text: String, size: Size = .row, isMuted: Bool = false) {
        (self.text, self.size, self.isMuted) = (text, size, isMuted)
    }

    var body: some View {
        let em: CGFloat = switch size { case .hero: 34; case .stat: 28; case .row: 17 }
        return Text(styled).inked(em)
    }

    private var styled: AttributedString {
        let (number, unit): (Font, Font) = switch size {
        case .hero: (.largeTitle.bold(), .title3)
        case .stat: (.title.bold(), .footnote)
        case .row: (.headline, .footnote)
        }
        // "/"后面的都是陪衬；没有"/"的，数字是主角，汉字是陪衬。
        let slash = text.firstIndex(of: "/")
        var result = AttributedString()
        for i in text.indices {
            let isNumber = slash.map { i < $0 } ?? (text[i].isASCII && text[i] != " ")
            var piece = AttributedString(String(text[i]))
            piece.font = isNumber ? number.monospacedDigit() : unit.monospacedDigit()
            piece.foregroundColor = isNumber && !isMuted ? .primary : .secondary
            result += piece
        }
        return result
    }
}

/// 间距只有四档，由外到内一档比一档小。量的是眼睛看到的空白，从笔画到笔画。
enum Gap {
    /// 组和组之间。
    static let group: CGFloat = 32
    /// 一组里的各块之间；也是屏幕两边留的宽度。
    static let block: CGFloat = 20
    /// 图和它的字、并排的两样东西。
    static let pair: CGFloat = 12
    /// 名字和它的说明、图标和它的字。
    static let tight: CGFloat = 6
}

extension View {
    /// 去掉字上下自带的空白，这样写多少间距就看到多少。
    func inked(_ em: CGFloat) -> some View { modifier(Inked(em: em)) }
}

private struct Inked: ViewModifier {
    @ScaledMetric private var em: CGFloat
    init(em: CGFloat) { _em = ScaledMetric(wrappedValue: em, relativeTo: em > 30 ? .largeTitle : em > 18 ? .title3 : em > 16 ? .headline : em > 14 ? .subheadline : .footnote) }
    func body(content: Content) -> some View { InkBox(em: em) { content } }
}

/// 高度只算到笔画：第一行字的顶到最后一行字的底。
private struct InkBox: Layout {
    var em: CGFloat
    private func ink(_ d: ViewDimensions) -> (top: CGFloat, bottom: CGFloat) {
        (d[VerticalAlignment.firstTextBaseline] - em * 0.85, d[VerticalAlignment.lastTextBaseline] + em * 0.08)
    }
    /// 字只按宽度折行。高度不够时也写完整，不截断成"…"。
    private func full(_ proposal: ProposedViewSize) -> ProposedViewSize { .init(width: proposal.width, height: nil) }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let d = subviews[0].dimensions(in: full(proposal)), y = ink(d)
        return CGSize(width: d.width, height: max(y.bottom - y.top, 0))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let y = ink(subviews[0].dimensions(in: full(proposal)))
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY - y.top), proposal: full(proposal))
    }
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? {
        let d = subviews[0].dimensions(in: full(proposal))
        guard guide == .firstTextBaseline || guide == .lastTextBaseline else { return nil }
        return d[guide] - ink(d).top
    }
}
