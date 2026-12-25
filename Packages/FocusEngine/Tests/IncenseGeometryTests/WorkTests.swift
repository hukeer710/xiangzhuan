import simd
import Testing
@testable import IncenseGeometry

/// 灰和粉的变化。手的路线用快速打篆那一套，也就同时检查了自动播放能不能把每一步做完。
@Suite("灰与粉")
struct WorkTests {
    private static let blades: [AshBed.Blade] = [.disc(radius: 0.019), .disc(radius: 0.029), .fan(inner: 0.010, outer: 0.086, halfAngle: 0.27)]

    private func walk(_ steps: Int, _ route: (Float) -> SIMD2<Float>, _ each: (SIMD2<Float>, SIMD2<Float>) -> Void) {
        for k in 1...steps { each(route(Float(k - 1) / Float(steps)), route(Float(k) / Float(steps))) }
    }

    /// 转盘带着炉子转 `turns` 圈，手从炉心往外送。返回最后手在哪儿。
    private func press(_ ash: inout AshBed, _ blade: AshBed.Blade, turns: Float) {
        var hand = PressingHand()
        let step: Float = 0.05
        var angle: Float = 0
        while angle < turns * 2 * .pi {
            hand.turn(step, blade: blade, ash: &ash, angle: angle)
            angle += step
        }
    }

    @Test func 香箸只拨动碰到的地方() {
        var ash = AshBed(isPressed: true)
        let before = ash.heights
        ash.stir(from: [0.02, 0], to: [0.05, 0])
        for y in 0..<ash.grid.size {
            for x in 0..<ash.grid.size {
                let p = ash.grid.position(x, y), i = ash.grid.index(x, y)
                if p.x < 0 || abs(p.y) > 0.02 { #expect(ash.heights[i] == before[i]) }
            }
        }
        #expect(ash.stirredFraction > 0.01 && ash.stirredFraction < 0.06)
        #expect(ash.pressedFraction < 1)
    }

    @Test func 拨过的灰两边高中间低() throws {
        var ash = AshBed(isPressed: true)
        ash.stir(from: [-0.03, 0], to: [0.03, 0])
        func mean(_ z: Float) throws -> Float {
            var sum: Float = 0
            for k in 0..<20 { sum += ash.heights[try #require(ash.grid.nearest([-0.01 + Float(k) * 0.001, z]))] }
            return sum / 20
        }
        let groove = try mean(AshBed.chopstickTips[0].y), bank = try mean(0.0065)
        #expect(bank > groove + 0.001)
    }

    @Test func 照路线拨一遍_灰面基本都松了() {
        var ash = AshBed(isPressed: false)
        walk(400, HandScript.stir) { ash.stir(from: $0, to: $1) }
        #expect(ash.stirredFraction > AshBed.looseEnough)
        #expect(ash.heights.allSatisfy { $0 <= AshBed.highest + 0.001 })
    }

    @Test func 灰押只压平它底下的灰() {
        var fan = AshBed(isPressed: false)
        for _ in 0..<40 { fan.press(.fan(inner: 0.010, outer: 0.086, halfAngle: 0.27), angle: 0, reach: 0, force: 0.22) }
        let wedge: Float = 0.27 * (0.086 * 0.086 - 0.010 * 0.010) / (.pi * 0.097 * 0.097)
        #expect(abs(fan.pressedFraction - wedge) < 0.03)

        var disc = AshBed(isPressed: false)
        for _ in 0..<40 { disc.press(.disc(radius: 0.019), angle: 1, reach: 0.04, force: 0.22) }
        #expect(abs(disc.pressedFraction - 0.019 * 0.019 / (0.097 * 0.097)) < 0.01)
    }

    @Test(arguments: 0..<3) func 转着炉子压_灰面就平了(_ k: Int) {
        let blade = Self.blades[k]
        var ash = AshBed(isPressed: false)
        walk(400, HandScript.stir) { ash.stir(from: $0, to: $1) }
        press(&ash, blade, turns: blade.turns)
        #expect(ash.pressedFraction > AshBed.flatEnough)
        for _ in 0..<40 where !ash.isFlat { ash.pressRest(force: 0.3) }
        #expect(ash.isFlat)
        #expect(ash.heights.allSatisfy { $0 == AshBed.pressedLevel })
    }

    @Test func 炉心先平_再往外赶() {
        var ash = AshBed(isPressed: false)
        #expect(ash.nearestLooseRing()! < 0.006)
        press(&ash, .disc(radius: 0.019), turns: 1.6)
        #expect(ash.nearestLooseRing()! > 0.015)
        #expect(ash.pressedFraction < 0.5)
    }

    @Test func 好的灰押省圈数() {
        #expect(Self.blades[2].turns < Self.blades[1].turns)
        #expect(Self.blades[1].turns < Self.blades[0].turns)
    }

    @Test func 箸张得开_一趟拨得多() {
        var narrow = AshBed(isPressed: false), wide = narrow
        narrow.stir(from: [-0.05, 0], to: [0.05, 0.03])
        wide.stir(from: [-0.05, 0], to: [0.05, 0.03], spread: 1.8)
        #expect(wide.stirredFraction > narrow.stirredFraction * 1.1)
    }

    @Test func 压平的灰还能再拨松() {
        var ash = AshBed(isPressed: true)
        #expect(ash.isFlat)
        ash.stir(from: [0, 0], to: [0.02, 0.02])
        #expect(!ash.isFlat)
    }

    @Test func 转一圈炉沿就净了() {
        var rim = RimDust()
        for k in 0..<60 { rim.sweep(from: Float(k) * 0.105, turn: 0.105) }
        #expect(rim.cleanFraction == 1)
    }

    @Test(arguments: SealPattern.allCases, [0.0052, 0.0064, 0.0080] as [Float]) func 顺着纹路撒粉再刮平(_ pattern: SealPattern, _ radius: Float) {
        let path = pattern.path, outline = pattern.outline
        var powder = PowderBed(path: path, slotWidth: pattern.slotWidth, outline: outline, thickness: 0.0032)
        #expect(powder.coveredFraction == 0)
        walk(500, { path.point(at: $0) }) { powder.pour(from: $0, to: $1, radius: radius) }
        #expect(powder.coveredFraction > PowderBed.coveredEnough)

        powder.beginLeveling()
        #expect(powder.clearedFraction == 0)
        walk(900, { HandScript.scrape($0, outline: outline) }) { powder.scrape(from: $0, to: $1, halfWidth: 0.012) }
        #expect(powder.clearedFraction > PowderBed.clearedEnough)
        #expect(powder.filledFraction > 0.9)

        for _ in 0..<60 where !powder.levelRest(force: 0.3) {}
        #expect(powder.filledFraction > 0.97)
        #expect(powder.clearedFraction > 0.99)
    }

    @Test func 圈没接上头也算扫净() {
        var rim = RimDust()
        rim.sweep(from: 0.4, turn: -2 * .pi * 0.88, reach: 0.05)
        #expect(rim.cleanFraction < 1)
        #expect(rim.cleanFraction >= RimDust.cleanEnough)
        rim.sweepRest()
        #expect(rim.cleanFraction == 1)
    }

    @Test(arguments: SealPattern.allCases, [0.0056, 0.0070, 0.0080] as [Float]) func 来回撒也堆不高(_ pattern: SealPattern, _ radius: Float) {
        let path = pattern.path
        var powder = PowderBed(path: path, slotWidth: pattern.slotWidth, outline: pattern.outline, thickness: 0.0032)
        walk(500, { path.point(at: $0) }) { powder.pour(from: $0, to: $1, radius: radius) }
        #expect(powder.peak < 0.0014)
        for _ in 0..<3 { walk(500, { path.point(at: $0) }) { powder.pour(from: $0, to: $1, radius: radius) } }
        // 停在一处不动，一直往下撒。
        for _ in 0..<400 { powder.pour(from: path.point(at: 0.5), to: path.point(at: 0.5), amount: 0.0004, radius: radius) }
        #expect(powder.peak < 0.0020)
        powder.beginLeveling()
        var worst: Float = 0
        walk(900, { HandScript.scrape($0, outline: pattern.outline) }) { powder.scrape(from: $0, to: $1, halfWidth: 0.012); worst = max(worst, powder.peak) }
        #expect(worst < 0.0024)
    }

    @Test func 手慢撒得厚_手快撒得薄() {
        /// 以每秒 `speed` 米走完整个纹路，返回 (撒到多少, 填了多满)。
        func fill(_ speed: Float) -> (covered: Float, filled: Float) {
            let pattern = SealPattern.lian, path = pattern.path
            var powder = PowderBed(path: path, slotWidth: pattern.slotWidth, outline: pattern.outline, thickness: 0.0032)
            let frames = Int(path.length / speed * 60)
            walk(frames, { path.point(at: $0) }) { powder.pour(from: $0, to: $1, amount: PowderBed.flow / 60, radius: 0.0070) }
            return (powder.coveredFraction, powder.filledFraction)
        }
        let slow = fill(0.05), usual = fill(0.10), fast = fill(0.25)
        #expect(slow.filled > usual.filled && usual.filled > fast.filled)
        #expect(slow.covered > PowderBed.coveredEnough)
        #expect(fast.covered < 0.5)
    }

    @Test func 粉撒偏一点也会滑进槽里() {
        let pattern = SealPattern.lian, path = pattern.path
        var powder = PowderBed(path: path, slotWidth: pattern.slotWidth, outline: pattern.outline, thickness: 0.0032)
        walk(500, { path.point(at: $0) + [0.002, 0.0015] }) { powder.pour(from: $0, to: $1) }
        #expect(powder.coveredFraction > PowderBed.coveredEnough)
    }

    @Test func 香粉只落在撒过的地方() {
        let pattern = SealPattern.fu, path = pattern.path
        var powder = PowderBed(path: path, slotWidth: pattern.slotWidth, outline: pattern.outline, thickness: 0.0032)
        walk(20, { path.point(at: $0 * 0.04) }) { powder.pour(from: $0, to: $1) }
        #expect(powder.coveredFraction > 0.02 && powder.coveredFraction < 0.09)
    }
}
