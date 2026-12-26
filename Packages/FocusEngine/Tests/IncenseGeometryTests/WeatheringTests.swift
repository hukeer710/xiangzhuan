import Testing
import simd
@testable import IncenseGeometry

@Suite("按形状做旧")
struct WeatheringTests {
    /// 直壁 → 口沿往里翻：一道凸棱；底下从平台折上来：一道凹。
    private let cup: [SIMD2<Float>] = [[0.13, 0], [0.10, 0.0], [0.10, 0.05], [0.08, 0.05]]
    private let flat = Raster(width: 2, height: 2, pixels: [UInt8](repeating: 128, count: 16))

    @Test func 棱和凹分得清() {
        let wear = ShapeWear(profile: cup)
        // 全长 0.10：0.03 处是凹，0.08 处是棱，中间是平的。
        func at(_ s: Float) -> Int { Int(s / wear.length * Float(wear.ridge.count - 1)) }
        #expect(abs(wear.length - 0.10) < 1e-5)
        #expect(wear.ridge[at(0.08)] > 0.9 && wear.hollow[at(0.08)] == 0)
        #expect(wear.hollow[at(0.03)] > 0.9 && wear.ridge[at(0.03)] == 0)
        #expect(wear.ridge[at(0.055)] == 0 && wear.hollow[at(0.055)] == 0)
    }

    @Test func 棱上磨出铜色() {
        let skin = SIMD3<Float>(0.1, 0.03, 0.01), bare = SIMD3<Float>(0.8, 0.6, 0.3)
        let maps = Weathering(.bronze(skin: skin, deep: skin, bare: bare, polish: 0), wear: ShapeWear(profile: cup))
            .bake(width: 8, height: 100, grain: flat)
        func red(_ v: Float) -> UInt8 { maps.color.pixels[Int((1 - v) * 100) * 8 * 4] }
        #expect(red(0.80) > red(0.55) + 60)
        #expect(red(0.30) < red(0.55))
        // 亮的地方也更光滑。
        #expect(maps.rough.pixels[20 * 8 * 4] < maps.rough.pixels[45 * 8 * 4])
    }

    @Test func 接缝只影响附近() {
        let body = SIMD3<Float>(repeating: 0.5)
        let joint = Weathering.Joint(angle: .pi, point: [0.10, 0.025], size: 0.008)
        let finish = Weathering.Finish.glaze(body: body, thin: body, pooled: body * 0.4)
        let maps = Weathering(finish, wear: ShapeWear(profile: cup), joints: [joint]).bake(width: 64, height: 100, grain: flat)
        let row = 45 * 64
        #expect(maps.color.pixels[(row + 32) * 4] + 30 < maps.color.pixels[row * 4])
        // 平的地方法线朝正前方。
        #expect(maps.normal.pixels[row * 4 + 2] > 250)
    }
}
