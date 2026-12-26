import Testing
import simd
@testable import IncenseGeometry

@Suite("屋子的光")
struct RoomLightTests {
    @Test func 灯是暖的窗是冷的() {
        let lamp = RoomLight.color(az: -72, el: 38), window = RoomLight.color(az: 89, el: 28)
        #expect(lamp.x > 5 && lamp.x > lamp.z)
        #expect(window.z > window.x)
        // 两扇窗之间的窗棂是暗的。
        #expect(RoomLight.color(az: 100, el: 10).z < window.z * 0.5)
    }

    @Test func 左右两边接得上() {
        let w = 256, h = 128, p = RoomLight.panorama(width: w, height: h)
        #expect(p.count == w * h * 4)
        #expect(p.allSatisfy { $0.isFinite && $0 >= 0 })
        for y in 0..<h { #expect(abs(p[y * w * 4] - p[(y * w + w - 1) * 4]) < 0.2) }
    }
}
