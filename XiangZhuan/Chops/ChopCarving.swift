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
        case .plain: CGSize(width: 22, height: 22)
        case .round: CGSize(width: 24, height: 24)
        case .gourd: CGSize(width: 22, height: 34)
        case .beast: CGSize(width: 31, height: 31)
        case .casket: CGSize(width: CGFloat(ChopSolid.casketHalf.x) * 2, height: CGFloat(ChopSolid.casketHalf.y) * 2)
        case .blossom: CGSize(width: 19, height: 32)
        case .boulder: CGSize(width: 35, height: 30)
        }
    }

    /// 印面的轮廓。
    static func outline(_ form: ChopForm) -> CGPath {
        switch form {
        case .tile, .blossom, .plain, .beast, .casket:
            let s = size(form)
            return CGPath(roundedRect: CGRect(x: -s.width / 2, y: -s.height / 2, width: s.width, height: s.height), cornerWidth: 1.1, cornerHeight: 1.1, transform: nil)
        case .boulder, .round, .gourd:
            let path = CGMutablePath(), solid = solid(form)
            path.addLines(between: (0..<220).map {
                let a = Float($0) / 220 * 2 * .pi, r = solid.reach(a)
                return CGPoint(x: CGFloat(cos(a) * r), y: CGFloat(sin(a) * r))
            })
            path.closeSubpath()
            return path
        }
    }

    static func solid(_ form: ChopForm) -> ChopSolid {
        let size = size(form), half = SIMD2(Float(size.width), Float(size.height)) / 2
        let shape: ChopSolid.Form = switch form {
        case .plain: .plain
        case .tile: .tile
        case .round: .round
        case .gourd: .gourd
        case .beast: .beast
        case let .blossom(month): .blossom(month: month)
        case let .boulder(piece): .boulder(piece)
        case .casket: .casket
        }
        return ChopSolid(shape, half: half)
    }

    /// 沾得到印泥的部分，也就是没刻掉的部分。
    static func inked(_ form: ChopForm, _ face: ChopDesign.Face) -> CGPath {
        // 印面的边用久了会磕碰，印身还是直的。每一枚磕碰的地方不一样。
        let chips = 3 + ChopLump.seed(face.text), outer = worn(outline(form), by: 0.12, seed: chips), text = glyphs(form, face)
        guard face.isRed else { return outer.subtracting(text, using: .winding) }
        // 朱文：留一道边框，字和边框之间空开。
        let s = size(form), wall: CGFloat = 1.25
        if form == .gourd {
            // 腰是凹进去的，整个缩小的话边框会粗细不匀，所以沿着轮廓描。
            let band = outline(form).copy(strokingWithWidth: wall * 2, lineCap: .round, lineJoin: .round, miterLimit: 2)
            return outer.intersection(worn(band, by: 0.12, seed: chips), using: .winding).union(text, using: .winding)
        }
        var inset = CGAffineTransform(scaleX: 1 - 2 * wall / s.width, y: 1 - 2 * wall / s.height)
        let inner = outer.copy(using: &inset) ?? outer
        return outer.subtracting(inner, using: .winding).union(text, using: .winding)
    }

    /// 字的笔画。
    private static func glyphs(_ form: ChopForm, _ face: ChopDesign.Face) -> CGPath {
        let s = size(form)
        let margin: CGFloat = switch form {
        case .boulder: 6.6
        case .round: 4.4
        case .beast: 3.5
        default: face.isRed ? 3.1 : 2.9
        }
        let full: CGFloat = (face.isRed ? 1.25 : 2.05) * (form == .beast ? 1.15 : 1)
        let area = CGRect(x: -s.width / 2, y: -s.height / 2, width: s.width, height: s.height).insetBy(dx: margin, dy: margin)
        let text = Array(face.text), gap: CGFloat = face.isRed ? 1.9 : 1.5
        let n = CGFloat(text.count)
        var cells: [(character: Character, box: CGRect)] = []
        let shares = text.map { CGFloat(ChopGlyph.breadth($0)) }, whole = shares.reduce(0, +)
        var right = area.maxX
        for (i, character) in text.enumerated() {
            // 竖长的印从上往下读，方的从右往左读。
            let cell: CGRect
            if form == .gourd {
                // 上下两个圆里各一个字，下面的大一些。
                cell = i == 0 ? CGRect(x: -5.0, y: -14.2, width: 10, height: 10.2) : CGRect(x: -7.0, y: -0.6, width: 14, height: 13.4)
            } else if face.motif != nil {
                // 右边一个字占满，左边的字短一些，下面留给小图案。
                let gap: CGFloat = 1.3, w = (Self.motifArea.width - gap) / 2, x = i == 0 ? Self.motifArea.maxX - w : Self.motifArea.minX
                cell = CGRect(x: x, y: Self.motifArea.minY, width: w, height: Self.motifArea.height - (i == 0 ? 0 : ChopMotif.size.height + gap))
            } else if case .blossom = form {
                let h = (area.height - gap * (n - 1)) / n
                cell = CGRect(x: area.minX, y: area.minY + CGFloat(i) * (h + gap), width: area.width, height: h)
            } else {
                let w = (area.width - gap * (n - 1)) * shares[i] / whole
                cell = CGRect(x: right - w, y: area.minY, width: w, height: area.height)
                right -= w + gap
            }
            cells.append((character, cell))
        }
        // 笔画密的字整枚都刻细一点，不然挤成一团。
        let width = cells.map { cell in
            CGFloat(ChopGlyph.tightest(cell.character, in: SIMD2(Float(cell.box.width - full), Float(cell.box.height - full)))) * 0.6
        }.reduce(full, min)
        let line = CGMutablePath()
        for (character, cell) in cells {
            let inside = cell.insetBy(dx: width / 2, dy: width / 2)
            for stroke in ChopGlyph.strokes(character) ?? [] {
                add(stroke.map { CGPoint(x: inside.minX + CGFloat($0.x) * inside.width, y: inside.minY + CGFloat($0.y) * inside.height) }, corner: width * 0.55, to: line)
            }
        }
        var fat = line.copy(strokingWithWidth: width, lineCap: .square, lineJoin: .round, miterLimit: 2).normalized(using: .winding)
        if let motif = face.motif {
            let size = ChopMotif.size, area = Self.motifArea
            var place = CGAffineTransform(translationX: area.minX + size.width / 2, y: area.maxY - size.height / 2)
            if let drawn = motif.path.copy(using: &place) { fat = fat.union(drawn, using: .winding) }
        }
        return worn(fat, by: min(face.isRed ? 0.10 : 0.15, width * 0.09), seed: 11 + ChopLump.seed(face.text))
    }

    /// 随形章上刻字和图案的地方。
    private static let motifArea = CGRect(x: -11.3, y: -9.1, width: 22.6, height: 18.2)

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
    static func impression(_ form: ChopForm, _ face: ChopDesign.Face, pixels: Int = 1024) -> CGImage? {
        let s = size(form), side = max(s.width, s.height) * margin, scale = CGFloat(pixels) / side
        let path = inked(form, face)
        func place(_ context: CGContext) {
            context.translateBy(x: CGFloat(pixels) / 2, y: CGFloat(pixels) / 2)
            context.scaleBy(x: scale, y: scale)
            context.addPath(path)
        }
        // 印泥被挤到边上，边比中间浓。
        let rim = gray(width: pixels, height: pixels) { context in
            place(context)
            context.setStrokeColor(gray: 1, alpha: 1)
            context.setLineWidth(0.55)
            context.strokePath()
        }
        let unit = Float(side) / Float(pixels), seed = ChopLump.seed(face.text)
        return mask(width: pixels, height: pixels) { context in
            place(context)
            context.fillPath()
        } shade: { x, y in
            // 毫米。
            let p = SIMD3(Float(x), Float(y), 0) * unit
            let press = Noise.solidFractal(p * 0.16 + 5, octaves: 3, seed: 5 + seed), fiber = Noise.solidFractal(p * SIMD3(1.3, 2.4, 1), octaves: 3, seed: 9 + seed)
            let edge = Float(rim?[y * pixels + x] ?? 0) / 255
            // 压得轻的地方，纸的纤维会露出来。
            let bare = simd_smoothstep(0.16, 0.44, fiber * 0.85 + press * 0.55 - edge * 0.22)
            return min(0.80 + 0.17 * edge - 0.22 * press + 0.10 * fiber, 1) * (1 - 0.72 * bare)
        }
    }

    /// 印文图片的边长是印面长边的多少倍。
    static let margin: CGFloat = 1.08

    /// 落款：写在纸上的几行小字，竖着写，从右往左，头一行顶格。
    /// - Returns: 遮罩，和它在纸上有多大（米）。
    static func signature(_ columns: [String]) -> (image: CGImage, size: CGSize)? {
        guard let longest = columns.map(\.count).max(), longest > 0 else { return nil }
        // 纸是斜着看的，上下会压扁，所以字距放宽一点。
        let step = min(0.0205, 0.142 / CGFloat(longest)), glyph = step * 0.80, lane = glyph * 1.42, pixels: CGFloat = 9000
        let size = CGSize(width: lane * CGFloat(columns.count), height: step * CGFloat(longest))
        let font = signatureFont(size: glyph * pixels)
        let image = mask(width: Int(size.width * pixels), height: Int(size.height * pixels)) { context in
            UIGraphicsPushContext(context)
            for (i, column) in columns.enumerated() {
                let x = (size.width - (CGFloat(i) + 0.5) * lane) * pixels
                for (k, character) in column.enumerated() {
                    let text = NSAttributedString(string: String(character), attributes: [.font: font, .foregroundColor: UIColor.white])
                    let box = text.size()
                    text.draw(at: CGPoint(x: x - box.width / 2, y: (CGFloat(k) + 0.5) * step * pixels - box.height / 2))
                }
            }
            UIGraphicsPopContext()
        } shade: { x, y in 0.80 + 0.16 * Noise.fractal(SIMD2(Float(x), Float(y)) * 0.02, octaves: 3, seed: 7) }
        return image.map { ($0, size) }
    }

    private static func signatureFont(size: CGFloat) -> UIFont {
        if let font = UIFont(name: "HiraMinProN-W6", size: size) { return font }
        let base = UIFont.systemFont(ofSize: size, weight: .semibold)
        return base.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? base
    }

    /// 用白色画一张灰度图。坐标改成 y 向下，和毫米坐标、UIKit 一致。
    private static func gray(width: Int, height: Int, draw: (CGContext) -> Void) -> [UInt8]? {
        var gray = [UInt8](repeating: 0, count: width * height)
        let drawn = gray.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            context.setFillColor(gray: 1, alpha: 1)
            draw(context)
            return true
        }
        return drawn ? gray : nil
    }

    /// 画一张遮罩：先用白色画形状，再逐点乘上深浅。四个通道一样，当透明度用；不标成带透明度的图，不然深浅会被除掉。
    private static func mask(width: Int, height: Int, draw: (CGContext) -> Void, shade: (Int, Int) -> Float) -> CGImage? {
        guard let gray = gray(width: width, height: height, draw: draw) else { return nil }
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
