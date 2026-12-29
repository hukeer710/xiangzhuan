/// 香燃烧时的背景声。名字就是声音文件名，第一个是默认的。
nonisolated enum BackgroundSound: String, CaseIterable, Sendable {
    case burn, rain, stream, bamboo, crickets, noise
    /// 打香篆的声音还在，香燃烧时安静。
    case none

    var name: String {
        switch self {
        case .burn: "燃香"
        case .rain: "林中雨"
        case .stream: "溪流"
        case .bamboo: "竹林"
        case .crickets: "夏虫"
        case .noise: "白噪音"
        case .none: "无"
        }
    }
}
