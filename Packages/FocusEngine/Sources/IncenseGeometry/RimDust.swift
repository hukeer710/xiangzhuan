import simd

/// 溅在炉口内沿的浮灰：按角度分成小格，羽尘扫过的格子就干净了。
public struct RimDust: Sendable {
    public static let bins = 120
    /// 扫净这么多就算一圈；手画的圈接不上头，差的一小段顺手带过。
    public static let cleanEnough: Float = 0.88
    public private(set) var isClean = [Bool](repeating: false, count: RimDust.bins)

    public init() {}

    public var cleanFraction: Float { Float(isClean.count { $0 }) / Float(Self.bins) }

    public static func bin(_ angle: Float) -> Int {
        let turn = angle / (2 * .pi)
        return min(Int((turn - turn.rounded(.down)) * Float(bins)), bins - 1)
    }

    /// 收尾：剩下的一小段也扫净。
    public mutating func sweepRest() { isClean = .init(repeating: true, count: Self.bins) }

    /// 羽尘贴着炉口，从角度 `start` 扫过 `turn`（弧度，正负都行）。
    /// - Parameter reach: 羽尘有多宽，往两边各带到多少弧度。
    public mutating func sweep(from start: Float, turn: Float, reach: Float = 0.10) {
        let step: Float = 2 * .pi / Float(Self.bins) / 2
        var d = min(turn, 0) - reach
        while d <= max(turn, 0) + reach {
            isClean[Self.bin(start + d)] = true
            d += step
        }
    }
}
