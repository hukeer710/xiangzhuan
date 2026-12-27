import CoreGraphics

/// 节令印上，刻在字旁边的小图案。
public enum ChopMotif: String, Sendable, CaseIterable {
    /// 元旦：日出。春节：鱼。元宵：灯。清明：柳。端午：粽子。
    case sunrise, fish, lantern, willow, zongzi
    /// 七夕：鹊桥。中秋：云里的月亮。重阳：山。冬至：雪花。
    case bridge, moon, mountain, snow

    /// 图案占多大，毫米。
    public static let size = CGSize(width: 10.6, height: 5.8)

    /// 要刻的地方。原点在正中，x 向右、y 向下，和印面一样。
    public var path: CGPath {
        switch self {
        case .sunrise:
            let sun = Self.disc(0, 1.3, 2.0).intersection(CGPath(rect: CGRect(x: -3, y: -3, width: 6, height: 4.2), transform: nil))
            let rays = (0..<7).map { i in
                let a = -CGFloat.pi * (CGFloat(i) + 0.5) / 7
                return Self.line([(cos(a) * 2.8 * 1.1, 1.2 + sin(a) * 2.8), (cos(a) * 4.0 * 1.2, 1.2 + sin(a) * 3.85)], 0.62)
            }
            return Self.union([sun, Self.line([(-5.0, 2.3), (5.0, 2.3)], 0.72)] + rays)
        case .fish:
            let body = CGMutablePath()
            body.move(to: CGPoint(x: -5.2, y: 0.2))
            body.addCurve(to: CGPoint(x: 2.9, y: 0), control1: CGPoint(x: -3.6, y: -3.2), control2: CGPoint(x: 0.6, y: -2.9))
            body.addCurve(to: CGPoint(x: -5.2, y: 0.2), control1: CGPoint(x: 0.6, y: 2.9), control2: CGPoint(x: -3.6, y: 3.0))
            body.closeSubpath()
            let tail = Self.shape([(2.0, 0), (5.2, -2.7), (4.2, 0), (5.2, 2.7)])
            let cuts = [Self.disc(-3.55, -0.35, 0.42), Self.arc(-4.2, 0, 1.95, from: -0.95, to: 0.95, 0.42)]
                + [(-1.2, -0.9), (-1.2, 0.9), (0.2, 0)].map { Self.arc($0.0 - 0.5, $0.1, 0.95, from: -1.0, to: 1.0, 0.36) }
            return Self.union([body, tail]).subtracting(Self.union(cuts), using: .winding)
        case .lantern:
            let body = CGPath(ellipseIn: CGRect(x: -3.7, y: -2.35, width: 7.4, height: 3.7), transform: nil)
            let ribs = [Self.line([(0, -2.6), (0, 1.6)], 0.38)] + [1.35, 2.6].flatMap { r in [-1.0, 1.0].map { s in Self.curve((0.25 * s, -2.6), (s * r * 1.32, -0.5), (0.25 * s, 1.6), 0.38) } }
            let caps = [Self.line([(-1.2, -2.6), (1.2, -2.6)], 0.55), Self.line([(-1.2, 1.6), (1.2, 1.6)], 0.55)]
            let tassels = [-0.95, 0, 0.95].map { Self.line([($0, 1.6), ($0, 2.65)], 0.42) }
            return Self.union([body.subtracting(Self.union(ribs), using: .winding)] + caps + tassels)
        case .willow:
            let leaves: [(CGFloat, CGFloat, CGFloat)] = [(-3.9, -1.75, 0.95), (-2.9, -1.45, -0.55), (-1.9, -1.0, 1.05), (-0.7, -0.55, -0.45), (0.3, 0, 1.1), (1.4, 0.45, -0.35), (2.4, 0.95, 1.0), (3.3, 1.35, -0.1)]
            return Self.union([Self.curve((-5.1, -2.2), (-0.8, -1.2), (3.8, 1.5), 0.48)] + leaves.map { x, y, a in Self.leaf(x, y, angle: a, long: 2.35, wide: 0.52) })
        case .zongzi:
            // 一大一小两只，圆胖的三角。叶子的折痕和系的绳是空开的，不能多：纸上斜着看会压扁，线一多就碎了。
            let whole = Self.blob((-0.45, -2.55), [
                ((-0.2, -2.95), (0.2, -2.95), (0.45, -2.55)), ((1.1, -1.5), (2.0, 0.2), (2.55, 1.35)), ((2.95, 2.2), (2.5, 2.75), (1.7, 2.75)),
                ((0.6, 2.8), (-0.6, 2.8), (-1.7, 2.75)), ((-2.5, 2.75), (-2.95, 2.2), (-2.55, 1.35)), ((-2.0, 0.2), (-1.1, -1.5), (-0.45, -2.55)),
            ])
            let fold = Self.curve((0.05, -1.95), (-0.2, -1.0), (-0.95, -0.05), 0.32)
            let string = [Self.curve((-2.9, 0.6), (0, 1.15), (2.9, 0.6), 0.38)] + [-1.0, 1.0].map { (s: CGFloat) in Self.curve((0, 0.85), (0.5 * s, 1.4), (0.75 * s, 2.15), 0.32) }
            let one = whole.subtracting(Self.union([fold] + string), using: .winding)
            return Self.union([(-2.4, 0, 1.0), (2.95, 0.55, 0.8)].map { (x: CGFloat, y: CGFloat, scale: CGFloat) in
                var place = CGAffineTransform(translationX: x, y: y).scaledBy(x: scale, y: scale)
                return one.copy(using: &place) ?? one
            })
        case .bridge:
            let arch = [Self.curve((-5.0, 2.5), (0, -1.7), (5.0, 2.5), 0.72), Self.curve((-3.2, 2.6), (0, 0.4), (3.2, 2.6), 0.42)]
            return Self.union(arch + [Self.star(-3.5, -1.35, 1.5), Self.star(3.5, -1.35, 1.5), Self.disc(-1.2, -1.9, 0.34), Self.disc(0.1, -1.35, 0.34), Self.disc(1.3, -2.1, 0.34)])
        case .moon:
            let clouds = [[(-5.0, 0.75), (0.9, 0.75)], [(-2.9, 2.1), (4.2, 2.1)]].map { Self.line($0, 0.72) } + [Self.disc(-3.1, 0.45, 0.75), Self.disc(1.8, 1.75, 0.75)]
            let gap = Self.union(clouds).copy(strokingWithWidth: 0.9, lineCap: .round, lineJoin: .round, miterLimit: 2)
            return Self.union([Self.disc(0.9, -0.15, 2.7).subtracting(gap, using: .winding)] + clouds)
        case .mountain:
            let ridge = Self.shape([(-5.2, 2.7), (-3.3, -0.5), (-2.1, 1.0), (0.4, -2.8), (2.5, 0.4), (3.5, -0.9), (5.2, 2.7)])
            let folds = [[(0.35, -1.1), (-0.5, 0.6), (-0.1, 1.6)], [(1.4, 0.4), (1.9, 1.7)], [(-3.2, 0.7), (-3.5, 1.7)], [(3.5, 0.4), (3.8, 1.6)], [(-1.6, 1.6), (-1.7, 1.9)]].map { Self.line($0, 0.40) }
            return Self.union([ridge.subtracting(Self.union(folds), using: .winding), Self.disc(-3.9, -2.1, 0.7)])
        case .snow:
            return Self.union([Self.flake(0, 0, 2.6, 0.50, barbs: true), Self.flake(-4.1, 1.1, 1.05, 0.38, barbs: false), Self.flake(4.1, -1.1, 1.05, 0.38, barbs: false)])
        }
    }

    // MARK: - 小零件

    private static func union(_ parts: [CGPath]) -> CGPath { parts.dropFirst().reduce(parts[0]) { $0.union($1, using: .winding) } }
    private static func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), transform: nil) }
    private static func shape(_ points: [(CGFloat, CGFloat)]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }
    /// 弯弯的一整块：从一点出发，每一段是两个控制点和终点。
    private static func blob(_ start: (CGFloat, CGFloat), _ parts: [((CGFloat, CGFloat), (CGFloat, CGFloat), (CGFloat, CGFloat))]) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: start.0, y: start.1))
        for (a, b, end) in parts { path.addCurve(to: CGPoint(x: end.0, y: end.1), control1: CGPoint(x: a.0, y: a.1), control2: CGPoint(x: b.0, y: b.1)) }
        path.closeSubpath()
        return path
    }
    private static func stroked(_ path: CGPath, _ width: CGFloat) -> CGPath {
        path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2).normalized(using: .winding)
    }
    private static func line(_ points: [(CGFloat, CGFloat)], _ width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        return stroked(path, width)
    }
    private static func curve(_ a: (CGFloat, CGFloat), _ c: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: a.0, y: a.1))
        path.addQuadCurve(to: CGPoint(x: b.0, y: b.1), control: CGPoint(x: c.0, y: c.1))
        return stroked(path, width)
    }
    private static func arc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, from: CGFloat, to: CGFloat, _ width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: from, endAngle: to, clockwise: false)
        return stroked(path, width)
    }
    private static func leaf(_ x: CGFloat, _ y: CGFloat, angle: CGFloat, long: CGFloat, wide: CGFloat) -> CGPath {
        let place = CGAffineTransform(translationX: x, y: y).rotated(by: angle)
        let path = CGMutablePath()
        path.move(to: .zero, transform: place)
        path.addQuadCurve(to: CGPoint(x: long, y: 0), control: CGPoint(x: long * 0.45, y: -wide * 2), transform: place)
        path.addQuadCurve(to: .zero, control: CGPoint(x: long * 0.45, y: wide * 2), transform: place)
        path.closeSubpath()
        return path
    }
    /// 四个角的星。
    private static func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
        shape((0..<8).map { i in
            let a = CGFloat(i) * .pi / 4, k = i % 2 == 0 ? r : r * 0.36
            return (x + sin(a) * k, y - cos(a) * k)
        })
    }
    private static func flake(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ width: CGFloat, barbs: Bool) -> CGPath {
        union((0..<6).flatMap { i -> [CGPath] in
            let a = CGFloat(i) * .pi / 3 + .pi / 2, d = (cos(a), sin(a))
            var arms = [line([(x, y), (x + d.0 * r, y + d.1 * r)], width)]
            if barbs {
                for s in [-1.0, 1.0] {
                    let b = a + s * 0.85, root = r * 0.52
                    arms.append(line([(x + d.0 * root, y + d.1 * root), (x + d.0 * root + cos(b) * r * 0.36, y + d.1 * root + sin(b) * r * 0.36)], width * 0.85))
                }
            }
            return arms
        })
    }
}
