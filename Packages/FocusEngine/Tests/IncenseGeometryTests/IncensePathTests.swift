import Testing
import simd
@testable import IncenseGeometry

private func near(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ eps: Float = 1e-5) -> Bool {
    simd_distance(a, b) < eps
}

@Suite("香篆路径")
struct IncensePathTests {
    /// 一条 L 形路径：先向右 3，再向上 1，总长 4。
    let path = IncensePath(points: [[0, 0], [3, 0], [3, 1]])

    @Test func 总长度() {
        #expect(path.length == 4)
    }

    @Test func 进度对应的点() {
        #expect(near(path.point(at: 0), [0, 0]))
        #expect(near(path.point(at: 0.5), [2, 0]))
        #expect(near(path.point(at: 0.875), [3, 0.5]))
        #expect(near(path.point(at: 1), [3, 1]))
    }

    @Test func 超出范围的进度被截断() {
        #expect(near(path.point(at: -1), [0, 0]))
        #expect(near(path.point(at: 2), [3, 1]))
    }

    @Test func 已烧部分和未烧部分正好拼成整条路径() {
        let burnt = path.polyline(from: 0, to: 0.875)
        let unburnt = path.polyline(from: 0.875, to: 1)
        #expect(burnt.count == 3)
        #expect(near(burnt[0], [0, 0]) && near(burnt[1], [3, 0]) && near(burnt[2], [3, 0.5]))
        #expect(unburnt.count == 2)
        #expect(near(unburnt[0], [3, 0.5]) && near(unburnt[1], [3, 1]))
    }

    @Test func 空区间返回空() {
        #expect(path.polyline(from: 0, to: 0).isEmpty)
        #expect(path.polyline(from: 1, to: 1).isEmpty)
    }
}

@Suite("路径平移")
struct OffsetTests {
    @Test func L形路径向左平移() {
        // 先向右再向上：左侧是 +y 方向，拐角是外角。
        let path = IncensePath(points: [[0, 0], [3, 0], [3, 1]])
        let left = path.offset(by: 0.5)
        #expect(near(left[0], [0, 0.5]))
        #expect(near(left[1], [2.5, 0.5]))
        #expect(near(left[2], [2.5, 1]))
    }
}
