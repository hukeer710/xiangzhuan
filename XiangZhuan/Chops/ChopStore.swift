import CryptoKit
import RealityKit
import UIKit

/// 算好的印章存在手机里，再打开时直接读，不用重算。
///
/// 放在缓存目录，系统缺空间时会清掉，清掉了就再算一次。
@MainActor
enum ChopStore {
    /// 石头的花纹、形状或者刻法改了，把数字加一，旧的就不用了。
    private static let version = 1
    private static let folder = URL.cachesDirectory.appending(path: "ChopModels-\(version)")
    /// 一枚十几兆，存满了先扔最久没看的。
    private static let limit = 200 << 20
    /// 这次打开 App 以后写过或读过的文件。RealityKit 记着文件的位置，用过的不能再改写。
    private static var touched: Set<URL> = []

    /// 什么都一样才算同一枚：石料、档次、刻没刻、落款。
    private static func file(_ exhibit: ChopExhibit) -> URL {
        let words = [exhibit.id, exhibit.lump, "\(exhibit.design)", "\(exhibit.grade)", "\(exhibit.state)"] + exhibit.note
        let name = SHA256.hash(data: Data(words.joined(separator: "|").utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: name + ".reality")
    }

    static func load(_ exhibit: ChopExhibit) async -> ChopModel.Made? {
        let file = file(exhibit)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        touched.insert(file)
        guard let box = try? await Entity(contentsOf: file), let made = unpack(box) else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
        return made
    }

    /// 要在摆上桌之前叫它：摆上以后连着桌上的灯，就不好单独存了。
    static func save(_ made: ChopModel.Made, _ exhibit: ChopExhibit) {
        let file = file(exhibit)
        guard touched.insert(file).inserted else { return }
        let box = pack(made)
        Task {
            // 印章刚亮出来，可能正在盖印，等它动完再存。
            try? await Task.sleep(for: .seconds(2))
            await write(box, to: file)
        }
    }

    private static func write(_ box: Entity, to file: URL) async {
        // 先写到旁边再挪过去，写到一半退出也不会留下坏的。
        let draft = folder.appending(path: "draft-\(UUID().uuidString).reality")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try await box.write(to: draft)
            try FileManager.default.moveItem(at: draft, to: file)
        } catch {
            try? FileManager.default.removeItem(at: draft)
        }
        let (folder, limit) = (folder, limit)
        await Task.detached(priority: .utility) { tidy(folder, limit: limit, keeping: file) }.value
    }

    // MARK: - 装箱

    /// 除了印章，影子、印文和落款也各装成一件。
    private static func pack(_ made: ChopModel.Made) -> Entity {
        let box = Entity()
        func add(_ entity: Entity, _ name: String) {
            entity.name = name
            box.addChild(entity)
        }
        // 印章马上要摆上桌，存的是它的一份拷贝。
        add(made.chop.clone(recursive: true), "chop")
        if let contact = made.contact {
            let entity = Entity()
            entity.components.set(contact)
            add(entity, "contact")
        }
        func sheet(_ mask: TextureResource, _ size: CGSize = CGSize(width: 1, height: 1)) -> Entity {
            var material = UnlitMaterial()
            material.color = .init(texture: .init(mask))
            let entity = ModelEntity(mesh: .generatePlane(width: 1, depth: 1), materials: [material])
            entity.position = [Float(size.width), Float(size.height), 0]
            return entity
        }
        if let mask = made.print { add(sheet(mask), "print") }
        if let (mask, size) = made.note { add(sheet(mask, size), "note") }
        return box
    }

    private static func unpack(_ box: Entity) -> ChopModel.Made? {
        guard let chop = box.findEntity(named: "chop") else { return nil }
        func mask(_ name: String) -> (TextureResource, CGSize)? {
            guard let entity = box.findEntity(named: name), let material = entity.components[ModelComponent.self]?.materials.first as? UnlitMaterial,
                  let texture = material.color.texture?.resource else { return nil }
            return (texture, CGSize(width: CGFloat(entity.position.x), height: CGFloat(entity.position.y)))
        }
        var made = ChopModel.Made(chop: chop)
        made.contact = box.findEntity(named: "contact")?.components[ModelComponent.self]
        made.print = mask("print")?.0
        if let (texture, size) = mask("note") { made.note = (texture, size) }
        chop.removeFromParent()
        return made
    }

    /// 清掉旧版本和没写完的，再从最久没看的扔起，直到不超过上限。
    nonisolated private static func tidy(_ folder: URL, limit: Int, keeping: URL) {
        let files = FileManager.default
        for old in (try? files.contentsOfDirectory(at: folder.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []
        where old.lastPathComponent.hasPrefix("ChopModels-") && old.lastPathComponent != folder.lastPathComponent { try? files.removeItem(at: old) }

        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let all = ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []).compactMap { url -> (url: URL, date: Date, size: Int)? in
            guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
            return (url, values.contentModificationDate ?? .distantPast, values.fileSize ?? 0)
        }
        var total = all.map(\.size).reduce(0, +)
        for old in all.sorted(by: { $0.date < $1.date }) where old.url.lastPathComponent != keeping.lastPathComponent {
            let isLeftover = old.url.lastPathComponent.hasPrefix("draft-") && old.date < .now.addingTimeInterval(-600)
            guard total > limit || isLeftover else { continue }
            try? files.removeItem(at: old.url)
            total -= old.size
        }
    }
}
