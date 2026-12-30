import Foundation
import Security

/// 内测的人正式上架以后送永久会员，靠内测版留在钥匙串里的这个标记认出来。
/// 钥匙串不跟着 App 一起删，开了 iCloud 钥匙串的换手机也会带过去。
/// `service` 和 `account` 发出去以后不能改，改了就认不出已经参加内测的人。
enum BetaTester {
    private static let service = "app.slowember.beta-tester"
    private static let account = "tester"

    /// 每次启动都写一遍，已经有了就不会再写，所以记的是第一次打开内测版的时间。
    static func mark() {
        SecItemAdd([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecAttrSynchronizable: true,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData: Data(Date.now.ISO8601Format().utf8),
        ] as CFDictionary, nil)
    }
}
