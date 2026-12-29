import UIKit

@MainActor enum AppVersion {
    /// 例如 0.2（1）。数字在 `Config/Version.xcconfig` 里改。
    static var current: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "")（\(info?["CFBundleVersion"] as? String ?? "")）"
    }

    /// 新建一条反馈，先写好版本、机型和系统，提交前都看得到。
    static var feedback: URL {
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let body = "\n\n---\n版本 \(current)，\(model)，iOS \(UIDevice.current.systemVersion)"
        return URL(string: "https://github.com/hukeer710/xiangzhuan/issues/new")!.appending(queryItems: [.init(name: "body", value: body)])
    }
}
