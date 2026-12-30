import MessageUI
import UIKit

@MainActor enum AppVersion {
    /// 例如 0.2（1）。数字在 `Config/Version.xcconfig` 里改。
    static var current: String { "\(info("CFBundleShortVersionString"))（\(info("CFBundleVersion"))）" }

    /// 1.0 之前只在 TestFlight 上，App Store 里还没有页面可以打开。
    static var isBeta: Bool { info("CFBundleShortVersionString").hasPrefix("0.") }

    /// App Store 上写评论的页面。
    static let review = URL(string: "https://apps.apple.com/app/id6853897886?action=write-review")!

    /// 收反馈的邮箱，谁都看得到。
    static let email = "silvslowember@gmail.com"

    /// 查问题要用的：版本、机型和系统。
    static var device: String {
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return "版本 \(current)，\(model)，iOS \(UIDevice.current.systemVersion)"
    }

    /// 写给我们的邮件，末尾写好了版本和机型，发之前都看得到。系统自带的"邮件"没设账号就是 nil。
    static var feedback: URL? {
        guard MFMailComposeViewController.canSendMail() else { return nil }
        var mail = URLComponents()
        mail.scheme = "mailto"
        mail.path = email
        mail.queryItems = [.init(name: "subject", value: "思缕反馈"), .init(name: "body", value: "\n\n---\n\(device)")]
        return mail.url
    }

    private static func info(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
    }
}
