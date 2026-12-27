import CoreGraphics
import CoreText
import IncenseGeometry
import simd
import UIKit

/// 印面的刻法。坐标用毫米，原点在正中，x 向右、y 向下，是盖在纸上看到的方向。
/// 立体的印面和纸上的印文都从这里来，所以一定对得上。
enum ChopCarving {
    /// 刻进去多深（毫米）。
    static let depth: CGFloat = 1.3

    /// 印面的大小（毫米）。
    static func size(_ form: ChopForm) -> CGSize {
        switch form {
        case .tile: CGSize(width: 26, height: 26)
        case .blossom: CGSize(width: 19, height: 32)
        case .boulder: CGSize(width: 35, height: 30)
        }
    }

    /// 印面的轮廓。
    static func outline(_ form: ChopForm) -> CGPath {
        switch form {
        case .tile, .blossom:
            let s = size(form)
            return CGPath(roundedRect: CGRect(x: -s.width / 2, y: -s.height / 2, width: s.width, height: s.height), cornerWidth: 1.1, cornerHeight: 1.1, transform: nil)
        case .boulder:
            let path = CGMutablePath()
            path.addLines(between: (0..<220).map {
                let a = Float($0) / 220 * 2 * .pi, r = ChopBoulder.reach(a) * 1000
                return CGPoint(x: CGFloat(cos(a) * r), y: CGFloat(sin(a) * r))
            })
            path.closeSubpath()
            return path
        }
    }

    /// 沾得到印泥的部分，也就是没刻掉的部分。
    static func inked(_ form: ChopForm, _ face: ChopDesign.Face) -> CGPath {
        // 印面的边用久了会磕碰，印身还是直的。
        let outer = worn(outline(form), by: 0.12, seed: 3), text = glyphs(form, face)
        guard face.isRed else { return outer.subtracting(text, using: .winding) }
        // 朱文：留一道边框，字和边框之间空开。
        let s = size(form), wall: CGFloat = 1.25
        var inset = CGAffineTransform(scaleX: 1 - 2 * wall / s.width, y: 1 - 2 * wall / s.height)
        let inner = outer.copy(using: &inset) ?? outer
        return outer.subtracting(inner, using: .winding).union(text, using: .winding)
    }

    /// 字的笔画。
    private static func glyphs(_ form: ChopForm, _ face: ChopDesign.Face) -> CGPath {
        let s = size(form)
        let margin: CGFloat = form == .boulder ? 6.6 : face.isRed ? 3.1 : 2.9
        let width: CGFloat = face.isRed ? 1.25 : 2.05
        let area = CGRect(x: -s.width / 2, y: -s.height / 2, width: s.width, height: s.height).insetBy(dx: margin, dy: margin)
        let text = Array(face.text), gap: CGFloat = face.isRed ? 1.9 : 1.5
        let n = CGFloat(text.count)
        let line = CGMutablePath()
        let shares = text.map { CGFloat(ChopGlyph.breadth($0)) }, whole = shares.reduce(0, +)
        var right = area.maxX
        for (i, character) in text.enumerated() {
            // 竖长的印从上往下读，方的从右往左读。
            let cell: CGRect
            if form == .blossom {
                let h = (area.height - gap * (n - 1)) / n
                cell = CGRect(x: area.minX, y: area.minY + CGFloat(i) * (h + gap), width: area.width, height: h)
            } else {
                let w = (area.width - gap * (n - 1)) * shares[i] / whole
                cell = CGRect(x: right - w, y: area.minY, width: w, height: area.height)
                right -= w + gap
            }
            let inside = cell.insetBy(dx: width / 2, dy: width / 2)
            for stroke in ChopGlyph.strokes(character) ?? [] {
                add(stroke.map { CGPoint(x: inside.minX + CGFloat($0.x) * inside.width, y: inside.minY + CGFloat($0.y) * inside.height) }, corner: width * 0.55, to: line)
            }
        }
        let fat = line.copy(strokingWithWidth: width, lineCap: .square, lineJoin: .round, miterLimit: 2).normalized(using: .winding)
        return worn(fat, by: face.isRed ? 0.10 : 0.15, seed: 11)
    }

    /// 一笔，转角略圆。
    private static func add(_ points: [CGPoint], corner: CGFloat, to path: CGMutablePath) {
        guard let first = points.first, let last = points.last else { return }
        if points.count > 3, first == last {
            let ring = Array(points.dropLast())
            path.move(to: CGPoint(x: (ring[0].x + ring[1].x) / 2, y: (ring[0].y + ring[1].y) / 2))
            for i in 1...ring.count { path.addArc(tangent1End: ring[i % ring.count], tangent2End: ring[(i + 1) % ring.count], radius: corner) }
            path.closeSubpath()
        } else {
            path.move(to: first)
            for i in 1..<max(points.count - 1, 1) { path.addArc(tangent1End: points[i], tangent2End: points[i + 1], radius: corner) }
            path.addLine(to: last)
        }
    }

    /// 刀刻的边不是笔直的：拆成短线，每一点偏一点点。
    private static func worn(_ path: CGPath, by amount: CGFloat, seed: Int) -> CGPath {
        let result = CGMutablePath()
        var start = CGPoint.zero, last = CGPoint.zero
        func moved(_ p: CGPoint) -> CGPoint {
            let q = SIMD2(Float(p.x), Float(p.y)) * 0.75
            return CGPoint(x: p.x + CGFloat(Noise.fractal(q, octaves: 3, seed: seed)) * amount * 1.6,
                           y: p.y + CGFloat(Noise.fractal(q, octaves: 3, seed: seed + 20)) * amount * 1.6)
        }
        func line(to p: CGPoint) {
            let steps = max(Int(hypot(p.x - last.x, p.y - last.y) / 0.35), 1)
            for k in 1...steps {
                let t = CGFloat(k) / CGFloat(steps)
                result.addLine(to: moved(CGPoint(x: last.x + (p.x - last.x) * t, y: last.y + (p.y - last.y) * t)))
            }
            last = p
        }
        path.flattened(threshold: 0.02).applyWithBlock { e in
            switch e.pointee.type {
            case .moveToPoint:
                start = e.pointee.points[0]
                last = start
                result.move(to: moved(start))
            case .addLineToPoint: line(to: e.pointee.points[0])
            case .closeSubpath:
                if hypot(start.x - last.x, start.y - last.y) > 0.01 { line(to: start) }
                result.closeSubpath()
            default: break
            }
        }
        return result
    }

    // MARK: - 位图

    /// 盖出来的印文，白色是有印泥的地方。印泥有厚有薄，边上有几处没盖实。
    static func impression(_ form: ChopForm, _ face: ChopDesign.Face, pixels: Int = 640) -> CGImage? {
        let s = size(form), side = max(s.width, s.height) * margin, scale = CGFloat(pixels) / side
        return mask(width: pixels, height: pixels) { context in
            context.translateBy(x: CGFloat(pixels) / 2, y: CGFloat(pixels) / 2)
            context.scaleBy(x: scale, y: scale)
            context.addPath(inked(form, face))
            context.fillPath()
        } shade: { x, y in
            let p = SIMD2(Float(x), Float(y)) / Float(pixels)
            let press = Noise.fractal(p * 6, octaves: 3, seed: 5), grit = Noise.fractal(p * 120, octaves: 2, seed: 9)
            // 压得轻的地方，纸的纹理会露出来。
            let bare = simd_smoothstep(0.20, 0.50, grit * 0.8 + press * 0.75)
            return min(0.86 - 0.34 * press + 0.10 * grit, 1) * (1 - 0.80 * bare)
        }
    }

    /// 印文图片的边长是印面长边的多少倍。
    static let margin: CGFloat = 1.08

    /// 边款：竖着刻的小字，从右往左。白色是刻掉的地方。
    static func note(_ columns: [String], width: Int, height: Int) -> CGImage? {
        let longest = columns.map(\.count).max() ?? 1
        let step = min(CGFloat(height) * 0.94 / CGFloat(longest), CGFloat(width) / CGFloat(columns.count) * 0.82)
        let font = noteFont(size: step * 0.96)
        return mask(width: width, height: height) { context in
            UIGraphicsPushContext(context)
            let total = step * 1.18 * CGFloat(columns.count)
            for (i, column) in columns.enumerated() {
                let x = (CGFloat(width) + total) / 2 - (CGFloat(i) + 0.5) * step * 1.18
                for (k, character) in column.enumerated() {
                    let text = NSAttributedString(string: String(character), attributes: [.font: font, .foregroundColor: UIColor.white])
                    let box = text.size()
                    text.draw(at: CGPoint(x: x - box.width / 2, y: CGFloat(height) * 0.03 + (CGFloat(k) + 0.5) * step - box.height / 2))
                }
            }
            UIGraphicsPopContext()
        } shade: { _, _ in 1 }
    }

    private static func noteFont(size: CGFloat) -> UIFont {
        for name in ["STKaitiSC-Regular", "KaitiSC-Regular", "STSongti-SC-Regular", "STSong"] {
            if let font = UIFont(name: name, size: size) { return font }
        }
        let base = UIFont.systemFont(ofSize: size, weight: .regular)
        return base.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? base
    }

    /// 画一张遮罩：先用白色画形状，再逐点乘上深浅。四个通道一样，当透明度用；不标成带透明度的图，不然深浅会被除掉。
    private static func mask(width: Int, height: Int, draw: (CGContext) -> Void, shade: (Int, Int) -> Float) -> CGImage? {
        var gray = [UInt8](repeating: 0, count: width * height)
        let drawn = gray.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            // 改成 y 向下，和毫米坐标、UIKit 一致。
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            context.setFillColor(gray: 1, alpha: 1)
            draw(context)
            return true
        }
        guard drawn else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width where gray[y * width + x] > 0 {
                let v = UInt8(min(max(Float(gray[y * width + x]) * shade(x, y), 0), 255))
                for c in 0..<4 { pixels[(y * width + x) * 4 + c] = v }
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
