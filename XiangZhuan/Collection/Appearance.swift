import FocusEngine
import IncenseGeometry
import SwiftUI

/// 一个 RGB 颜色，场景（UIKit）和界面（SwiftUI）都能用。
struct Tint: Equatable, Sendable {
    var r: Float, g: Float, b: Float
    var color: Color { Color(red: Double(r), green: Double(g), blue: Double(b)) }
    var uiColor: UIColor { UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1) }
}

// 下面每个枚举对应一类收藏品，名字就是收藏品 id 的后半截，第一个是默认款。

/// 炉子的款式。造型和材质在 `CenserModels` 里。
enum CenserStyle: String, CaseIterable, Sendable { case bo, qiaoer, li, ru, youer, gilt, jun }

/// 香粉的种类。名字对应贴图 `ember_xxx`。
enum PowderStyle: String, CaseIterable, Sendable {
    case cypress, sandal, agar, amber, jiangzhen
    /// 烟花篆、小羊篆自带的彩香，颜色见 `FestivePaint`。
    case fireworks, lamb

    /// 改颜色时要同步改 `Tools/bake_textures.py` 里的 POWDERS，再重做 ember 贴图。
    var tint: Tint {
        switch self {
        case .cypress: Tint(r: 0.49, g: 0.32, b: 0.20)
        case .sandal: Tint(r: 0.64, g: 0.31, b: 0.19)
        case .agar: Tint(r: 0.30, g: 0.205, b: 0.145)
        case .amber: Tint(r: 0.72, g: 0.45, b: 0.15)
        case .jiangzhen: Tint(r: 0.42, g: 0.17, b: 0.21)
        // 脚下散开的细粉，各种颜色混在一起。
        case .fireworks, .lamb: Tint(r: 0.86, g: 0.69, b: 0.58)
        }
    }

    /// 不是一种颜色，要照着哪张图上色。
    var paint: FestivePaint? {
        switch self {
        case .fireworks: .fireworks
        case .lamb: .lamb
        default: nil
        }
    }
    var isPainted: Bool { paint != nil }
}

/// 转盘。
enum TurntableStyle: String, CaseIterable, Sendable {
    case ebony, brass, luodian, marble, enamel, lotus
    /// 盘子有多沉。用力一拨再松手，乌木盘滑半圈，铜盘滑一圈，珐琅盘将近两圈。
    var glide: Float {
        switch self {
        case .ebony: 0.7
        case .brass: 1.2
        case .luodian: 1.4
        case .marble: 1.7
        case .enamel: 2.0
        case .lotus: 1.5
        }
    }
}

/// 香箸。
enum ChopsticksStyle: String, CaseIterable, Sendable {
    case plain, bamboo, ebony, twist, chain, jade
    /// 两根箸张得多开。
    var spread: Float {
        switch self {
        case .plain: 1
        case .bamboo: 1.45
        case .ebony: 1.6
        case .twist: 1.75
        case .chain: 1.95
        case .jade: 2.2
        }
    }
}

/// 灰押。
enum TamperStyle: String, CaseIterable, Sendable {
    case round, fan, begonia, lotus, celadon, ginkgo

    var blade: AshBed.Blade {
        switch self {
        case .round: .disc(radius: 0.020)
        case .fan: .fan(inner: 0, outer: 0.086, halfAngle: 0.27)
        case .begonia: .disc(radius: 0.025)
        case .lotus: .disc(radius: 0.030)
        case .celadon: .disc(radius: 0.0325)
        case .ginkgo: .fan(inner: 0, outer: 0.086, halfAngle: 0.36)
        }
    }

    /// 扇面一类：从炉心往外铺开，平时柄架在搁子上。
    var isFan: Bool { if case .fan = blade { true } else { false } }
}

/// 羽尘。
enum FeatherStyle: String, CaseIterable, Sendable {
    case goose, crane, brush, pheasant, peacock, whisk
    /// 一次往两边各带到多少弧度。
    var reach: Float {
        switch self {
        case .goose: 0.10
        case .crane: 0.15
        case .brush: 0.20
        case .pheasant: 0.30
        case .peacock: 0.42
        case .whisk: 0.60
        }
    }
}

/// 香匙。
enum SpoonStyle: String, CaseIterable, Sendable {
    case round, willow, bamboo, lotus, shell, gourd
    /// 一勺粉能撒多久（秒）。慢慢走一趟，莲花篆要 9 秒，双喜篆 22 秒，最大的 31 秒；手会走偏，要留富余。
    var capacity: Float {
        switch self {
        case .round: 24
        case .willow: 26
        case .bamboo: 32
        case .lotus: 48
        case .shell: 54
        case .gourd: 64
        }
    }
    /// 粉落下来散得多开（米）。
    var spill: Float {
        switch self {
        case .round: 0.0070
        case .willow: 0.0056
        case .bamboo: 0.0060
        case .lotus: 0.0080
        case .shell: 0.0076
        case .gourd: 0.0066
        }
    }
}

/// 香铲。
enum ShovelStyle: String, CaseIterable, Sendable {
    case axe, flat, leaf, ruyi, moon, bat
    /// 铲口宽度的一半（米）。
    var halfWidth: Float {
        switch self {
        case .axe: 0.0120
        case .flat: 0.0165
        case .leaf: 0.0185
        case .ruyi: 0.0205
        case .moon: 0.0220
        case .bat: 0.0245
        }
    }
}

/// 手边的六样工具。形状在 `ToolKit` 里，效果在 `RitualTable` 里，两边都看这一份。
struct ToolSet: Equatable, Sendable {
    var turntable = TurntableStyle.ebony
    var chopsticks = ChopsticksStyle.plain
    var tamper = TamperStyle.round
    var feather = FeatherStyle.goose
    var spoon = SpoonStyle.round
    var shovel = ShovelStyle.axe
}

/// 场景该用哪个炉、哪种香粉、哪块模具和哪套工具。由当前装备算出来。
struct SceneLook: Equatable, Sendable {
    var censer: CenserStyle
    var powder: PowderStyle
    var mold: SealPattern
    var tools: ToolSet

    init(_ loadout: Loadout) {
        censer = Appearance.style(loadout[.censer]) ?? .bo
        powder = Appearance.style(loadout[.incense]) ?? .cypress
        mold = Appearance.mold(loadout[.mold])
        tools = ToolSet(
            turntable: Appearance.style(loadout[.turntable]) ?? .ebony,
            chopsticks: Appearance.style(loadout[.chopsticks]) ?? .plain,
            tamper: Appearance.style(loadout[.tamper]) ?? .round,
            feather: Appearance.style(loadout[.feather]) ?? .goose,
            spoon: Appearance.style(loadout[.spoon]) ?? .round,
            shovel: Appearance.style(loadout[.shovel]) ?? .axe
        )
    }
}

/// 收藏品 id 和外观的对应。名字和解锁条件在 FocusEngine 的 `Catalog` 里。
enum Appearance {
    /// `censer.li` → `.li`
    static func style<S: RawRepresentable>(_ item: CollectionItem) -> S? where S.RawValue == String {
        item.id.split(separator: ".").last.flatMap { S(rawValue: String($0)) }
    }

    static func mold(_ item: CollectionItem) -> SealPattern { style(item) ?? .lian }
}

/// 篆模用什么铜打的。一看颜色就知道是哪一档。
enum MoldMetal: Int, Sendable {
    /// 黄铜：一开始就有的基础款，和节日里开放的。
    case brass
    /// 白铜：基础款烧熟了得来的。
    case silver
    /// 乌铜镶银：再往上一档。近黑的铜面，什么颜色的香粉落上去都看得清。
    case black

    var title: String {
        switch self {
        case .brass: "黄铜"
        case .silver: "白铜"
        case .black: "乌铜"
        }
    }
}

extension SealPattern {
    var metal: MoldMetal {
        switch self {
        case .yun, .ruyi, .lian, .mei, .shou, .fu, .yang, .yanhua: .brass
        case .hulu, .tong, .shidi, .xi, .lu, .baike: .silver
        case .tao, .xing, .shan, .die, .ju, .bianfu, .haishui, .xue, .huiwen, .pan, .baoxiang, .wugeng, .xinggui: .black
        }
    }
}
