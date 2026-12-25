import IncenseGeometry
import SwiftUI

/// 篆模的正面：一块圆铜板，镂着香篆的走线。直接用真的走线画，不是另外画的图标。
struct SealFace: View {
    var pattern: SealPattern
    var size: CGFloat

    var body: some View {
        let slot = CGFloat(pattern.slotWidth / pattern.diameter) * size
        ZStack {
            Circle().fill(LinearGradient(colors: metal, startPoint: .topLeading, endPoint: .bottomTrailing))
            SealLine(pattern: pattern)
                .stroke(Color(red: 0.16, green: 0.10, blue: 0.07), style: .init(lineWidth: slot, lineCap: .round, lineJoin: .round))
            Circle().strokeBorder(.white.opacity(0.28), lineWidth: max(size * 0.02, 0.8))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var metal: [Color] {
        pattern.isAdvanced
            ? [Color(red: 0.82, green: 0.80, blue: 0.75), Color(red: 0.50, green: 0.48, blue: 0.45)]
            : [Color(red: 0.88, green: 0.71, blue: 0.44), Color(red: 0.56, green: 0.40, blue: 0.21)]
    }
}

/// 香篆的走线，铺满整块模具大小的方框。
struct SealLine: Shape {
    var pattern: SealPattern

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / CGFloat(pattern.diameter)
        var result = Path()
        // 走线点很密，小图上隔几个取一个就够了。
        let points = pattern.path.points
        let picked = stride(from: 0, to: points.count, by: 3).map { points[$0] } + [points[points.count - 1]]
        result.addLines(picked.map { CGPoint(x: rect.midX + CGFloat($0.x) * scale, y: rect.midY + CGFloat($0.y) * scale) })
        return result
    }
}

extension SealPattern {
    /// 真实尺寸，比如 "6.5 厘米"。
    var sizeText: String {
        let mm = realMillimeters
        return mm % 10 == 0 ? "\(mm / 10) 厘米" : "\(mm / 10).\(mm % 10) 厘米"
    }
}
