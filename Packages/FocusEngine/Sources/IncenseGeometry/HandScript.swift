import simd

/// 快速打篆时"手"怎么走：每一步给一条路线，参数 0...1 是走到哪儿了。
public enum HandScript {
    /// 拨灰：从外圈一圈圈绕进来，边走边左右拨。
    public static func stir(_ t: Float) -> SIMD2<Float> {
        let turns: Float = 5.6
        let angle = t.squareRoot() * turns * 2 * .pi
        let r = 0.090 * (1 - t).squareRoot() + 0.0035 * sin(t * 260)
        return SIMD2(cos(angle), sin(angle)) * max(r, 0)
    }

    /// 刮平：一行行来回推，再横过来推一遍。
    public static func scrape(_ t: Float, outline: MoldOutline) -> SIMD2<Float> {
        let half = outline.half
        let isSecond = t >= 0.5
        let u = isSecond ? (t - 0.5) * 2 : t * 2
        let along = isSecond ? half.y : half.x, over = isSecond ? half.x : half.y
        let rows = max((over * 2 / 0.017).rounded(.up), 2)
        let k = min(u * rows, rows - 0.0001)
        let row = k.rounded(.down)
        let f = (k - row) * 2 - 1
        let x = (Int(row) % 2 == 0 ? f : -f) * along
        let y = ((row + 0.5) / rows * 2 - 1) * over
        return isSecond ? SIMD2(y, x) : SIMD2(x, y)
    }
}
