import CoreGraphics
import IncenseGeometry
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

        var wood = assets.surface("wood", tint: assets.trial == nil ? .white : UIColor(red: 1, green: 0.90, blue: 0.76, alpha: 1), roughness: 1, tile: [5, 5])
        // 试验时反光是烘好的，另外盖一层，见 `BlenderTrial.gloss`。
        wood.specular = .init(floatLiteral: assets.trial == nil ? 0.22 : 0)
        let desk = ModelEntity(mesh: .generatePlane(width: 3.6, depth: 3.6), materials: [wood])
        desk.position = [0.1, deskY, 0.13]
        studio.addChild(desk)

        // 转盘压在桌面上的暗影。灯光的影子照不出这种贴近处的暗。
        let contact = ModelEntity(
            mesh: .generatePlane(width: 0.50, depth: 0.50),
            materials: [assets.overlay("contact", tint: .black, opacity: 0.9)]
        )
        contact.position.y = deskY + 0.0006
        if let trial = assets.trial {
            contact.model = ModelComponent(mesh: .generatePlane(width: BlenderTrial.patch, depth: BlenderTrial.patch), materials: [trial.shade])
        }
        studio.addChild(contact)

        // 光池：离灯越远越暗，直到全黑，和屏幕外的黑接上。
        let vignette = ModelEntity(
            mesh: .generatePlane(width: 3.6, depth: 3.6),
            materials: [assets.overlay("vignette", tint: .black, opacity: assets.trial == nil ? 1 : 0.65)]
        )
        vignette.position = [0, deskY + 0.0003, 0.02]
        studio.addChild(vignette)

        let lamp = Entity()
        var light = SpotLightComponent(
            color: UIColor(red: 1, green: 0.86, blue: 0.69, alpha: 1),
            intensity: assets.trial == nil ? 7200 : 10500, innerAngleInDegrees: 6, outerAngleInDegrees: assets.trial == nil ? 23 : 34, attenuationRadius: 4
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

    /// 屋子的环境全景图，见 `RoomLight`。
    static func environmentImage() -> CGImage {
        let w = 1024, h = 512
        let pixels = RoomLight.panorama(width: w, height: h)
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
    /// 燃烧：介于两者之间，稍微靠近。下面没有按钮，炉子放低一些，上面留给烟。
    case burn
    /// 烧完、熄灭：角度不变，炉子抬上去，下面让给文字和按钮。
    case done

    /// 从炉心看过去的仰角（度）和距离（米）。
    private var placement: (elevation: Float, distance: Float, drop: Float) {
        switch self {
        case .rest: (33, 0.66, 0.088)
        case .work: (58, 0.63, 0.060)
        case .burn: (46, 0.60, 0.034)
        case .done: (46, 0.60, 0.050)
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
