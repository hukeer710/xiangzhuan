#if DEBUG
import Foundation
import IncenseGeometry
import RealityKit
import UIKit

/// 把场景里现在的模型原样写成一个 JSON，给 Blender 用：形状、贴图坐标和 App 里完全一样，两边的画面才能一处处地比。
///
/// 例：`-scenePreview "censer.bo burn=0.4" -sceneDump /tmp/bo.json`，读的那一头在 `Tools/blender/scene.py`。
@MainActor
enum SceneDump {
    private struct Part: Encodable {
        var path: String, id: String
        /// 小端的 32 位浮点数和整数。
        var positions: Data, normals: Data, uvs: Data, indices: Data
        var tint: [Double], metallic: Float, roughness: Float, clearcoat: Float, clearcoatRoughness: Float
        var tile: [Float]
        /// 贴图的名字；现算的贴图没有名字。
        var texture: String?
        var kind: String
    }

    static func writeIfAsked(_ root: Entity, assets: SceneAssets) {
        guard let path = UserDefaults.standard.string(forKey: "sceneDump") else { return }
        var parts: [Part] = []
        collect(root, "", assets, &parts)
        do {
            try JSONEncoder().encode(parts).write(to: URL(fileURLWithPath: path))
            print("sceneDump：\(parts.count) 块")
        } catch { print("sceneDump 写不出来：\(error)") }
    }

    /// 工具、转盘、篆模一件一个文件，写进 `-kitDump` 指的目录，给 `Tools/blender/kit.py` 用。
    static func writeKitIfAsked(_ assets: SceneAssets) async {
        guard let folder = UserDefaults.standard.string(forKey: "kitDump") else { return }
        func write(_ name: String, _ entity: Entity) {
            var parts: [Part] = []
            collect(entity, "", assets, &parts)
            try? JSONEncoder().encode(parts).write(to: URL(fileURLWithPath: folder).appending(path: "\(name).json"))
        }
        for s in ChopsticksStyle.allCases { write("chopsticks_\(s.rawValue)", ToolKit.chopsticks(s, assets: assets)) }
        for s in TamperStyle.allCases { write("tamper_\(s.rawValue)", TamperModel.make(s, assets: assets)) }
        write("tamper_stand", TamperModel.stand(assets: assets))
        for s in FeatherStyle.allCases { write("feather_\(s.rawValue)", ToolKit.feather(s, assets: assets)) }
        for s in ShovelStyle.allCases { write("shovel_\(s.rawValue)", ToolKit.shovel(s, assets: assets)) }
        for s in SpoonStyle.allCases {
            let made = ToolKit.spoon(s, assets: assets)
            made.heap.isEnabled = false
            write("spoon_\(s.rawValue)", made.tool)
        }
        for s in TurntableStyle.allCases {
            let made = TurntableModel.make(s, assets: assets), both = Entity()
            (made.plate.name, made.base.name) = ("plate", "base")
            both.addChild(made.plate)
            both.addChild(made.base)
            write("turntable_\(s.rawValue)", both)
        }
        for s in SealPattern.allCases {
            await MoldModel.prepare(s)
            let made = MoldModel.make(s, assets: assets)
            made.grip.name = "grip"
            write("mold_\(s.rawValue)", made.mold)
        }
        print("kitDump：写好了")
    }

    private static func collect(_ entity: Entity, _ path: String, _ assets: SceneAssets, _ parts: inout [Part]) {
        // 粉脊脚下那几层是给 App 补的假影子，Blender 里自己会算。
        // 荷叶上的雨珠是透明的，烘不了，App 自己画。
        guard entity.isEnabled, entity.name != "skirt", entity.name != "drops" else { return }
        if let model = entity.components[ModelComponent.self] {
            let world = entity.transformMatrix(relativeTo: nil)
            func flat(_ v: [SIMD3<Float>], _ m: simd_float4x4, _ w: Float) -> Data {
                var out: [Float] = []
                for p in v { let q = m * SIMD4(p, w); out += [q.x, q.y, q.z] }
                return out.withUnsafeBytes { Data($0) }
            }
            if let mesh = model.mesh.lowLevelMesh {
                if let part = part(mesh, path, world, flat, model.materials.first, assets) { parts.append(part) }
            } else {
                for instance in model.mesh.contents.instances {
                    guard let mesh = model.mesh.contents.models[instance.model] else { continue }
                    let m = world * instance.transform
                    for part in mesh.parts {
                        guard let triangles = part.triangleIndices else { continue }
                        let uvs = (part.textureCoordinates?.elements ?? []).flatMap { [$0.x, $0.y] }
                        let material = model.materials.indices.contains(part.materialIndex) ? model.materials[part.materialIndex] : model.materials.first
                        parts.append(describe(material, path, part.id, assets, positions: flat(part.positions.elements, m, 1), normals: flat(part.normals?.elements ?? [], m, 0),
                                              uvs: uvs.withUnsafeBytes { Data($0) }, indices: triangles.elements.withUnsafeBytes { Data($0) }))
                    }
                }
            }
        }
        for (i, child) in entity.children.enumerated() { collect(child, "\(path)/\(child.name.isEmpty ? "\(i)" : child.name)", assets, &parts) }
    }

    /// 直接写在显存里的网格：香粉、松灰。前 24 个字节是位置和法线，贴图坐标的位置看它自己的说明。只取现在露出来的那几段。
    private static func part(
        _ mesh: LowLevelMesh, _ path: String, _ m: simd_float4x4, _ flat: ([SIMD3<Float>], simd_float4x4, Float) -> Data, _ material: (any Material)?, _ assets: SceneAssets
    ) -> Part? {
        let layout = mesh.descriptor.vertexLayouts[0], attributes = mesh.descriptor.vertexAttributes
        func offset(_ semantic: LowLevelMesh.VertexSemantic) -> Int? { attributes.first { $0.semantic == semantic }?.offset }
        guard let at = offset(.position), let normal = offset(.normal) else { return nil }
        var positions: [SIMD3<Float>] = [], normals = positions, uvs: [Float] = [], indices: [UInt32] = []
        mesh.withUnsafeBytes(bufferIndex: 0) { raw in
            for i in 0..<mesh.descriptor.vertexCapacity {
                func f(_ o: Int) -> Float { raw.loadUnaligned(fromByteOffset: i * layout.bufferStride + o, as: Float.self) }
                positions.append([f(at), f(at + 4), f(at + 8)])
                normals.append([f(normal), f(normal + 4), f(normal + 8)])
                if let uv = offset(.uv0) { uvs += [f(uv), 1 - f(uv + 4)] }
            }
        }
        mesh.withUnsafeIndices { raw in
            for part in mesh.parts {
                for k in 0..<part.indexCount { indices.append(raw.loadUnaligned(fromByteOffset: part.indexOffset + k * 4, as: UInt32.self)) }
            }
        }
        guard !indices.isEmpty else { return nil }
        return describe(material, path, "low", assets, positions: flat(positions, m, 1), normals: flat(normals, m, 0),
                        uvs: uvs.withUnsafeBytes { Data($0) }, indices: indices.withUnsafeBytes { Data($0) })
    }

    private static func describe(_ material: (any Material)?, _ path: String, _ id: String, _ assets: SceneAssets, positions: Data, normals: Data, uvs: Data, indices: Data) -> Part {
        var out = Part(
            path: path, id: id, positions: positions, normals: normals, uvs: uvs, indices: indices,
            tint: [1, 1, 1], metallic: 0, roughness: 1, clearcoat: 0, clearcoatRoughness: 0, tile: [1, 1], texture: nil,
            kind: material.map { "\(type(of: $0))" } ?? ""
        )
        guard let pbr = material as? PhysicallyBasedMaterial else { return out }
        var (r, g, b, a) = (CGFloat(1), CGFloat(1), CGFloat(1), CGFloat(1))
        pbr.baseColor.tint.getRed(&r, green: &g, blue: &b, alpha: &a)
        out.tint = [r, g, b].map(Double.init)
        (out.metallic, out.roughness) = (pbr.metallic.scale, pbr.roughness.scale)
        (out.clearcoat, out.clearcoatRoughness) = (pbr.clearcoat.scale, pbr.clearcoatRoughness.scale)
        out.tile = [pbr.textureCoordinateTransform.scale.x, pbr.textureCoordinateTransform.scale.y]
        if let texture = pbr.baseColor.texture?.resource { out.texture = assets.name(of: texture) }
        return out
    }
}
#endif
