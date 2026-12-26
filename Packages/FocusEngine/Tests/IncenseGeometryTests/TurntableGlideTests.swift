import IncenseGeometry
import Testing

/// 画面靠 `isGliding` 决定能不能停下来不画，所以它不能一直是 true。
struct TurntableGlideTests {
    @Test func 松手后滑一会儿就停() {
        var table = Turntable()
        #expect(!table.isGliding)
        table.grab()
        for _ in 0..<10 {
            table.drag(from: [0.1, 0], to: [0.1, 0.01])
            table.step(1 / 60)
        }
        #expect(!table.isGliding)
        table.release()
        #expect(table.isGliding)
        for _ in 0..<600 { table.step(1 / 60) }
        #expect(!table.isGliding)
    }

    @Test func 转回正面后停() {
        var table = Turntable()
        table.drive(speed: 3)
        for _ in 0..<20 { table.step(1 / 60) }
        table.faceFront()
        #expect(table.isGliding)
        for _ in 0..<600 { table.step(1 / 30) }
        #expect(!table.isGliding)
        #expect(table.isFacingFront)
    }
}
