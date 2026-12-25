import Foundation

/// 收藏品的种类。六样工具各算一类，可以各选各的。
public enum CollectionCategory: String, CaseIterable, Codable, Sendable {
    case mold, censer, incense
    case turntable, chopsticks, tamper, feather, spoon, shovel

    public var title: String {
        switch self {
        case .mold: "篆模"
        case .censer: "香炉"
        case .incense: "香粉"
        case .turntable: "转盘"
        case .chopsticks: "香箸"
        case .tamper: "灰押"
        case .feather: "羽尘"
        case .spoon: "香匙"
        case .shovel: "香铲"
        }
    }

    public static let tools: [CollectionCategory] = [.turntable, .chopsticks, .tamper, .feather, .spoon, .shovel]
}

/// 怎样才能得到一件东西。三种门槛各管一类，都来自你真的做过的事：
/// - 篆模：同样大小的基础模烧熟了，才上手更难的图案
/// - 工具：亲手打香篆打出来的，快速打篆不算
/// - 香炉、香粉：专注的时间攒出来的
public enum UnlockRule: Hashable, Sendable {
    case free
    /// 用某一件篆模烧完几炉。
    case mastery(mold: String, count: Int)
    /// 亲手打香篆并烧完几炉。
    case handmade(Int)
    /// 一共专注多少分钟。
    case minutes(Int)
}

/// 一件可以解锁的收藏品。这里只有名字和解锁条件；长什么样由 App 决定。
public struct CollectionItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let category: CollectionCategory
    public let name: String
    public let detail: String
    public let rule: UnlockRule
    /// 篆模能烧多久（分钟）。模具多大，香就有多长，只能在这个范围里调。其他种类没有。
    public let minutes: ClosedRange<Int>?

    init(_ id: String, _ category: CollectionCategory, _ name: String, _ detail: String, _ rule: UnlockRule, minutes: ClosedRange<Int>? = nil) {
        self.id = id
        self.category = category
        self.name = name
        self.detail = detail
        self.rule = rule
        self.minutes = minutes
    }

    /// 可以选的时长，5 分钟一档。
    public var minuteChoices: [Int] { minutes.map { Array(stride(from: $0.lowerBound, through: $0.upperBound, by: 5)) } ?? [] }
}

/// 全部收藏品。每类第一件是默认的；六块基础篆模从 10 分钟到 2 小时，一开始就都有。
public enum Catalog {
    public static let all: [CollectionItem] = [
        .init("mold.lian", .mold, "莲花", "一枝出水的莲，花瓣一笔勾完。", .free, minutes: 25...40),
        .init("mold.yun", .mold, "祥云", "最小的一块，一朵云绕进云心。", .free, minutes: 10...15),
        .init("mold.ruyi", .mold, "如意", "如意头，两边各卷一个云钩。", .free, minutes: 15...25),
        .init("mold.mei", .mold, "梅花", "三层五瓣，一层层往里烧。", .free, minutes: 40...60),
        .init("mold.shou", .mold, "寿", "团寿，四角回纹，两头对称。", .free, minutes: 60...90),
        .init("mold.fu", .mold, "福", "左示右畐，笔笔相连，一炉两个小时。", .free, minutes: 90...120),
        .init("mold.hulu", .mold, "葫芦", "一只小葫芦，还带着一截藤。", .mastery(mold: "mold.yun", count: 5), minutes: 10...15),
        .init("mold.tong", .mold, "同心结", "两层四瓣相套，烧完外圈烧里圈。", .mastery(mold: "mold.ruyi", count: 5), minutes: 15...25),
        .init("mold.shidi", .mold, "柿蒂", "四瓣带尖，当中一朵小花。", .mastery(mold: "mold.lian", count: 5), minutes: 25...40),
        .init("mold.xi", .mold, "双喜", "囍字，左右对称，拐弯最多。", .mastery(mold: "mold.mei", count: 4), minutes: 40...60),
        .init("mold.lu", .mold, "禄", "和福字是一对，横笔更密。", .mastery(mold: "mold.shou", count: 3), minutes: 60...90),
        .init("mold.baike", .mold, "百刻香印", "照宋人计时香印的样子，四面盘绕如迷宫。", .mastery(mold: "mold.fu", count: 3), minutes: 120...180),
        .init("mold.tao", .mold, "寿桃", "桃尖一勾，底下托着两片叶。", .mastery(mold: "mold.yun", count: 10), minutes: 10...15),
        .init("mold.xing", .mold, "银杏", "一片银杏叶，从叶柄烧到叶边。", .mastery(mold: "mold.hulu", count: 6), minutes: 10...15),
        .init("mold.shan", .mold, "折扇", "扇骨一收一放，扇褶也是一笔。", .mastery(mold: "mold.ruyi", count: 10), minutes: 15...25),
        .init("mold.die", .mold, "蝴蝶", "从一根触须飞到另一根触须。", .mastery(mold: "mold.tong", count: 6), minutes: 15...25),
        .init("mold.ju", .mold, "菊花", "外圈十二瓣，烧完再进花心。", .mastery(mold: "mold.lian", count: 10), minutes: 25...40),
        .init("mold.bianfu", .mold, "蝙蝠", "蝠与福同音，展翅就是福到。", .mastery(mold: "mold.shidi", count: 6), minutes: 25...40),
        .init("mold.haishui", .mold, "海水", "七层海浪，一层推着一层烧。", .mastery(mold: "mold.mei", count: 8), minutes: 40...60),
        .init("mold.xue", .mold, "六出", "古人叫雪花「六出」，六根枝杈一笔走完。", .mastery(mold: "mold.xi", count: 5), minutes: 40...60),
        .init("mold.huiwen", .mold, "回纹", "从当中的回字起头，绕一圈回纹。", .mastery(mold: "mold.shou", count: 6), minutes: 60...90),
        .init("mold.pan", .mold, "盘香", "一路盘进炉心，再从旁边盘出来。", .mastery(mold: "mold.lu", count: 4), minutes: 60...90),
        .init("mold.baoxiang", .mold, "宝相花", "两重八瓣，从外往里一层层开。", .mastery(mold: "mold.fu", count: 5), minutes: 90...120),
        .init("mold.wugeng", .mold, "五更香印", "一夜五更，一更一个旋涡，烧到花心天就亮了。", .mastery(mold: "mold.baike", count: 3), minutes: 120...180),

        .init("censer.bo", .censer, "素铜钵炉", "圆腹敛口，光素无纹，越用越润。", .free),
        .init("censer.qiaoer", .censer, "桥耳宣炉", "宣德炉的样子：双耳如桥，鼓腹，三只乳足。", .minutes(2 * 60)),
        .init("censer.li", .censer, "鬲式青瓷炉", "照南宋龙泉窑：宽平口沿，三足出筋，釉色粉青。", .minutes(6 * 60)),
        .init("censer.ru", .censer, "弦纹三足樽", "照北宋汝窑：直筒，三组弦纹，天青釉里有细开片。", .minutes(15 * 60)),
        .init("censer.youer", .censer, "蚰耳宣炉", "书房里的小炉，双耳垂在腹侧，配一只原座。", .minutes(30 * 60)),
        .init("censer.gilt", .censer, "鎏金缠枝炉", "通体錾缠枝宝相花，给坚持下来的人。", .minutes(60 * 60)),

        .init("incense.cypress", .incense, "柏木", "清苦的木头味，最适合入门。", .free),
        .init("incense.sandal", .incense, "檀香", "甜而沉稳，色泽偏红。", .minutes(60)),
        .init("incense.agar", .incense, "沉香", "深色香粉，味道幽远。", .minutes(10 * 60)),
        .init("incense.amber", .incense, "龙涎", "琥珀色的珍品，余韵最长。", .minutes(40 * 60)),

        .init("turntable.ebony", .turntable, "乌木转盘", "轻，拨一下转半圈左右，好控制。", .free),
        .init("turntable.brass", .turntable, "铜胎转盘", "沉，莲瓣边，拨一下能稳稳转上一圈。", .handmade(13)),
        .init("turntable.luodian", .turntable, "螺钿转盘", "黑漆地里嵌着薄贝片，转起来一圈虹彩跟着走。", .handmade(28)),
        .init("turntable.marble", .turntable, "云石转盘", "整块白石磨的盘面，沉得很，拨一下转得又稳又久。", .handmade(48)),
        .init("turntable.enamel", .turntable, "珐琅转盘", "掐丝珐琅，孔雀蓝地缠枝莲。最沉，松手后滑得最远。", .handmade(80)),

        .init("chopsticks.plain", .chopsticks, "素铜箸", "两根光素的铜箸，拨得细。", .free),
        .init("chopsticks.bamboo", .chopsticks, "竹节箸", "柄上做成竹节，两箸分得开，拨得宽一些。", .handmade(4)),
        .init("chopsticks.ebony", .chopsticks, "乌木镶银箸", "乌木的身子，两头镶银，拿在手里不凉。", .handmade(15)),
        .init("chopsticks.twist", .chopsticks, "绞丝箸", "柄上三股银丝绞成一股，握得牢，拨得开。", .handmade(22)),
        .init("chopsticks.chain", .chopsticks, "链箸", "箸头用细链相连，张得很开，几下就松透了。", .handmade(30)),
        .init("chopsticks.jade", .chopsticks, "玉箸", "一双青白玉，金箍金顶。张得最宽，一趟顶两趟。", .handmade(55)),

        .init("tamper.round", .tamper, "圆灰押", "长柄小圆片，从炉心一圈圈往外赶。", .free),
        .init("tamper.fan", .tamper, "扇面灰押", "一片长扇，从炉心直到炉边，转一圈多就平。", .handmade(6)),
        .init("tamper.begonia", .tamper, "海棠灰押", "四瓣海棠的紫铜片，比圆灰押宽一些。", .handmade(11)),
        .init("tamper.lotus", .tamper, "莲纹灰押", "大圆片，背面錾一朵莲，压得宽也压得实。", .handmade(20)),
        .init("tamper.celadon", .tamper, "青瓷灰押", "粉青釉的菊瓣盘，圆片里数它最宽，压过的灰格外细。", .handmade(40)),
        .init("tamper.ginkgo", .tamper, "银杏灰押", "一片鎏金银杏叶，叶面比扇面还宽，转一圈多就平。", .handmade(70)),

        .init("feather.goose", .feather, "白羽", "一根白羽，轻轻带过炉沿。", .free),
        .init("feather.crane", .feather, "鹤羽", "雪白的长羽，只有羽尖一点墨。", .handmade(5)),
        .init("feather.brush", .feather, "棕毫帚", "一束棕毫，扫过的地方更宽。", .handmade(10)),
        .init("feather.pheasant", .feather, "雉翎", "一道黑一道白的长尾羽，又韧又长，带得宽。", .handmade(18)),
        .init("feather.peacock", .feather, "孔雀翎", "翎眼泛着蓝绿的光，一拂就净一大片。", .handmade(36)),
        .init("feather.whisk", .feather, "拂尘", "一大束白马尾，朱漆柄。轻轻一甩，半圈炉沿都净了。", .handmade(65)),

        .init("spoon.round", .spoon, "圆匙", "一勺够撒一幅中等的图案。", .free),
        .init("spoon.willow", .spoon, "柳叶匙", "匙头细长，粉落得准，少撒在板上。", .handmade(2)),
        .init("spoon.bamboo", .spoon, "竹匙", "半片老竹削成的小匙，方头，粉铺得匀。", .handmade(7)),
        .init("spoon.lotus", .spoon, "荷叶匙", "卷边的荷叶，盛得多，再大的图案也只要一勺。", .handmade(16)),
        .init("spoon.shell", .spoon, "贝匙", "一扇小海贝配银柄，贝壳里泛着虹彩。", .handmade(33)),
        .init("spoon.gourd", .spoon, "瓢匙", "半只小葫芦做的瓢，盛得最多，粉还落得准。", .handmade(60)),

        .init("shovel.axe", .shovel, "斧铲", "小斧头的样子，适合钻进图案里刮。", .free),
        .init("shovel.flat", .shovel, "平铲", "一片梯形长铲，推得宽。", .handmade(8)),
        .init("shovel.leaf", .shovel, "蕉叶铲", "一片芭蕉叶，叶脉分明，推粉时粉顺着叶脉走。", .handmade(14)),
        .init("shovel.ruyi", .shovel, "如意铲", "如意头的铲口，很宽，几下推平一整面。", .handmade(25)),
        .init("shovel.moon", .shovel, "月牙铲", "一弯银月，刃口长，两角收得住粉。", .handmade(45)),
        .init("shovel.bat", .shovel, "蝠铲", "展翅的蝙蝠，紫铜打的，铲口最宽，推一趟净一片。", .handmade(75)),
    ]

    public static func items(in category: CollectionCategory) -> [CollectionItem] {
        all.filter { $0.category == category }
    }

    public static func item(id: String) -> CollectionItem? {
        all.first { $0.id == id }
    }

    public static func defaultItem(for category: CollectionCategory) -> CollectionItem {
        items(in: category)[0]
    }
}

/// 到现在为止做过的事，决定解锁了什么。只算烧完的炉，熄灭的不算。
public struct Practice: Equatable, Sendable {
    public var completed: Int
    /// 其中亲手打的（没用快速打篆）。
    public var handmade: Int
    public var minutes: Int
    /// 每块篆模烧完了几炉。
    public var perMold: [String: Int]

    public init(completed: Int = 0, handmade: Int = 0, minutes: Int = 0, perMold: [String: Int] = [:]) {
        self.completed = completed
        self.handmade = handmade
        self.minutes = minutes
        self.perMold = perMold
    }
}

public enum Unlocks {
    /// 亲手打满这么多炉后，可以用"快速打篆"跳过手势。先亲手打几次，熟了再省事。
    public static let quickRitualHandmade = 3

    public static func isQuickRitualUnlocked(_ practice: Practice) -> Bool {
        practice.handmade >= quickRitualHandmade
    }

    /// 离解锁还有多远：(做到了多少, 一共要多少)。一开始就有的返回 (1, 1)。
    public static func tally(_ item: CollectionItem, _ practice: Practice) -> (done: Int, goal: Int) {
        switch item.rule {
        case .free: (1, 1)
        case let .mastery(mold, count): (min(practice.perMold[mold, default: 0], count), count)
        case let .handmade(count): (min(practice.handmade, count), count)
        case let .minutes(count): (min(practice.minutes, count), count)
        }
    }

    public static func isUnlocked(_ item: CollectionItem, _ practice: Practice) -> Bool {
        let t = tally(item, practice)
        return t.done >= t.goal
    }

    /// 还差什么，写给人看的一句话；已解锁返回 nil。
    public static func hint(for item: CollectionItem, _ practice: Practice) -> String? {
        let t = tally(item, practice), left = t.goal - t.done
        guard left > 0 else { return nil }
        switch item.rule {
        case .free: return nil
        case let .mastery(mold, _): return "再用\(Catalog.item(id: mold)?.name ?? "")篆烧完 \(left) 炉"
        case .handmade: return "再亲手打 \(left) 炉"
        case .minutes: return "再专注 \(duration(left))"
        }
    }

    /// 90 → "1.5 小时"，40 → "40 分钟"。小时数往上取到一位小数，免得显示的比实际少。
    public static func duration(_ minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) 分钟" }
        let tenths = (minutes * 10 + 59) / 60
        return tenths % 10 == 0 ? "\(tenths / 10) 小时" : "\(tenths / 10).\(tenths % 10) 小时"
    }

    /// 从 `old` 到 `new` 新解锁的收藏品。
    public static func newlyUnlocked(from old: Practice, to new: Practice) -> [CollectionItem] {
        Catalog.all.filter { !isUnlocked($0, old) && isUnlocked($0, new) }
    }

    /// 最接近解锁的一件；全部解锁返回 nil。
    public static func next(_ practice: Practice) -> CollectionItem? {
        func share(_ item: CollectionItem) -> Double {
            let t = tally(item, practice)
            return Double(t.done) / Double(t.goal)
        }
        /// 一样近时先提门槛低的：照大约要多少分钟估。
        func cost(_ item: CollectionItem) -> Int {
            switch item.rule {
            case .free: 0
            case let .mastery(mold, count): count * (Catalog.item(id: mold)?.minutes?.lowerBound ?? 25)
            case let .handmade(count): count * 25
            case let .minutes(count): count
            }
        }
        return Catalog.all.filter { !isUnlocked($0, practice) }
            .max { (share($0), -cost($0)) < (share($1), -cost($1)) }
    }
}

/// 当前选用的炉、香、模具、工具（存的是收藏品 id），和每块模具要烧多久。
public struct Loadout: Codable, Equatable, Sendable {
    private var selection: [String: String]
    /// 每块模具上次选的时长（分钟）。
    private var chosenMinutes: [String: Int]

    public init() {
        selection = [:]
        chosenMinutes = [:]
    }

    public subscript(category: CollectionCategory) -> CollectionItem {
        get { selection[category.rawValue].flatMap(Catalog.item(id:)) ?? Catalog.defaultItem(for: category) }
        set {
            precondition(newValue.category == category)
            selection[category.rawValue] = newValue.id
        }
    }

    public mutating func equip(_ item: CollectionItem) {
        self[item.category] = item
    }

    /// 这一炉烧多少分钟。只能是当前模具烧得到的时长，超出范围的会收回来。
    public var minutes: Int {
        get {
            let mold = self[.mold], range = mold.minutes ?? 25...25
            return min(max(chosenMinutes[mold.id] ?? range.lowerBound, range.lowerBound), range.upperBound)
        }
        set {
            let mold = self[.mold]
            guard let nearest = mold.minuteChoices.min(by: { abs($0 - newValue) < abs($1 - newValue) }) else { return }
            chosenMinutes[mold.id] = nearest
        }
    }

    /// 选了还没解锁（或已经不存在）的收藏品时，换回那一类的默认款。
    public func validated(_ practice: Practice) -> Loadout {
        var result = Loadout()
        result.chosenMinutes = chosenMinutes
        for category in CollectionCategory.allCases {
            let item = self[category]
            if Unlocks.isUnlocked(item, practice) { result[category] = item }
        }
        return result
    }
}
