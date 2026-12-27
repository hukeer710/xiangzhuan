import FocusEngine
import RealityKit
import UIKit

/// 给再次得到的印章拍照片：每次用的石头都不同，没法提前拍好。
///
/// 场景和镜头跟 `Tools/shoot_chops.sh` 拍的一样，放在一起看不出差别。拍过的存在缓存里，系统清掉了就再拍一次。
@MainActor
final class ChopPhotographer {
    static let shared = ChopPhotographer()

    private let ready = NSCache<NSString, UIImage>()
    /// 一枚一枚地拍，不抢画面。
    private var last: Task<UIImage?, Never>?
    private var working: [String: Task<UIImage?, Never>] = [:]

    /// 石头的花纹或者场景改了，把数字加一，旧照片就不用了。
    private static let folder = URL.cachesDirectory.appending(path: "ChopPhotos-1")
    private static let side = 512

    func photo(of earned: EarnedChop, scene: IncenseScene) async -> UIImage? {
        let id = earned.id
        if let image = ready.object(forKey: id as NSString) { return image }
        if let task = working[id] { return await task.value }
        let before = last
        let task = Task { () -> UIImage? in
            let file = Self.folder.appending(path: id.replacing("/", with: "_") + ".jpg")
            if let image = UIImage(contentsOfFile: file.path) { return image }
            _ = await before?.value
            guard let image = await Self.shoot(earned, assets: await scene.loadAssets()) else { return nil }
            try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try? image.jpegData(compressionQuality: 0.84)?.write(to: file, options: .atomic)
            return image
        }
        (last, working[id]) = (task, task)
        let image = await task.value
        working[id] = nil
        if let image { ready.setObject(image, forKey: id as NSString) }
        return image
    }

    private static func shoot(_ earned: EarnedChop, assets: SceneAssets) async -> UIImage? {
        guard var exhibit = ChopExhibit(earned, isFirst: false) else { return nil }
        // 别的照片上都没有落款。
        exhibit.note = []
        let stage = ChopStage(isPhoto: true)
        stage.setUp(assets)
        await stage.arrange(exhibit)
        stage.resized(aspect: 1)

        // 先拍大一倍，缩小以后更细。
        let wide = side * 2
        let paper = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: wide, height: wide, mipmapped: false)
        paper.usage = [.renderTarget, .shaderRead]
        paper.storageMode = .shared
        guard let renderer = try? RealityRenderer(), let film = MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: paper),
              let output = try? RealityRenderer.CameraOutput(.singleProjection(colorTexture: film)) else { return nil }
        renderer.entities.append(contentsOf: [stage.root, stage.camera])
        renderer.activeCamera = stage.camera
        renderer.cameraSettings.antialiasing = .multisample4X
        // 新模型的贴图要晚几帧才到显卡上。
        for _ in 0..<8 {
            let isDone = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
                do {
                    try renderer.updateAndRender(deltaTime: 1.0 / 30, cameraOutput: output, onComplete: { _ in done.resume(returning: true) })
                } catch {
                    done.resume(returning: false)
                }
            }
            guard isDone else { return nil }
        }

        var pixels = [UInt8](repeating: 0, count: wide * wide * 4)
        film.getBytes(&pixels, bytesPerRow: wide * 4, from: MTLRegionMake2D(0, 0, wide, wide), mipmapLevel: 0)
        guard let data = CGDataProvider(data: Data(pixels) as CFData), let space = CGColorSpace(name: CGColorSpace.displayP3),
              let whole = CGImage(width: wide, height: wide, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: wide * 4, space: space,
                                  bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)],
                                  provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque, format.preferredRange) = (1, true, .standard)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            UIImage(cgImage: whole).draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
    }
}
