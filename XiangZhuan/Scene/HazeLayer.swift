import Metal
import MetalKit
import RealityKit
import UIKit

/// 香静静烧着时的画法：桌子和炉子画好存成一张底图，每帧只画烟和火光，叠上去。
///
/// 整个场景画一次要 16 毫秒左右（iPhone 17 Pro Max），烧一炉香一直这样画，显卡一直在忙，手机会发热。
/// 其实只有烟和火光在动，底图等火线挪了位置再重画就行。
@MainActor
final class HazeLayer {
    private let subject: Haze
    private let queue: any MTLCommandQueue
    private let cover: any MTLRenderPipelineState, smoke: any MTLRenderPipelineState, light: any MTLRenderPipelineState
    private let smokeImage: any MTLTexture, glowImage: any MTLTexture
    /// 底图画完了，才能叠。
    private let event: any MTLEvent
    private var count: UInt64 = 0
    private(set) var base: (any MTLTexture)?
    /// 另一张底图，在后面画好了和前面那张对调。
    private var spare: (any MTLTexture)?
    /// 底图画到第几版。
    private var version = 0
    /// 烟的形状每帧都变。画布最多三张同时用着，轮着写四份，就不会改到显卡正在读的。
    private let shapes: [any MTLBuffer]
    private var turn = 0

    private struct Look {
        var eye: simd_float4x4
        var color: SIMD4<Float>
    }

    init?(_ subject: Haze, format: MTLPixelFormat) {
        let size = subject.smoke.count * SmokeRibbon.capacity * 2 * MemoryLayout<Haze.Vertex>.stride
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let event = device.makeEvent(),
              let library = try? device.makeLibrary(source: Self.shader, options: nil),
              let smokeImage = Self.image("smoke", "png", device), let glowImage = Self.image("glow", "jpg", device) else { return nil }
        func pipeline(_ vertex: String, _ fragment: String, blends: Bool) -> (any MTLRenderPipelineState)? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            let target = d.colorAttachments[0]!
            target.pixelFormat = format
            target.isBlendingEnabled = blends
            target.sourceRGBBlendFactor = .one
            target.destinationRGBBlendFactor = .oneMinusSourceAlpha
            target.sourceAlphaBlendFactor = .zero
            target.destinationAlphaBlendFactor = .one
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let cover = pipeline("cover", "lay", blends: false), let smoke = pipeline("place", "veil", blends: true), let light = pipeline("place", "shine", blends: true) else { return nil }
        shapes = (0..<4).compactMap { _ in device.makeBuffer(length: size, options: .storageModeShared) }
        guard shapes.count == 4 else { return nil }
        (self.subject, self.queue, self.event) = (subject, queue, event)
        (self.cover, self.smoke, self.light, self.smokeImage, self.glowImage) = (cover, smoke, light, smokeImage, glowImage)
    }

    private static func image(_ name: String, _ ext: String, _ device: any MTLDevice) -> (any MTLTexture)? {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else { return nil }
        return try? MTKTextureLoader(device: device).newTexture(URL: url, options: [.SRGB: true, .generateMipmaps: true, .textureStorageMode: MTLStorageMode.private.rawValue])
    }

    /// 大小变了要重做，底图也得重画。
    /// - Returns: 底图还能不能用。
    func fit(_ target: any MTLTexture) -> Bool {
        if let base, base.width == target.width, base.height == target.height { return true }
        func texture() -> (any MTLTexture)? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: target.pixelFormat, width: target.width, height: target.height, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            return queue.device.makeTexture(descriptor: d)
        }
        (base, spare) = (texture(), texture())
        version += 1
        return false
    }

    /// 不冒烟了，底图不用留着占内存。
    func release() {
        (base, spare) = (nil, nil)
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

    /// 把底图铺上，再画烟和火光，显示出来。
    /// - Parameter time: 什么时候亮出来。按钟点亮，快一帧慢一帧都看不出来；不给就画完马上亮。
    func draw(through eye: PerspectiveCamera, on drawable: any CAMetalDrawable, at time: CFTimeInterval?) {
        guard let base, let buffer = queue.makeCommandBuffer() else { return }
        if count > 0 { buffer.encodeWaitForEvent(event, value: count) }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(cover)
        encoder.setFragmentTexture(base, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        let place = eye.transformMatrix(relativeTo: nil)
        var look = Look(eye: Self.projection(eye.camera, aspect: Float(base.width) / Float(base.height)) * place.inverse, color: .zero)
        let shape = shapes[turn]
        turn = (turn + 1) % shapes.count
        let points = shape.contents().bindMemory(to: Haze.Vertex.self, capacity: shape.length / MemoryLayout<Haze.Vertex>.stride)
        encoder.setRenderPipelineState(smoke)
        encoder.setVertexBuffer(shape, offset: 0, index: 0)
        encoder.setFragmentTexture(smokeImage, index: 0)
        for (i, ribbon) in subject.smoke.enumerated() {
            let start = i * SmokeRibbon.capacity * 2
            let count = ribbon.write(to: points + start, eye: SIMD3(place.columns.3.x, place.columns.3.y, place.columns.3.z))
            guard count > 0 else { continue }
            look.color = SIMD4(Self.smokeColor, ribbon.opacity)
            encoder.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: start, vertexCount: count)
        }
        encoder.setRenderPipelineState(light)
        encoder.setFragmentTexture(glowImage, index: 0)
        for (corners, color) in subject.lights(turn: simd_quatf(place)) {
            look.color = SIMD4(color, 0)
            encoder.setVertexBytes(corners, length: corners.count * MemoryLayout<Haze.Vertex>.stride, index: 0)
            encoder.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: corners.count)
        }
        encoder.endEncoding()
        if let time { buffer.present(drawable, atTime: time) } else { buffer.present(drawable) }
        buffer.commit()
    }

    /// 和 RealityKit 的镜头一样：横着的视角固定。
    private static func projection(_ camera: PerspectiveCameraComponent, aspect: Float) -> simd_float4x4 {
        let wide = 1 / tan(camera.fieldOfViewInDegrees * .pi / 360), near = camera.near
        return simd_float4x4([wide, 0, 0, 0], [0, wide * aspect, 0, 0], [0, 0, 0, -1], [0, 0, near, 0])
    }

    /// 烟的颜色，线性的。比着原来在场景里画出来的样子取。
    private static let smokeColor = SIMD3<Float>(0.219, 0.226, 0.252)

    /// 贴图带 sRGB 标记，读出来是线性的，叠加的算法和场景里原来的一样。
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Corner { float4 position [[position]]; float2 uv; };
    struct Point { packed_float3 position; packed_float2 uv; float width; };
    struct Look { float4x4 eye; float4 color; };
    struct Dot { float4 position [[position]]; float3 uv; float4 color [[flat]]; };
    constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_edge);

    vertex Corner cover(uint i [[vertex_id]]) {
        float2 p = float2((i << 1) & 2, i & 2);
        return { float4(p.x * 2 - 1, 1 - p.y * 2, 0, 1), p };
    }
    fragment float4 lay(Corner in [[stage_in]], texture2d<float> base [[texture(0)]]) {
        return float4(base.read(uint2(in.position.xy)).rgb, 1);
    }
    vertex Dot place(uint i [[vertex_id]], const device Point *points [[buffer(0)]], constant Look &look [[buffer(1)]]) {
        Point p = points[i];
        return { look.eye * float4(float3(p.position), 1), float3(p.uv.x * p.width, 1 - p.uv.y, p.width), look.color };
    }
    fragment float4 veil(Dot in [[stage_in]], texture2d<float> image [[texture(0)]]) {
        float a = image.sample(soft, float2(in.uv.x / in.uv.z, in.uv.y)).a * in.color.a;
        return float4(in.color.rgb * a, a);
    }
    fragment float4 shine(Dot in [[stage_in]], texture2d<float> image [[texture(0)]]) {
        return float4(image.sample(soft, in.uv.xy).rgb * in.color.rgb, 0);
    }
    """
}
