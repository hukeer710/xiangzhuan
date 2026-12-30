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

/// 怎样才能得到一件东西。每种门槛各管一类，都来自你真的做过的事：
/// - 篆模：同样大小的基础模烧熟了，才上手更难的图案
/// - 工具：亲手打香篆打出来的，快速打篆不算
/// - 香炉、香粉：专注的时间攒出来的
/// - 另有几件只跟着印章来，得到那枚印章就有
/// - 节日篆模：过节那几天都能用，用它烧完一炉就一直留着
public enum UnlockRule: Hashable, Sendable {
    case free
    /// 用某一件篆模烧完几炉。
    case mastery(mold: String, count: Int)
    /// 亲手打香篆并烧完几炉。
    case handmade(Int)
    /// 一共专注多少分钟。
    case minutes(Int)
    /// 得到某一枚印章，哪一档都算。
    case chop(String)
    /// 哪个节日开放（节令印的 id，日子也跟它一样）。
    case festival(String)
}

/// 一件可以解锁的收藏品。这里只有名字和解锁条件；长什么样由 App 决定。
public struct CollectionItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let category: CollectionCategory
    public let name: String
    /// 一句说明。篆模没有：图案自己看得见，下面只写能烧多久。
    public let detail: String?
    public let rule: UnlockRule
    /// 篆模能烧多久（分钟）。模具多大，香就有多长，只能在这个范围里调。其他种类没有。
    public let minutes: ClosedRange<Int>?

    init(_ id: String, _ category: CollectionCategory, _ name: String, _ detail: String?, _ rule: UnlockRule, minutes: ClosedRange<Int>? = nil) {
        self.id = id
        self.category = category
        self.name = name
        self.detail = detail
        self.rule = rule
        self.minutes = minutes
    }

    /// 单独提起时怎么叫：篆模后面加个"篆"字，"星轨"才知道是什么。
    public var spokenName: String { category == .mold ? "\(name)篆" : name }

    /// 只在节日开放。
    public var isSeasonal: Bool { if case .festival = rule { true } else { false } }

    /// 可以选的时长，5 分钟一档。
    public var minuteChoices: [Int] { minutes.map { Array(stride(from: $0.lowerBound, through: $0.upperBound, by: 5)) } ?? [] }
}

/// 全部收藏品。每类第一件是默认的；六块基础篆模从 10 分钟到 2 小时，一开始就都有。
public enum Catalog {
    public static let all: [CollectionItem] = [
        .init("mold.lian", .mold, "莲花", nil, .free, minutes: 25...40),
        .init("mold.yun", .mold, "祥云", nil, .free, minutes: 10...15),
        .init("mold.ruyi", .mold, "如意", nil, .free, minutes: 15...25),
        .init("mold.mei", .mold, "梅花", nil, .free, minutes: 40...60),
        .init("mold.shou", .mold, "寿", nil, .free, minutes: 60...90),
        .init("mold.fu", .mold, "福", nil, .free, minutes: 90...120),
        .init("mold.hulu", .mold, "葫芦", nil, .mastery(mold: "mold.yun", count: 5), minutes: 10...15),
        .init("mold.tong", .mold, "同心结", nil, .mastery(mold: "mold.ruyi", count: 5), minutes: 15...25),
        .init("mold.shidi", .mold, "柿蒂", nil, .mastery(mold: "mold.lian", count: 5), minutes: 25...40),
        .init("mold.xi", .mold, "双喜", nil, .mastery(mold: "mold.mei", count: 4), minutes: 40...60),
        .init("mold.lu", .mold, "禄", nil, .mastery(mold: "mold.shou", count: 3), minutes: 60...90),
        .init("mold.baike", .mold, "百刻香印", nil, .mastery(mold: "mold.fu", count: 3), minutes: 120...180),
        .init("mold.tao", .mold, "寿桃", nil, .mastery(mold: "mold.yun", count: 10), minutes: 10...15),
        .init("mold.xing", .mold, "银杏", nil, .mastery(mold: "mold.hulu", count: 6), minutes: 10...15),
        .init("mold.shan", .mold, "折扇", nil, .mastery(mold: "mold.ruyi", count: 10), minutes: 15...25),
        .init("mold.die", .mold, "蝴蝶", nil, .mastery(mold: "mold.tong", count: 6), minutes: 15...25),
        .init("mold.ju", .mold, "菊花", nil, .mastery(mold: "mold.lian", count: 10), minutes: 25...40),
        .init("mold.bianfu", .mold, "蝙蝠", nil, .mastery(mold: "mold.shidi", count: 6), minutes: 25...40),
        .init("mold.haishui", .mold, "海水", nil, .mastery(mold: "mold.mei", count: 8), minutes: 40...60),
        .init("mold.xue", .mold, "六出", nil, .mastery(mold: "mold.xi", count: 5), minutes: 40...60),
        .init("mold.huiwen", .mold, "回纹", nil, .mastery(mold: "mold.shou", count: 6), minutes: 60...90),
        .init("mold.pan", .mold, "盘香", nil, .mastery(mold: "mold.lu", count: 4), minutes: 60...90),
        .init("mold.baoxiang", .mold, "宝相花", nil, .mastery(mold: "mold.fu", count: 5), minutes: 90...120),
        .init("mold.wugeng", .mold, "五更香印", nil, .mastery(mold: "mold.baike", count: 3), minutes: 120...180),
        .init("mold.xinggui", .mold, "星轨", nil, .chop("days"), minutes: 60...90),
        .init("mold.yang", .mold, "小羊", nil, .festival("festival.spring"), minutes: 40...55),
        .init("mold.yanhua", .mold, "烟花", nil, .festival("festival.newyear"), minutes: 60...90),

        .init("censer.bo", .censer, "素铜钵炉", "最普通的铜炉，没有花纹。", .free),
        .init("censer.qiaoer", .censer, "桥耳宣炉", "宣德炉的样式，炉耳像两座小桥。", .minutes(2 * 60)),
        .init("censer.li", .censer, "鬲式青瓷炉", "仿南宋龙泉窑，粉青釉。", .minutes(6 * 60)),
        .init("censer.ru", .censer, "弦纹三足樽", "仿北宋汝窑，釉面有细细的开片。", .minutes(15 * 60)),
        .init("censer.youer", .censer, "蚰耳宣炉", "放在书桌上的小炉，带底座。", .minutes(30 * 60)),
        .init("censer.gilt", .censer, "鎏金缠枝炉", "铜鎏金，满身缠枝花。", .minutes(60 * 60)),
        .init("censer.jun", .censer, "月白葵瓣炉", "月白釉，炉口是葵花的形状。", .chop("moon")),

        .init("incense.cypress", .incense, "柏木", "味道清苦，有股木头味。", .free),
        .init("incense.sandal", .incense, "檀香", "颜色偏红，味道偏甜。", .minutes(60)),
        .init("incense.agar", .incense, "沉香", "颜色深，味道比较淡。", .minutes(10 * 60)),
        .init("incense.amber", .incense, "龙涎", "琥珀色，香味留得最久。", .minutes(40 * 60)),
        .init("incense.jiangzhen", .incense, "降真香", "紫红色，传说它的烟能引来仙鹤。", .chop("unbroken")),

        .init("turntable.ebony", .turntable, "乌木转盘", "比较轻，拨一下转半圈左右。", .free),
        .init("turntable.brass", .turntable, "铜胎转盘", "有点分量，拨一下能转一圈。", .handmade(13)),
        .init("turntable.luodian", .turntable, "螺钿转盘", "黑漆底，嵌着薄贝片。", .handmade(28)),
        .init("turntable.marble", .turntable, "云石转盘", "整块石头磨的，很沉，转得久。", .handmade(48)),
        .init("turntable.enamel", .turntable, "珐琅转盘", "掐丝珐琅，最沉，也转得最久。", .handmade(80)),
        .init("turntable.lotus", .turntable, "青荷转盘", "青瓷做的荷叶，上面有几颗水珠。", .chop("rain")),

        .init("chopsticks.plain", .chopsticks, "素铜箸", "普通的铜箸，拨得比较细。", .free),
        .init("chopsticks.bamboo", .chopsticks, "竹节箸", "柄做成竹节，拨得宽一点。", .handmade(4)),
        .init("chopsticks.ebony", .chopsticks, "乌木镶银箸", "乌木做的，两头包银。", .handmade(15)),
        .init("chopsticks.twist", .chopsticks, "绞丝箸", "柄是银丝绞的，好握。", .handmade(22)),
        .init("chopsticks.chain", .chopsticks, "链箸", "两根用细链连着，能张得很开。", .handmade(30)),
        .init("chopsticks.jade", .chopsticks, "玉箸", "青白玉做的，拨得最宽。", .handmade(55)),

        .init("tamper.round", .tamper, "圆灰押", "片小，要多转几圈才能压平。", .free),
        .init("tamper.fan", .tamper, "扇面灰押", "从炉心一直到炉边，转一圈多就平。", .handmade(6)),
        .init("tamper.begonia", .tamper, "海棠灰押", "海棠形的铜片，比圆灰押宽一点。", .handmade(11)),
        .init("tamper.lotus", .tamper, "莲纹灰押", "背面刻着莲花，压得比较宽。", .handmade(20)),
        .init("tamper.celadon", .tamper, "青瓷灰押", "青瓷做的，圆片里最宽。", .handmade(40)),
        .init("tamper.ginkgo", .tamper, "银杏灰押", "比扇面灰押还宽，转一圈多就平。", .handmade(70)),

        .init("feather.goose", .feather, "白羽", "一根普通的白鹅毛。", .free),
        .init("feather.crane", .feather, "鹤羽", "白色的长羽毛，尖上有一点黑。", .handmade(5)),
        .init("feather.brush", .feather, "棕毫帚", "棕毛扎的小刷子，扫得宽一点。", .handmade(10)),
        .init("feather.pheasant", .feather, "雉翎", "野鸡的尾羽，黑白相间，很长。", .handmade(18)),
        .init("feather.peacock", .feather, "孔雀翎", "孔雀的尾羽，一下能扫一大片。", .handmade(36)),
        .init("feather.whisk", .feather, "拂尘", "白马尾做的，甩一下能扫半圈。", .handmade(65)),

        .init("spoon.round", .spoon, "圆匙", "一勺够填一个中等大小的图案。", .free),
        .init("spoon.willow", .spoon, "柳叶匙", "匙头细长，不容易撒到外面。", .handmade(2)),
        .init("spoon.bamboo", .spoon, "竹匙", "老竹子削的，粉铺得比较匀。", .handmade(7)),
        .init("spoon.lotus", .spoon, "荷叶匙", "装得多，再大的图案也只要一勺。", .handmade(16)),
        .init("spoon.shell", .spoon, "贝匙", "小贝壳配了银柄。", .handmade(33)),
        .init("spoon.gourd", .spoon, "瓢匙", "半个小葫芦，装得最多，也不容易撒。", .handmade(60)),

        .init("shovel.axe", .shovel, "斧铲", "铲口小，方便刮细的地方。", .free),
        .init("shovel.flat", .shovel, "平铲", "梯形的长铲，推得比较宽。", .handmade(8)),
        .init("shovel.leaf", .shovel, "蕉叶铲", "芭蕉叶的形状，粉会顺着叶脉走。", .handmade(14)),
        .init("shovel.ruyi", .shovel, "如意铲", "铲口很宽，几下就能推平。", .handmade(25)),
        .init("shovel.moon", .shovel, "月牙铲", "月牙形，粉不容易从两边漏掉。", .handmade(45)),
        .init("shovel.bat", .shovel, "蝠铲", "铜打的蝙蝠，铲口最宽。", .handmade(75)),
    ]

    public static func items(in category: CollectionCategory) -> [CollectionItem] {
        all.filter { $0.category == category }
    }

    public static func item(id: String) -> CollectionItem? {
        all.first { $0.id == id } ?? ownIncense.values.first { $0.id == id }
    }

    /// 有的节日篆模配着自己的香粉，不能换。这些香粉不单独收藏，也不算进总数。
    private static let ownIncense: [String: CollectionItem] = [
        "mold.yang": .init("incense.lamb", .incense, "彩香", "小羊篆专用，不能更换。", .free),
        "mold.yanhua": .init("incense.fireworks", .incense, "彩香", "烟花篆专用，不能更换。", .free),
    ]

    /// 这件篆模自带的香粉；能自己选香粉的返回 nil。
    public static func ownIncense(of mold: CollectionItem) -> CollectionItem? { ownIncense[mold.id] }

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
    /// 得到过的印章（`Chop.id`）。得到以后不收回，跟着它来的东西也就不收回。
    public var chops: Set<String>
    /// 正在过的节日（节令印的 id）。
    public var openFestivals: Set<String>
    /// 快到的和正在过的节日，这些节日的篆模在收藏柜里看得到。
    public var nearFestivals: Set<String>

    public init(completed: Int = 0, handmade: Int = 0, minutes: Int = 0, perMold: [String: Int] = [:], chops: Set<String> = [], openFestivals: Set<String> = [], nearFestivals: Set<String> = []) {
        self.completed = completed
        self.handmade = handmade
        self.minutes = minutes
        self.perMold = perMold
        self.chops = chops
        self.openFestivals = openFestivals
        self.nearFestivals = nearFestivals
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
        case let .chop(id): (practice.chops.contains(id) ? 1 : 0, 1)
        case .festival: (min(practice.perMold[item.id, default: 0], 1), 1)
        }
    }

    /// 已经是自己的了，以后一直能用。
    public static func isKept(_ item: CollectionItem, _ practice: Practice) -> Bool {
        let t = tally(item, practice)
        return t.done >= t.goal
    }

    /// 现在能不能用。正在过节的，还没留下也能用。
    public static func isUnlocked(_ item: CollectionItem, _ practice: Practice) -> Bool {
        isKept(item, practice) || isOnLoan(item, practice)
    }

    /// 只在这个节日里能用，还没有留下来。
    public static func isOnLoan(_ item: CollectionItem, _ practice: Practice) -> Bool {
        guard case let .festival(id) = item.rule else { return false }
        return practice.openFestivals.contains(id) && !isKept(item, practice)
    }

    /// 节日篆模提前这么多天出现在收藏柜里。
    public static let festivalNoticeDays = 7

    /// 收藏柜里摆不摆。节日篆模快到日子了才出现，节日过完没留下来的就收走。
    public static func isShown(_ item: CollectionItem, _ practice: Practice) -> Bool {
        guard case let .festival(id) = item.rule else { return true }
        return practice.nearFestivals.contains(id) || isUnlocked(item, practice)
    }

    /// 还差什么，写给人看的一句话；已经留下的返回 nil。
    public static func hint(for item: CollectionItem, _ practice: Practice) -> String? {
        let t = tally(item, practice), left = t.goal - t.done
        guard left > 0 else { return nil }
        switch item.rule {
        case .free: return nil
        case let .mastery(mold, _): return "再用\(Catalog.item(id: mold)?.name ?? "")篆烧完 \(left) 炉"
        case .handmade: return "再亲手打 \(left) 炉"
        case .minutes: return "再专注 \(duration(left))"
        case let .chop(id):
            guard let chop = ChopBook.chop(id: id) else { return nil }
            // 只给提示的印章，得到之前连名字也不说。
            return chop.riddle.map { "解开「\($0)」后解锁" } ?? "得到「\(chop.levels[0].name)」印后解锁"
        case let .festival(id):
            let name = ChopBook.chop(id: id)?.levels[0].name ?? "节日"
            return isOnLoan(item, practice) ? "\(name)限时，烧完一炉即可保留" : "\(name)期间开放，烧完一炉即可保留"
        }
    }

    /// 90 → "1.5 小时"，40 → "40 分钟"。小时数往上取到一位小数，免得显示的比实际少。
    public static func duration(_ minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) 分钟" }
        let tenths = (minutes * 10 + 59) / 60
        return tenths % 10 == 0 ? "\(tenths / 10) 小时" : "\(tenths / 10).\(tenths % 10) 小时"
    }

    /// 从 `old` 到 `new` 新解锁的收藏品。节日开放不算，留下来才算。
    public static func newlyUnlocked(from old: Practice, to new: Practice) -> [CollectionItem] {
        Catalog.all.filter { !isKept($0, old) && isKept($0, new) }
    }

    /// 得到这枚印章就有的收藏品。
    public static func reward(of chopID: String) -> CollectionItem? { Catalog.all.first { $0.rule == .chop(chopID) } }

    /// 最接近解锁的一件；全部解锁返回 nil。节日篆模要等日子，不提。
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
            // 说不准要多久，排在最后。
            case .chop, .festival: .max
            }
        }
        return Catalog.all.filter { !$0.isSeasonal && !isKept($0, practice) }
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
        get {
            // 自带香粉的篆模，用它的时候别的香粉不算数；换回别的篆模，还是原来选的那种。
            if category == .incense, let own = Catalog.ownIncense(of: chosen(.mold)) { return own }
            return chosen(category)
        }
        set {
            precondition(newValue.category == category)
            selection[category.rawValue] = newValue.id
        }
    }

    /// 自己选的那一件。
    private func chosen(_ category: CollectionCategory) -> CollectionItem {
        selection[category.rawValue].flatMap { id in Catalog.all.first { $0.id == id } } ?? Catalog.defaultItem(for: category)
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
            let item = chosen(category)
            if Unlocks.isUnlocked(item, practice) { result[category] = item }
        }
        return result
    }
}
