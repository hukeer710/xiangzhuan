import simd
import Testing
@testable import IncenseGeometry

@Suite("篆模图案")
struct SealPatternTests {
    @Test(arguments: SealPattern.allCases) func 一笔走完_不断不出边(_ pattern: SealPattern) {
        let path = pattern.path
        for (a, b) in zip(path.points, path.points.dropFirst()) { #expect(simd_distance(a, b) < 0.001) }
        // 粉线不能碰到外圈的立边。
        let farthest = path.points.map { simd_length($0) }.max()! + pattern.slotWidth / 2
        #expect(farthest < pattern.diameter / 2 - 0.0036)
        // 也不能缩在中间一小团。
        #expect(farthest > pattern.diameter / 2 * 0.80)
    }

    /// 两段不相邻的粉线靠得太近，火会串过去。
    @Test(arguments: SealPattern.allCases) func 粉线之间留着空(_ pattern: SealPattern) {
        let path = pattern.path, w = pattern.strokeWidth
        let count = Int(path.length / 0.001)
        let p = (0...count).map { path.point(at: Float($0) / Float(count)) }
        var crowded = 0
        // 隔开三个线宽以上才比：折角两边本来就挨着。
        let skip = Int(w * 3 / 0.001)
        for i in p.indices {
            for j in stride(from: i + skip, to: p.count, by: 1) where simd_distance(p[i], p[j]) < w * 1.12 {
                // 尖瓣的瓣尖是同一笔折回来，不算串火。
                if Float(j - i) * 0.001 > w * 6 { crowded += 1 }
            }
        }
        #expect(crowded == 0)
    }

    @Test func 语法() {
        let p = SealScript.points("M 1 0 O 0 1 L 0 0 S 1 1 2 0")
        #expect(simd_distance(p[0], [1, 0]) < 1e-5)
        #expect(p.contains { simd_distance($0, [cos(.pi / 4), sin(.pi / 4)]) < 0.03 })
        #expect(p.contains { simd_distance($0, [1, 1]) < 1e-4 })
        #expect(simd_distance(p.last!, [2, 0]) < 1e-4)
    }

    @Test func 磨圆不动两端() {
        let path = IncensePath(points: [[0, 0], [0.03, 0], [0.03, 0.03]]).softened(radius: 0.003)
        #expect(simd_distance(path.points.first!, [0, 0]) < 1e-6)
        #expect(simd_distance(path.points.last!, [0.03, 0.03]) < 1e-6)
        // 折角被削掉一点，但不会跑太远。
        let corner = path.points.map { simd_distance($0, [0.03, 0]) }.min()!
        #expect(corner > 0.0005 && corner < 0.004)
    }
}

@Suite("转盘")
struct TurntableTests {
    @Test func 手往右拨_近处的盘面跟着往右走() {
        var t = Turntable()
        t.grab()
        let from = SIMD2<Float>(0, 0.12), to = SIMD2<Float>(0.01, 0.12)
        let mark = t.toAsh(from)
        t.drag(from: from, to: to)
        t.step(1)
        #expect(simd_distance(t.toDesk(mark), to) < 0.002)
    }

    @Test func 松手后滑一会儿_沉的滑得更远() {
        func glide(_ g: Float) -> Float {
            var t = Turntable(glide: g)
            t.grab()
            for k in 0..<20 {
                t.drag(from: [Float(k) * 0.003, 0.12], to: [Float(k + 1) * 0.003, 0.12])
                t.step(1 / 60)
            }
            t.release()
            let start = t.angle
            for _ in 0..<1200 { t.step(1 / 60) }
            #expect(t.speed == 0)
            return t.angle - start
        }
        #expect(glide(0.8) > 0.3)
        #expect(glide(2) > glide(0.8) * 1.8)
    }

    @Test func 卡顿时也不会比手少转() {
        /// 手走同样的路，但隔 `gap` 帧才报一次位置。
        func turned(gap: Int) -> Float {
            var t = Turntable()
            t.grab()
            func hand(_ k: Int) -> SIMD2<Float> { [sin(Float(k) * 0.07) * 0.1, cos(Float(k) * 0.07) * 0.1] }
            for k in 1...48 {
                if k % gap == 0 { t.drag(from: hand(k - gap), to: hand(k)) }
                t.step(1 / 60)
            }
            for _ in 0..<12 { t.step(1 / 60) }
            return abs(t.angle)
        }
        #expect(abs(turned(gap: 8) - turned(gap: 1)) < 0.15)
    }

    @Test func 按住就停() {
        var t = Turntable()
        t.drive(speed: 5)
        t.step(0.1)
        t.grab()
        #expect(t.step(0.1) == 0)
    }

    @Test func 转回正面走近的一边() {
        var t = Turntable(glide: 2)
        t.drive(speed: 5.8)
        t.step(1)
        #expect(!t.isFacingFront)
        let before = t.angle
        t.faceFront()
        for _ in 0..<300 { t.step(1 / 60) }
        #expect(t.isFacingFront)
        #expect(abs(t.angle - before) < .pi)
    }

    @Test func 来回换算() {
        var t = Turntable()
        t.drive(speed: 2)
        t.step(0.5)
        let p = SIMD2<Float>(0.03, -0.05)
        #expect(simd_distance(t.toAsh(t.toDesk(p)), p) < 1e-6)
    }
}
