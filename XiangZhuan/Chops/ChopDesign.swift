import CoreGraphics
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
enum ChopForm {
    /// 方章，瓦钮：顶上一道拱起的瓦片。坚持类。
    case tile
    /// 长方章，顶上刻当月的花。月令。
    case blossom
    /// 随形章，保留石头原来的样子。节令。
    case boulder
}

/// 一枚印章长什么样、刻什么字。
struct ChopDesign: Identifiable {
    /// 其中一档刻的内容。
    struct Face {
        var name: String
        var rule: String
        /// 印文，按读的顺序。
        var text: String
        /// 朱文：字是红的；白文：字是白的，四周是红的。
        var isRed: Bool
    }

    var id: String
    var category: String
    var form: ChopForm
    /// 石印用的石料。
    var stone: ChopSkin
    /// 能升级的有三档，不能升级的只有石印一档。
    var faces: [Face]
    /// 边款，从右往左一列列刻。用繁体：宋体的字库里没有几个简化字，刻在石头上也更像样。
    var note: [String]

    var grades: [ChopGrade] { Array(ChopGrade.allCases.prefix(faces.count)) }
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
    /// 先看样子的三枚。日期是举例。
    static let samples = [
        ChopDesign(
            id: "days", category: "坚持", form: .tile, stone: .qingtian,
            faces: [
                Face(name: "七日", rule: "连续 7 天，每天至少烧完一炉", text: "七日", isRed: false),
                Face(name: "三旬", rule: "连续 30 天，每天至少烧完一炉", text: "三旬", isRed: true),
                Face(name: "百日", rule: "连续 100 天，每天至少烧完一炉", text: "百日", isRed: false),
            ],
            note: ["二〇二七年一月二日", "蓮花一爐二十五分"]
        ),
        ChopDesign(
            id: "month.8", category: "月令", form: .blossom, stone: .furong,
            faces: [
                Face(name: "桂月", rule: "8 月烧完 3 种不同的图案", text: "桂月", isRed: true),
                Face(name: "桂月", rule: "8 月烧完 5 种不同的图案", text: "桂月", isRed: true),
                Face(name: "桂月", rule: "8 月烧完 8 种不同的图案", text: "桂月", isRed: true),
            ],
            note: ["二〇二七年桂月", "八樣"]
        ),
        ChopDesign(
            id: "festival.newyear", category: "节令", form: .boulder, stone: .jixue,
            faces: [Face(name: "元旦", rule: "12 月 31 日到 1 月 1 日之间烧完一炉", text: "元旦", isRed: false)],
            note: ["二〇二七年元旦", "祥雲一爐"]
        ),
    ]
}
