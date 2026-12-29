import FocusEngine
import Foundation
import SwiftData

/// 一炉香的记录，存在 SwiftData 里。烧完和熄灭的都记。
///
/// 字段都是简单类型并带默认值，以后开 iCloud 同步（CloudKit 要求）时不用迁移。
@Model
final class FocusRecord {
    /// 点燃的时刻，用来判断同一炉香有没有记过。
    var startedAt: Date = Date.distantPast
    var endedAt: Date = Date.distantPast
    var plannedDuration: TimeInterval = 0
    /// `FocusResult.Outcome` 的原始值。
    var outcomeRaw: String = FocusResult.Outcome.completed.rawValue

    /// 这一炉用的东西（收藏品 id）。早先的记录只存了篆模，更早的连篆模也没有，没存的都是空的。
    var moldID: String = ""
    var censerID: String = ""
    var incenseID: String = ""
    var turntableID: String = ""
    var chopsticksID: String = ""
    var tamperID: String = ""
    var featherID: String = ""
    var spoonID: String = ""
    var shovelID: String = ""
    /// 是不是亲手打的（没用快速打篆）。
    var isHandmade: Bool = true
    /// 为了什么烧的，`FocusTag` 的 id。没加标签的、早先的记录都是空的。
    var tagID: String = ""

    init(_ result: FocusResult, loadout: Loadout, isHandmade: Bool, tagID: String) {
        self.tagID = tagID
        moldID = loadout[.mold].id
        censerID = loadout[.censer].id
        incenseID = loadout[.incense].id
        turntableID = loadout[.turntable].id
        chopsticksID = loadout[.chopsticks].id
        tamperID = loadout[.tamper].id
        featherID = loadout[.feather].id
        spoonID = loadout[.spoon].id
        shovelID = loadout[.shovel].id
        self.isHandmade = isHandmade
        startedAt = result.startedAt
        endedAt = result.endedAt
        plannedDuration = result.plannedDuration
        outcomeRaw = result.outcome.rawValue
    }

    var result: FocusResult {
        FocusResult(
            outcome: FocusResult.Outcome(rawValue: outcomeRaw) ?? .extinguished,
            startedAt: startedAt,
            endedAt: endedAt,
            plannedDuration: plannedDuration
        )
    }

    /// 这一炉用的某一类东西。当时没有存就是 nil，不拿默认款充数。
    func item(_ category: CollectionCategory) -> CollectionItem? {
        let id = switch category {
        case .mold: moldID
        case .censer: censerID
        case .incense: incenseID
        case .turntable: turntableID
        case .chopsticks: chopsticksID
        case .tamper: tamperID
        case .feather: featherID
        case .spoon: spoonID
        case .shovel: shovelID
        }
        return Catalog.item(id: id)
    }
}

/// 记录库出了什么问题。平时是空的；有了就在首页弹出来，不能悄悄丢记录。
@MainActor @Observable
final class RecordHealth {
    enum Problem {
        /// 打不开，这次运行期间的记录只在内存里。
        case cannotOpen
        /// 打开了，但写不进去。
        case cannotSave
    }
    var problem: Problem?
}

/// 写入专注记录。同一炉香（点燃时刻相同）只记一次：
/// App 重开、状态重复同步时都可能再次碰到同一个结果。
@MainActor
struct RecordStore {
    let context: ModelContext
    let health = RecordHealth()

    /// 写进磁盘。没写成的还留在内存里，下次保存时会再试。
    func commit() {
        do { try context.save() } catch { if health.problem == nil { health.problem = .cannotSave } }
    }

    /// 记下一炉香。返回是否真的新写入了一条（已经记过就返回 false）。
    @discardableResult
    func save(_ result: FocusResult, loadout: Loadout, isHandmade: Bool, tagID: String = "") -> Bool {
        let start = result.startedAt
        var existing = FetchDescriptor<FocusRecord>(predicate: #Predicate { $0.startedAt == start })
        existing.fetchLimit = 1
        guard (try? context.fetchCount(existing)) == 0 else { return false }
        context.insert(FocusRecord(result, loadout: loadout, isHandmade: isHandmade, tagID: tagID))
        commit()
        return true
    }

    /// 烧完的每一炉加起来，连同得到过的印章，用来算解锁。
    func practice() -> Practice {
        let completed = FocusResult.Outcome.completed.rawValue
        let records = (try? context.fetch(FetchDescriptor<FocusRecord>(predicate: #Predicate { $0.outcomeRaw == completed }))) ?? []
        var result = Practice()
        var seconds: TimeInterval = 0
        for record in records {
            result.completed += 1
            if record.isHandmade { result.handmade += 1 }
            if !record.moldID.isEmpty { result.perMold[record.moldID, default: 0] += 1 }
            seconds += record.plannedDuration
        }
        result.minutes = Int(seconds / 60)
        result.chops = Set(((try? context.fetch(FetchDescriptor<ChopRecord>())) ?? []).map(\.chopID))
        return result
    }
}

#if DEBUG
extension RecordStore {
    /// 编一些记录：最近 `days` 天差不多每天一两炉，隔些天空一天，第 9 天前灭过一次。
    func fake(days: Int) {
        let calendar = Calendar.current, molds = Catalog.items(in: .mold)
        for back in (1...days).reversed() where ![4, 11, 12, 17].contains(back % 19) {
            let day = calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: ChopClock.now))!
            var loadout = Loadout()
            loadout.equip(molds[back % 8])
            for hour in back % 3 == 0 ? [6, 21] : [21] {
                let end = calendar.date(byAdding: .minute, value: hour * 60 + back % 40, to: day)!, length = TimeInterval(loadout.minutes * 60)
                if back == 9, hour == 6 {
                    save(FocusResult(outcome: .extinguished, startedAt: end - length / 2, endedAt: end, plannedDuration: length), loadout: loadout, isHandmade: true)
                    continue
                }
                save(FocusResult(outcome: .completed, startedAt: end - length, endedAt: end, plannedDuration: length), loadout: loadout, isHandmade: back % 4 != 0,
                     tagID: back % 5 == 0 ? "" : TagBook.defaults.tags[back % 4].id)
            }
        }
    }
}
#endif
