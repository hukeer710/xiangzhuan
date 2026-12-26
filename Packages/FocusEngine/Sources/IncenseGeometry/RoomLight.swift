import Dispatch
import simd

/// 屋子的环境全景图（高动态范围）：暗屋子、一盏纸灯、一扇冷窗、头顶一片柔光。
///
/// 铜和釉照出来的就是它，所以窗有窗棂、灯有轮廓：反光里有东西，才像照着一间真屋子。
/// 放在这个包里算，是因为调试版也开着优化，启动时不用等。
public enum RoomLight {
    /// 每个像素四个线性的 32 位浮点数（RGBA），第一行是正上方。图的正中是相机看出去的方向（-z），向右是 +x。
    public static func panorama(width w: Int, height h: Int) -> [Float] {
        var pixels = [Float](repeating: 1, count: w * h * 4)
        pixels.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let buffer = buffer
            DispatchQueue.concurrentPerform(iterations: h) { y in
                let el = 90 - (Float(y) + 0.5) / Float(h) * 180
                for x in 0..<w {
                    let c = color(az: (Float(x) + 0.5) / Float(w) * 360 - 180, el: el)
                    let i = (y * w + x) * 4
                    buffer[i] = c.x; buffer[i + 1] = c.y; buffer[i + 2] = c.z
                }
            }
        }
        return pixels
    }

    /// 一个方向上的亮度。方位角、仰角，度。
    static func color(az: Float, el: Float) -> SIMD3<Float> {
        let up = max(el, 0) / 90
        var c = el > 0
            ? SIMD3<Float>(0.050, 0.040, 0.034) + SIMD3<Float>(0.045, 0.040, 0.038) * up
            : SIMD3<Float>(0.130, 0.080, 0.052)
        // 纸灯：中间最亮，边上收得利落。
        c += SIMD3(5.6, 4.3, 2.9) * box(az, el, -72, 38, 12, 12, 3)
        c += SIMD3(9.0, 7.4, 5.4) * box(az, el, -72, 37, 3, 4, 9)
        // 冷窗：两扇三格，窗棂是暗的。
        for pane in 0..<6 {
            let across: Float = pane % 2 == 0 ? 89 : 111, height = 10 + Float(pane / 2) * 18
            c += SIMD3(0.95, 1.28, 1.85) * box(az, el, across, height, 8.5, 7.2, 1.6)
        }
        c += SIMD3(0.55, 0.46, 0.38) * box(az, el, 0, 82, 60, 16, 22)     // 顶上的柔光
        c += SIMD3(1.9, 1.62, 1.32) * box(az, el, 172, 26, 38, 20, 16)   // 身后的一面亮墙，照亮炉子正面
        // 墙根的柜子和门框，把亮墙切开。
        return c * ((1 - 0.75 * box(az, el, 150, 8, 9, 14, 2)) * (1 - 0.6 * box(az, el, -170, 30, 1.5, 30, 1)))
    }

    /// 柔边的方形光源：方位角、仰角、半宽、半高（度）。
    private static func box(_ az: Float, _ el: Float, _ a0: Float, _ e0: Float, _ hw: Float, _ hh: Float, _ soft: Float) -> Float {
        let y = max(0, min(1, (hh + soft - abs(el - e0)) / soft))
        guard y > 0 else { return 0 }
        var d = abs(az - a0)
        if d > 180 { d = 360 - d }
        let x = max(0, min(1, (hw + soft - d * cos(el * .pi / 180)) / soft))
        return x * x * (3 - 2 * x) * y * y * (3 - 2 * y)
    }
}
