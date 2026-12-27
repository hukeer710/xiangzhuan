import SwiftUI

/// 系统图标里没有的两个，自己画。大小和线条粗细都跟着旁边的日历图标走。
struct DrawnIcon: View {
    enum Kind { case chop, cabinet }

    var kind: Kind

    var body: some View {
        // 占的地方和系统图标一样大，几个按钮排在一起才一样高。
        Image(systemName: "calendar").hidden().overlay {
            GeometryReader { space in
                let size = space.size.width
                Outline(kind: kind)
                    .stroke(style: StrokeStyle(lineWidth: size * 0.0725, lineCap: .round, lineJoin: .round))
                    .frame(width: size, height: size)
                    .position(x: space.size.width / 2, y: space.size.height / 2)
            }
        }
    }

    /// 在 24×24 的格子里画，再缩放。
    private struct Outline: Shape {
        var kind: Kind

        func path(in rect: CGRect) -> Path {
            var path = Path()
            switch kind {
            case .chop:
                // 钮、印身、纸上的一道印痕。
                path.move(to: CGPoint(x: 9.6, y: 11))
                path.addCurve(to: CGPoint(x: 12, y: 2.6), control1: CGPoint(x: 10.8, y: 7.6), control2: CGPoint(x: 7.4, y: 2.6))
                path.addCurve(to: CGPoint(x: 14.4, y: 11), control1: CGPoint(x: 16.6, y: 2.6), control2: CGPoint(x: 13.2, y: 7.6))
                path.addRoundedRect(in: CGRect(x: 4.2, y: 11, width: 15.6, height: 6.4), cornerSize: CGSize(width: 1.8, height: 1.8), style: .continuous)
                path.addLines([CGPoint(x: 4.8, y: 21), CGPoint(x: 19.2, y: 21)])
            case .cabinet:
                // 多宝格：上下两层，隔板错开，两只脚。
                path.addRoundedRect(in: CGRect(x: 3, y: 3, width: 18, height: 16.4), cornerSize: CGSize(width: 2.6, height: 2.6), style: .continuous)
                path.addLines([CGPoint(x: 3, y: 11.2), CGPoint(x: 21, y: 11.2)])
                path.addLines([CGPoint(x: 14.4, y: 3), CGPoint(x: 14.4, y: 11.2)])
                path.addLines([CGPoint(x: 9.6, y: 11.2), CGPoint(x: 9.6, y: 19.4)])
                for x in [6.0, 18.0] { path.addLines([CGPoint(x: x, y: 19.4), CGPoint(x: x, y: 21.6)]) }
            }
            return path.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
        }
    }
}
