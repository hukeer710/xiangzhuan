import Metal
import RealityKit
import UIKit

/// 香静静烧着时的画法：桌子和炉子画好存成一张底图，每帧只画烟和火光，叠上去。
///
/// 整个场景画一次要 16 毫秒左右（iPhone 17 Pro Max），烧一炉香一直这样画，显卡一直在忙，手机会发热。
/// 其实只有烟和火光在动，底图等火线挪了位置再重画就行。
@MainActor
final class HazeLayer {
    private let renderer: RealityRenderer
    private let camera = PerspectiveCamera()
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState
    /// 底图和烟都画完了，才能叠。
    private let event: any MTLEvent
    private var count: UInt64 = 0
    private(set) var base: (any MTLTexture)?
    private var haze: (any MTLTexture)?
    /// 另一张底图，在后面画好了和前面那张对调。
    private var spare: (any MTLTexture)?
    /// 底图画到第几版。
    private var version = 0

    /// 烟是软的，用一半的分辨率画，看不出差别。
    private static let scale = 2

    init?(_ root: Entity, format: MTLPixelFormat) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let event = device.makeEvent(),
              let renderer = try? RealityRenderer(), let library = try? device.makeLibrary(source: Self.shader, options: nil) else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "cover")
        descriptor.fragmentFunction = library.makeFunction(name: "lay")
        descriptor.colorAttachments[0].pixelFormat = format
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        (self.queue, self.event, self.renderer, self.pipeline) = (queue, event, renderer, pipeline)
        renderer.entities.append(contentsOf: [root, camera])
        renderer.activeCamera = camera
        renderer.cameraSettings.colorBackground = .color(CGColor(red: 0, green: 0, blue: 0, alpha: 0))
        renderer.cameraSettings.antialiasing = .multisample4X
    }

    /// 大小变了要重做，底图也得重画。
    /// - Returns: 底图还能不能用。
    func fit(_ target: any MTLTexture) -> Bool {
        if let base, base.width == target.width, base.height == target.height { return true }
        func texture(_ scale: Int) -> (any MTLTexture)? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: target.pixelFormat, width: max(target.width / scale, 1), height: max(target.height / scale, 1), mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            return queue.device.makeTexture(descriptor: d)
        }
        (base, spare, haze) = (texture(1), texture(1), texture(Self.scale))
        version += 1
        return false
    }

    /// 不冒烟了，底图不用留着占内存。
    func release() {
        (base, spare, haze) = (nil, nil, nil)
        version += 1
    }

    /// 在后面画一张新的底图，画完时调用 `done`，从下一帧起就用它。
    func nextBase() -> (texture: any MTLTexture, done: @Sendable () -> Void)? {
        guard let spare else { return nil }
        version += 1
        let mine = version
        return (spare, { [weak self] in
            Task { @MainActor in
                // 期间又画了更新的，这张就不要了。
                guard let self, self.version == mine else { return }
                swap(&self.base, &self.spare)
            }
        })
    }

    /// 底图画完时发的信号，叠的时候等它。
    func baseSignal() -> RealityRenderer.MetalEventAction {
        count += 1
        version += 1
        return .signal(event, value: count)
    }

    /// 画烟，叠到底图上，显示出来。
    /// - Parameter time: 什么时候亮出来。按钟点亮，快一帧慢一帧都看不出来；不给就画完马上亮。
    func draw(_ dt: TimeInterval, through eye: PerspectiveCamera, on drawable: any CAMetalDrawable, at time: CFTimeInterval?, whenScheduled: @escaping @Sendable () -> Void) throws {
        guard let base, let haze else { whenScheduled(); return }
        camera.camera = eye.camera
        camera.transform = Transform(matrix: eye.transformMatrix(relativeTo: nil))
        let ready = count
        count += 1
        try renderer.updateAndRender(deltaTime: dt, cameraOutput: .init(.singleProjection(colorTexture: haze)), whenScheduled: { _ in whenScheduled() },
                                     actionsBeforeRender: ready > 0 ? [.wait(for: event, value: ready)] : [], actionsAfterRender: [.signal(event, value: count)])

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = queue.makeCommandBuffer() else { return }
        buffer.encodeWaitForEvent(event, value: count)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTextures([base, haze], range: 0..<2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        if let time { buffer.present(drawable, atTime: time) } else { buffer.present(drawable) }
        buffer.commit()
    }

    /// 贴图带 sRGB 标记，读出来是线性的，叠加的算法和场景里原来的一样。
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Corner { float4 position [[position]]; float2 uv; };
    vertex Corner cover(uint i [[vertex_id]]) {
        float2 p = float2((i << 1) & 2, i & 2);
        return { float4(p.x * 2 - 1, 1 - p.y * 2, 0, 1), p };
    }
    fragment float4 lay(Corner in [[stage_in]], texture2d<float> base [[texture(0)]], texture2d<float> haze [[texture(1)]]) {
        constexpr sampler soft(filter::linear, address::clamp_to_edge);
        float4 h = haze.sample(soft, in.uv);
        float3 b = base.read(uint2(in.position.xy)).rgb;
        return float4(h.rgb + b * (1 - h.a), 1);
    }
    """
}
