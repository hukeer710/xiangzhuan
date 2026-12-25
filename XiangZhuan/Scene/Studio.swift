import CoreGraphics
import RealityKit
import UIKit

/// 夜里的书案：桌面、灯光和环境反射。
///
/// 主光是左后方的一盏暖灯，角度很低，香粉的起伏靠它的影子显出来；
/// 右边是一点窗外的冷光，只出现在环境反射里，勾出器物的另一侧。
@MainActor
enum Studio {
    /// 转盘面的高度，炉子站在上面。香灰表面是 0。
    static let plateY: Float = -0.082
    /// 桌面的高度。
    static let deskY: Float = -0.096

    static func build(assets: SceneAssets) -> Entity {
        let studio = Entity()

        var wood = assets.surface("wood", roughness: 1, tile: [5, 5])
        wood.specular = 0.22
        let desk = ModelEntity(mesh: .generatePlane(width: 3.6, depth: 3.6), materials: [wood])
        desk.position = [0.1, deskY, 0.13]
        studio.addChild(desk)

        // 转盘压在桌面上的暗影。灯光的影子照不出这种贴近处的暗。
        let contact = ModelEntity(
            mesh: .generatePlane(width: 0.50, depth: 0.50),
            materials: [assets.overlay("contact", tint: .black, opacity: 0.9)]
        )
        contact.position.y = deskY + 0.0006
        studio.addChild(contact)

        // 光池：离灯越远越暗，直到全黑，和屏幕外的黑接上。
        let vignette = ModelEntity(
            mesh: .generatePlane(width: 3.6, depth: 3.6),
            materials: [assets.overlay("vignette", tint: .black, opacity: 1)]
        )
        vignette.position = [0, deskY + 0.0003, 0.02]
        studio.addChild(vignette)

        let lamp = Entity()
        var light = SpotLightComponent(
            color: UIColor(red: 1, green: 0.86, blue: 0.69, alpha: 1),
            intensity: 7200, innerAngleInDegrees: 6, outerAngleInDegrees: 23, attenuationRadius: 4
        )
        light.attenuationFalloffExponent = 2
        lamp.components.set(light)
        var shadow = SpotLightComponent.Shadow()
        // 太小会在斜着受光的面上留一层细斜纹，香灰看着像布；太大影子会脱开。
        shadow.depthBias = 1.0
        lamp.components.set(shadow)
        lamp.look(at: [0.0, 0, 0.02], from: [-0.82, 0.62, -0.20], relativeTo: nil)
        studio.addChild(lamp)

        return studio
    }

    /// 给实体和它的子孙都接上环境光。
    static func receiveEnvironment(_ entity: Entity, from source: Entity) {
        entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: source))
        for child in entity.children { receiveEnvironment(child, from: source) }
    }

    /// 用代码画的环境全景图（高动态范围）：暗屋子、一盏暖灯、一扇冷窗、头顶一片柔光。
    static func environmentImage() -> CGImage {
        let w = 512, h = 256
        var pixels = [Float](repeating: 1, count: w * h * 4)
        /// 柔边的方形光源：方位角、仰角、半宽、半高（度）。
        func box(_ az: Float, _ el: Float, _ a0: Float, _ e0: Float, _ hw: Float, _ hh: Float, _ soft: Float) -> Float {
            var d = abs(az - a0)
            if d > 180 { d = 360 - d }
            let x = max(0, min(1, (hw + soft - d * cos(el * .pi / 180)) / soft))
            let y = max(0, min(1, (hh + soft - abs(el - e0)) / soft))
            return x * x * (3 - 2 * x) * y * y * (3 - 2 * y)
        }
        for y in 0..<h {
            let el = 90 - (Float(y) + 0.5) / Float(h) * 180
            for x in 0..<w {
                // 图的正中是相机看出去的方向（-z），向右是 +x。
                let az = (Float(x) + 0.5) / Float(w) * 360 - 180
                let up = max(el, 0) / 90
                var c = el > 0
                    ? SIMD3<Float>(0.050, 0.040, 0.034) + SIMD3<Float>(0.045, 0.040, 0.038) * up
                    : SIMD3<Float>(0.130, 0.080, 0.052)
                c += SIMD3(8.0, 6.3, 4.4) * box(az, el, -72, 38, 13, 11, 9)       // 暖灯
                c += SIMD3(0.75, 1.0, 1.45) * box(az, el, 100, 28, 20, 26, 6)     // 冷窗
                c += SIMD3(0.55, 0.46, 0.38) * box(az, el, 0, 82, 60, 16, 22)     // 顶上的柔光
                c += SIMD3(1.9, 1.62, 1.32) * box(az, el, 172, 26, 38, 20, 16)   // 身后的一面亮墙，照亮炉子正面
                let i = (y * w + x) * 4
                pixels[i] = c.x; pixels[i + 1] = c.y; pixels[i + 2] = c.z
            }
        }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue
            | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        let data = pixels.withUnsafeBytes { Data($0) }
        return CGImage(
            width: w, height: h, bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: w * 16,
            space: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, bitmapInfo: info,
            provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )!
    }
}

/// 镜头：不同阶段站在不同的位置看。
@MainActor
enum Shot: Equatable {
    /// 闲着：低一点，看得到炉身。
    case rest
    /// 打香篆：高一点，看得清灰面。
    case work
    /// 燃烧：介于两者之间，稍微靠近。
    case burn

    /// 从炉心看过去的仰角（度）和距离（米）。
    private var placement: (elevation: Float, distance: Float, drop: Float) {
        switch self {
        case .rest: (33, 0.66, 0.088)
        case .work: (58, 0.63, 0.060)
        case .burn: (46, 0.60, 0.050)
        }
    }

    /// 左右方向的视角（度）。竖屏时炉子的宽度决定构图。
    static let fieldOfView: Float = 25

    var transform: Transform {
        let p = placement
        let a = p.elevation * .pi / 180
        let eye = SIMD3<Float>(0, sin(a), cos(a)) * p.distance
        // 看向炉心的下方，炉子就落在画面偏上的位置，下面留给文字。
        let up = SIMD3<Float>(0, cos(a), -sin(a))
        let offset = -up * p.drop
        let camera = Entity()
        camera.look(at: offset, from: eye + offset, relativeTo: nil)
        return camera.transform
    }
}
