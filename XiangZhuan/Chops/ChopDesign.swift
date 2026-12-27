import FocusEngine
import Foundation
import IncenseGeometry

/// 印材，也是升级的三档。
enum ChopGrade: Int, CaseIterable, Identifiable {
    case stone, bronze, jade

    var id: Int { rawValue }
    var name: String {
        switch self {
        case .stone: "石印"
        case .bronze: "铜印"
        case .jade: "玉印"
        }
    }
}

/// 印章的外形。每一类印章用一种，不看字也能分清。
enum ChopForm: Equatable {
    /// 素方章，没有钮。手艺。
    case plain
    /// 方章，瓦钮：顶上一道拱起的瓦片。坚持。
    case tile
    /// 圆章。时辰。
    case round
    /// 葫芦形章。搭配。
    case gourd
    /// 大方章，狮钮。里程。
    case beast
    /// 长方章，顶上刻当月（1 到 12）的花。月令。
    case blossom(month: Int)
    /// 随形章，保留石头原来的样子，每个节日是不同的一块。节令。
    case boulder(Int)
    /// 不是印章，是装印章的锦盒：条件没写明的，得到之前只看得到它。
    case casket
}

/// 一枚印章长什么样、刻什么字。
struct ChopDesign: Equatable {
    /// 其中一档的印面。
    struct Face: Equatable {
        /// 印文，按读的顺序。用繁体。
        var text: String
        /// 朱文：字是红的；白文：字是白的，四周是红的。
        var isRed: Bool
        /// 刻在字旁边的小图案，节令印才有。
        var motif: ChopMotif?
        init(_ text: String, red: Bool, _ motif: ChopMotif? = nil) { (self.text, isRed, self.motif) = (text, red, motif) }
    }

    var form: ChopForm
    /// 石印用的石料。
    var stone: ChopSkin
    /// 能升级的有三档，不能升级的只有石印一档。
    var faces: [Face]

    func skin(_ grade: ChopGrade) -> ChopSkin {
        switch grade {
        case .stone: stone
        case .bronze: .bronze
        case .jade: .jade
        }
    }
    func face(_ grade: ChopGrade) -> Face { faces[min(grade.rawValue, faces.count - 1)] }
}

extension ChopDesign {
    init(_ chop: Chop) {
        (form, stone) = switch chop.category {
        case .craft: (.plain, .jiangyou)
        case .constancy: (.tile, .qingtian)
        case .hours: (.round, .baifurong)
        case .pairing: (.gourd, .zitan)
        case .milestone: (.beast, .niujiao)
        case .monthly: (.blossom(month: (ChopBook.monthly.firstIndex(of: chop) ?? 0) + 1), .furong)
        // 每个节日一块石头。
        case .festival: (.boulder([1, 2, 3, 11, 5, 6, 7, 8, 9, 10][ChopBook.festivals.firstIndex(of: chop) ?? 0]), .jixue)
        }
        // 笔画密的用朱文，线细也清楚；笔画少的用白文，才压得住。
        faces = switch chop.id {
        case "first": [Face("初香", red: true)]
        case "six": [Face("六合", red: false)]
        case "breath": [Face("一氣", red: true), Face("長氣", red: true), Face("不息", red: false)]
        case "hands": [Face("百工", red: false), Face("巧工", red: false), Face("神工", red: true)]
        case "days": [Face("七日", red: false), Face("三旬", red: true), Face("百日", red: false)]
        case "unbroken": [Face("無滅", red: true)]
        case "moon": [Face("月圓", red: false)]
        case "rekindle": [Face("重燃", red: true)]
        case "dawn": [Face("曉香", red: true)]
        case "seasons": [Face("四時", red: true)]
        // 葫芦上下各刻一个字，四个字放不下，取要紧的两个。
        case "rain": [Face("天青", red: true)]
        case "study": [Face("寒夜", red: true)]
        case "hours.100": [Face("百時", red: false)]
        case "hours.300": [Face("三百", red: false)]
        case "hours.1000": [Face("千時", red: true)]
        // 月令：当月的雅称。
        case "month.1": [Face("端月", red: true)]
        case "month.2": [Face("杏月", red: false)]
        case "month.3": [Face("桃月", red: true)]
        case "month.4": [Face("槐月", red: true)]
        case "month.5": [Face("蒲月", red: true)]
        case "month.6": [Face("荷月", red: false)]
        case "month.7": [Face("蘭月", red: true)]
        case "month.8": [Face("桂月", red: true)]
        case "month.9": [Face("菊月", red: false)]
        case "month.10": [Face("陽月", red: true)]
        case "month.11": [Face("葭月", red: false)]
        case "month.12": [Face("臘月", red: true)]
        // 节令：节日的名字，旁边一个小图案。
        case "festival.newyear": [Face("元旦", red: false, .sunrise)]
        case "festival.spring": [Face("春節", red: true, .fish)]
        case "festival.lantern": [Face("元宵", red: true, .lantern)]
        case "festival.qingming": [Face("清明", red: true, .willow)]
        case "festival.dragonboat": [Face("端午", red: true, .boat)]
        case "festival.qixi": [Face("七夕", red: false, .bridge)]
        case "festival.midautumn": [Face("中秋", red: false, .moon)]
        case "festival.chongyang": [Face("重陽", red: true, .mountain)]
        case "festival.solstice": [Face("冬至", red: false, .snow)]
        case "festival.christmas": [Face("聖誕", red: true, .tree)]
        default: [Face("", red: true)]
        }
    }
}

/// 摆出来看的一件东西。
struct ChopExhibit: Equatable {
    enum State { case carved, blank }

    var id: String
    /// 用哪一块石料，名字不同花纹就不同。同一枚每次打开都一样，再得几次也是同一块。
    var lump: String
    var design: ChopDesign
    var grade: ChopGrade
    /// 还没得到的是一块没刻字的石料。
    var state: State
    /// 边款，分成几小段：哪年、几月几日、什么图案、多久。
    var note: [String]

    /// 得到过的一枚。
    init?(_ earned: EarnedChop) {
        guard let chop = earned.chop, let grade = ChopGrade(rawValue: earned.level) else { return nil }
        (id, design, self.grade, state, note) = (earned.id, ChopDesign(chop), grade, .carved, ChopInscription.note(earned))
        lump = "\(chop.id)/\(earned.level)"
    }

    /// 还没得到的：以后就刻这一块的石料，或者合着的锦盒。
    init(blank chop: Chop) {
        var design = ChopDesign(chop)
        if chop.riddle != nil { (design.form, design.stone) = (.casket, .brocade) }
        (id, lump, self.design, grade, state, note) = ("blank/\(chop.id)", "\(chop.id)/0", design, .stone, .blank, [])
    }

    init(id: String, design: ChopDesign, grade: ChopGrade, note: [String]) {
        (self.id, lump, self.design, self.grade, self.note, state) = (id, "\(id)/\(grade.rawValue)", design, grade, note, .carved)
    }
}

/// 边款上的字。古人在印章侧面刻日期和缘由。
/// 用繁体：宋体的字库里没有几个简化字，刻在石头上也更像样。
enum ChopInscription {
    static func note(_ earned: EarnedChop, calendar: Calendar = Calendar(identifier: .gregorian)) -> [String] {
        let day = calendar.dateComponents([.year, .month, .day], from: earned.date)
        let digits = Array("〇一二三四五六七八九")
        func spelled(_ year: String) -> String { String(year.compactMap { $0.wholeNumberValue.map { digits[$0] } }) }
        let year = spelled(String(day.year ?? 0)), mold = Catalog.item(id: earned.mold)?.name ?? "香"
        // 有日子的刻它是哪一年的：元旦印在 12 月 31 日得到，刻的也是新的一年。
        if let chop = earned.chop, chop.category.isDated {
            let name = traditional(chop.levels[earned.level].name)
            return ["\(spelled(earned.occasion))年", name, chop.category == .monthly ? feat(chop, earned.level) : "\(traditional(mold))一爐"]
        }
        let minutes = FocusStats.wholeMinutes(earned.duration)
        return ["\(year)年", "\(number(day.month ?? 1))月\(number(day.day ?? 1))日", "\(traditional(mold))一爐", minutes > 0 ? "\(number(minutes))分" : ""]
            .filter { !$0.isEmpty }
    }

    /// 这个月做到了什么。
    private static func feat(_ chop: Chop, _ level: Int) -> String {
        let n = number(chop.levels[level].goal)
        return switch (ChopBook.monthly.firstIndex(of: chop) ?? 0) % 6 {
        case 0: "焚香\(n)日"
        case 1: "香印\(n)樣"
        case 2: "專注\(n)時"
        case 3: "親手\(n)爐"
        case 4: "長香\(n)爐"
        default: "\(n)爐不滅"
        }
    }

    /// 25 → 二十五，105 → 一百零五。只用得到三位数。
    static func number(_ n: Int) -> String {
        let digits = Array("零一二三四五六七八九").map(String.init)
        guard n < 1000 else { return "\(n)" }
        let (h, t, o) = (n / 100, n / 10 % 10, n % 10)
        var s = h > 0 ? digits[h] + "百" : ""
        if t > 0 { s += (t == 1 && h == 0 ? "" : digits[t]) + "十" } else if h > 0, o > 0 { s += "零" }
        if o > 0 || s.isEmpty { s += digits[o] }
        return s
    }

    static func traditional(_ text: String) -> String {
        text.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? text
    }
}
