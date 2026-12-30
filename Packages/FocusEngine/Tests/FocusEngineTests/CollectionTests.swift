import Foundation
import IncenseGeometry
import Testing
@testable import FocusEngine

@Suite("收藏与解锁")
struct CollectionTests {
    private func item(_ id: String) throws -> CollectionItem { try #require(Catalog.item(id: id)) }

    @Test func 每类第一件一开始就有_而且还有别的可以解锁() {
        for category in CollectionCategory.allCases {
            let items = Catalog.items(in: category)
            #expect(items[0].rule == .free)
            #expect(items.count >= 2)
            #expect(items.contains { $0.rule != .free })
        }
    }

    @Test func id不重复() {
        #expect(Set(Catalog.all.map(\.id)).count == Catalog.all.count)
    }

    // MARK: 篆模和时长

    @Test func 一开始的篆模就覆盖十分钟到两小时() {
        let free = Catalog.items(in: .mold).filter { $0.rule == .free }.compactMap(\.minutes)
        for minutes in stride(from: 10, through: 120, by: 5) {
            #expect(free.contains { $0.contains(minutes) }, "\(minutes) 分钟没有对应的模具")
        }
    }

    @Test func 每块篆模的时长范围不能太宽() {
        for mold in Catalog.items(in: .mold) {
            let range = mold.minutes!
            #expect(Double(range.upperBound) <= Double(range.lowerBound) * 1.7)
            #expect(mold.minuteChoices.count >= 2)
        }
    }

    /// 时长要由香篆的长短说了算：换算成真实尺寸后，每分钟烧的长度都差不多。
    @Test func 香篆越长烧得越久() throws {
        for mold in Catalog.items(in: .mold) {
            let pattern = try #require(SealPattern(rawValue: String(mold.id.dropFirst(5))), "\(mold.id) 没有图样")
            let centimeters = Double(pattern.path.length) * 100 / 1.65
            let middle = Double(mold.minutes!.lowerBound + mold.minutes!.upperBound) / 2
            #expect((0.6...1.4).contains(centimeters / middle), "\(mold.name) 每分钟烧 \(centimeters / middle) 厘米")
        }
        #expect(Set(SealPattern.allCases.map { "mold." + $0.rawValue }) == Set(Catalog.items(in: .mold).map(\.id)))
    }

    @Test func 模具大的时长一定更长() throws {
        let molds = Catalog.items(in: .mold).sorted { $0.minutes!.lowerBound < $1.minutes!.lowerBound }
        let sizes = try molds.map { try #require(SealPattern(rawValue: String($0.id.dropFirst(5)))).diameter }
        #expect(sizes == sizes.sorted())
    }

    @Test func 时长只能在模具的范围里选() throws {
        var loadout = Loadout()
        #expect(loadout.minutes == 25)
        loadout.minutes = 35
        #expect(loadout.minutes == 35)
        loadout.minutes = 300
        #expect(loadout.minutes == 40)
        // 换一块模具，时长跟着换；换回来还记得上次选的。
        loadout.equip(try item("mold.fu"))
        #expect(loadout.minutes == 90)
        loadout.equip(try item("mold.lian"))
        #expect(loadout.minutes == 40)
    }

    // MARK: 解锁

    @Test func 三种门槛各算各的() throws {
        let hulu = try item("mold.hulu"), fan = try item("tamper.fan"), qiaoer = try item("censer.qiaoer")
        let p = Practice(completed: 6, handmade: 2, minutes: 150, perMold: ["mold.yun": 4, "mold.lian": 2])
        #expect(!Unlocks.isUnlocked(hulu, p))
        #expect(Unlocks.hint(for: hulu, p) == "再用祥云篆烧完 1 炉")
        #expect(Unlocks.hint(for: fan, p) == "再亲手打 4 炉")
        #expect(Unlocks.isUnlocked(qiaoer, p))
        #expect(Unlocks.hint(for: qiaoer, p) == nil)
        #expect(Unlocks.hint(for: try item("censer.li"), p) == "再专注 3.5 小时")
    }

    @Test func 新解锁() {
        let before = Practice(completed: 1, handmade: 1, minutes: 55), after = Practice(completed: 2, handmade: 2, minutes: 80)
        #expect(Unlocks.newlyUnlocked(from: before, to: after).map(\.id) == ["incense.sandal", "spoon.willow"])
        #expect(Unlocks.newlyUnlocked(from: after, to: after).isEmpty)
    }

    @Test func 每样工具都有得解锁_而且解锁是错开的() {
        var counts: [Int] = []
        for category in CollectionCategory.tools {
            for item in Catalog.items(in: category) {
                if case let .handmade(n) = item.rule { counts.append(n) }
            }
            #expect(Catalog.items(in: category).count >= 2)
        }
        #expect(Set(counts).count == counts.count)
    }

    @Test func 进阶的篆模要靠同一档时长的来解锁() throws {
        for mold in Catalog.items(in: .mold) {
            guard case .mastery(let base, let count) = mold.rule else { continue }
            #expect(count > 0)
            // 顺着往回找，每一步都是同一档时长，最后回到一开始就有的那块。
            var (current, steps) = (try item(base), 0)
            while true {
                #expect(current.minutes == mold.minutes || mold.minutes!.lowerBound >= 120, "\(mold.name) ← \(current.name)")
                guard case .mastery(let next, _) = current.rule else { break }
                current = try item(next)
                steps += 1
                try #require(steps < 5, "\(mold.name) 的解锁绕圈了")
            }
        }
    }

    @Test func 下一件挑最接近的() {
        #expect(Unlocks.next(Practice())?.id == "spoon.willow" || Unlocks.next(Practice())?.id == "mold.hulu")
        #expect(Unlocks.next(Practice(completed: 4, handmade: 0, minutes: 40, perMold: ["mold.yun": 4]))?.id == "mold.hulu")
        let all = Practice(completed: 999, handmade: 999, minutes: 99999, perMold: Dictionary(uniqueKeysWithValues: Catalog.items(in: .mold).map { ($0.id, 99) }))
        // 跟着印章来的说不准要多久，别的都有了才提。
        guard case .chop = Unlocks.next(all)?.rule else { Issue.record("最后剩下的应该是跟着印章来的"); return }
        var every = all
        every.chops = Set(ChopBook.all.map(\.id))
        #expect(Unlocks.next(every) == nil)
    }

    @Test func 得到印章才有的四件() throws {
        let rewards = ["days": "mold.xinggui", "unbroken": "incense.jiangzhen", "moon": "censer.jun", "rain": "turntable.lotus"]
        #expect(Catalog.all.filter { if case .chop = $0.rule { true } else { false } }.count == rewards.count)
        // 别的都做到头了，没有印章也不给。
        let busy = Practice(completed: 9999, handmade: 9999, minutes: 999_999)
        for (chop, id) in rewards {
            let item = try item(id)
            #expect(Unlocks.reward(of: chop) == item)
            #expect(!Unlocks.isUnlocked(item, busy))
            var earned = busy
            earned.chops = [chop]
            #expect(Unlocks.isUnlocked(item, earned))
            #expect(Unlocks.hint(for: item, earned) == nil)
            #expect(Unlocks.newlyUnlocked(from: busy, to: earned) == [item])
        }
        #expect(Unlocks.hint(for: try item("mold.xinggui"), busy) == "得到「七日」印后解锁")
    }

    @Test func 节日篆模只在节日里能用_烧完一炉就留下() throws {
        let sheep = try item("mold.yang")
        #expect(sheep.isSeasonal)
        let outside = Practice(completed: 9999, handmade: 9999, minutes: 999_999)
        #expect(!Unlocks.isUnlocked(sheep, outside))
        #expect(Unlocks.hint(for: sheep, outside) == "春节期间开放，烧完一炉即可保留")

        var during = outside
        during.openFestivals = ["festival.spring"]
        #expect(Unlocks.isUnlocked(sheep, during) && Unlocks.isOnLoan(sheep, during) && !Unlocks.isKept(sheep, during))
        #expect(Unlocks.hint(for: sheep, during) == "春节限时，烧完一炉即可保留")
        // 节日开始不算解锁，烧完一炉才算。
        #expect(Unlocks.newlyUnlocked(from: outside, to: during).isEmpty)
        var burned = during
        burned.perMold["mold.yang"] = 1
        #expect(Unlocks.newlyUnlocked(from: during, to: burned) == [sheep])
        #expect(!Unlocks.isOnLoan(sheep, burned))

        // 节日过了，留下来的还在，没留下来的换回默认款。
        var after = burned
        after.openFestivals = []
        #expect(Unlocks.isUnlocked(sheep, after) && Unlocks.hint(for: sheep, after) == nil)
        var loadout = Loadout()
        loadout.equip(sheep)
        #expect(loadout.validated(during)[.mold] == sheep)
        #expect(loadout.validated(after)[.mold] == sheep)
        #expect(loadout.validated(outside)[.mold].id == "mold.lian")
        // 别的节日不开这一件。
        during.openFestivals = ["festival.qixi"]
        #expect(!Unlocks.isUnlocked(sheep, during))
        // 元旦开的是烟花，不是小羊。
        during.openFestivals = ["festival.newyear"]
        let fireworks = try item("mold.yanhua")
        #expect(Unlocks.isOnLoan(fireworks, during) && !Unlocks.isUnlocked(sheep, during))
        #expect(Unlocks.hint(for: fireworks, during) == "元旦限时，烧完一炉即可保留")
    }

    @Test func 节日篆模快到日子才出现_过完没留下就收走() throws {
        let sheep = try item("mold.yang")
        var practice = Practice()
        #expect(!Unlocks.isShown(sheep, practice))
        // 快到了：看得到，还用不了。
        practice.nearFestivals = ["festival.spring"]
        #expect(Unlocks.isShown(sheep, practice) && !Unlocks.isUnlocked(sheep, practice))
        #expect(!Unlocks.isShown(try item("mold.yanhua"), practice))
        // 烧到一半过了最后一天，这一炉还在用，照样看得到。
        practice.nearFestivals = []
        practice.openFestivals = ["festival.spring"]
        #expect(Unlocks.isShown(sheep, practice))
        // 过完了：没留下的收走，留下的一直在。
        practice.openFestivals = []
        #expect(!Unlocks.isShown(sheep, practice))
        practice.perMold["mold.yang"] = 1
        #expect(Unlocks.isShown(sheep, practice))
        // 别的收藏品没解锁也看得到。
        #expect(Catalog.all.filter { !$0.isSeasonal }.allSatisfy { Unlocks.isShown($0, Practice()) })
    }

    @Test func 烟花篆自带彩香_换回别的篆模还是原来选的香粉() throws {
        let colored = try item("incense.fireworks"), agar = try item("incense.agar"), fireworks = try item("mold.yanhua")
        // 不单独收藏，不算进总数。
        #expect(!Catalog.all.contains(colored) && !Catalog.items(in: .incense).contains(colored))
        #expect(Catalog.ownIncense(of: fireworks) == colored)
        #expect(Catalog.ownIncense(of: try item("mold.yang"))?.id == "incense.lamb")
        #expect(Catalog.ownIncense(of: try item("mold.lian")) == nil)

        var practice = Practice(minutes: 999_999)
        practice.openFestivals = ["festival.newyear"]
        var loadout = Loadout()
        loadout.equip(agar)
        loadout.equip(fireworks)
        #expect(loadout.validated(practice)[.incense] == colored)
        // 用着烟花篆时换不了香粉。
        loadout.equip(try item("incense.sandal"))
        #expect(loadout.validated(practice)[.incense] == colored)
        loadout.equip(agar)
        loadout.equip(try item("mold.lian"))
        #expect(loadout.validated(practice)[.incense] == agar)
        // 元旦过了，篆模收回去，香粉也跟着回来。
        loadout.equip(fireworks)
        practice.openFestivals = []
        let after = loadout.validated(practice)
        #expect(after[.mold].id == "mold.lian" && after[.incense] == agar)
        // 存过彩香也带不到别的篆模上。
        loadout.equip(colored)
        loadout.equip(try item("mold.lian"))
        #expect(loadout[.incense].id == "incense.cypress")
    }

    @Test func 只给提示的印章_收藏柜里也不说破() throws {
        let hint = try #require(Unlocks.hint(for: try item("turntable.lotus"), Practice()))
        #expect(hint == "解开「青瓷里，莲花开了」后解锁")
        let rain = try #require(ChopBook.chop(id: "rain"))
        #expect(!hint.contains(rain.levels[0].name) && !hint.contains("沉香"))
    }

    @Test func 时长的写法() {
        #expect(Unlocks.duration(40) == "40 分钟")
        #expect(Unlocks.duration(60) == "1 小时")
        #expect(Unlocks.duration(90) == "1.5 小时")
        #expect(Unlocks.duration(61) == "1.1 小时")
    }

    @Test func 没解锁的换回默认款() throws {
        var loadout = Loadout()
        loadout.equip(try item("censer.gilt"))
        loadout.equip(try item("incense.sandal"))
        loadout.equip(try item("tamper.lotus"))
        let checked = loadout.validated(Practice(minutes: 70))
        #expect(checked[.censer].id == "censer.bo")
        #expect(checked[.incense].id == "incense.sandal")
        #expect(checked[.tamper].id == "tamper.round")
    }

    @Test func 存档往返() throws {
        var loadout = Loadout()
        loadout.equip(try item("mold.fu"))
        loadout.minutes = 105
        let data = try JSONEncoder().encode(loadout)
        #expect(try JSONDecoder().decode(Loadout.self, from: data) == loadout)
    }
}
