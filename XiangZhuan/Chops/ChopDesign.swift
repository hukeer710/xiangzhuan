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
enum ChopForm: String {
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
    /// 长方章，顶上刻当月的花。月令。
    case blossom
    /// 随形章，保留石头原来的样子。节令。
    case boulder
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
        init(_ text: String, red: Bool) { (self.text, isRed) = (text, red) }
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
        let year = String(String(day.year ?? 0).compactMap { $0.wholeNumberValue.map { digits[$0] } })
        let mold = Catalog.item(id: earned.mold)?.name ?? "香"
        let minutes = FocusStats.wholeMinutes(earned.duration)
        return ["\(year)年", "\(number(day.month ?? 1))月\(number(day.day ?? 1))日", "\(traditional(mold))一爐", minutes > 0 ? "\(number(minutes))分" : ""]
            .filter { !$0.isEmpty }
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
