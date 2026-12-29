import IncenseGeometry
import RealityKit
import UIKit

/// 灰面上的一条香粉（或烧完的灰）：粉脊，加上脚下的细粉和贴地的暗影。没有后两样，粉就像一块硬片搁在灰上。
@MainActor
struct IncenseStrip {
    let entity = Entity()
    private let ridge: RidgeMesh, body: PartialMesh
    private let skirt: RidgeMesh?
    private var layers: [PartialMesh] = []

    /// - Parameters:
    ///   - skirts: 脚下铺的几层，从下往上。空的就只有粉脊。
    ///   - spread: 贴图不顺着粉脊铺，按俯视铺一整张：从正中到边有多远（米）。
    init(path: IncensePath, shape: RidgeMesh.Shape, step: Float, material: any Material, skirts: [any Material] = [], spread: Float? = nil) {
        ridge = RidgeMesh(path: path, shape: shape, step: step)
        body = PartialMesh(spread.map(ridge.spread) ?? ridge.surface, material: material)
        entity.addChild(body.entity)
        guard !skirts.isEmpty else { skirt = nil; return }
        let skirt = RidgeMesh(skirtAlong: path, reach: shape.width / 2 * 1.7, height: 0)
        self.skirt = skirt
        for (i, material) in skirts.enumerated() {
            let layer = PartialMesh(skirt.surface, material: material)
            layer.entity.name = "skirt"
            layer.entity.position.y = 0.00008 + Float(i) * 0.00006
            layers.append(layer)
            entity.addChild(layer.entity)
        }
    }

    /// 露出路径上的哪几段，都是 0...1。
    /// - Parameter under: 脚下那几层露出哪几段；不给就和粉脊一样。
    /// - Parameter overlaps: 两端往外多取一点，和相邻的一段接上时不留缝。
    func show(_ spans: [ClosedRange<Float>], under: [ClosedRange<Float>]? = nil, overlaps: Bool = false) {
        func ranges(_ mesh: RidgeMesh, _ spans: [ClosedRange<Float>], _ overlaps: Bool) -> [Range<Int>] {
            var found: [Range<Int>] = []
            for span in spans where span.upperBound > span.lowerBound {
                let a = mesh.indexOffset(at: span.lowerBound, rounding: overlaps ? .down : .toNearestOrEven)
                let b = mesh.indexOffset(at: span.upperBound, rounding: overlaps ? .up : .toNearestOrEven)
                if let last = found.last, last.upperBound == a { found[found.count - 1] = last.lowerBound..<b } else { found.append(a..<b) }
            }
            return found
        }
        body.show(ranges(ridge, spans, overlaps))
        guard let skirt else { return }
        // 半透明的，重叠了会多出一道印子，所以正好接上，不多取。
        let below = ranges(skirt, under ?? spans, false)
        for layer in layers { layer.show(below) }
    }
}
