import FocusEngine
import Foundation
import SwiftData

/// 一个标签，存在 SwiftData 里。和专注记录一样，字段都带默认值，以后开 iCloud 同步时不用迁移。
@Model
final class TagRecord {
    var tagID: String = ""
    var name: String = ""
    /// 显示的先后。
    var order: Int = 0
    var isRetired: Bool = false

    init(_ tag: FocusTag, order: Int) {
        (tagID, name, isRetired, self.order) = (tag.id, tag.name, tag.isRetired, order)
    }
}

extension RecordStore {
    /// 读出所有标签。第一次用时存进默认的几个。
    func tags() -> TagBook {
        let stored = (try? context.fetch(FetchDescriptor<TagRecord>(sortBy: [SortDescriptor(\.order)]))) ?? []
        guard stored.isEmpty else {
            return TagBook(tags: stored.map { FocusTag(id: $0.tagID, name: $0.name, isRetired: $0.isRetired) })
        }
        save(.defaults)
        return .defaults
    }

    /// 只改动过的几条。标签从不真的删掉，见 `FocusTag.isRetired`。
    func save(_ book: TagBook) {
        let stored = (try? context.fetch(FetchDescriptor<TagRecord>())) ?? []
        for (order, tag) in book.tags.enumerated() {
            if let old = stored.first(where: { $0.tagID == tag.id }) {
                if old.name != tag.name { old.name = tag.name }
                if old.isRetired != tag.isRetired { old.isRetired = tag.isRetired }
                if old.order != order { old.order = order }
            } else {
                context.insert(TagRecord(tag, order: order))
            }
        }
        try? context.save()
    }

    func setTag(_ id: String, on record: FocusRecord) {
        record.tagID = id
        try? context.save()
    }
}
