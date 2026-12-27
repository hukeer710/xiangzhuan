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

    var isQuiet: Bool { self == .note || self == .detail }
}

extension View {
    func textLevel(_ level: TextLevel) -> some View {
        font(level.font).foregroundStyle(level.isQuiet ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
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
        Text(styled)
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
