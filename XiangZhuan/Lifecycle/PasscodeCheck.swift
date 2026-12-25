import LocalAuthentication

enum PasscodeCheck {
    /// 手机有没有设锁屏密码。只查询，不会弹出验证。
    ///
    /// 没设密码时系统不发锁屏信号，锁屏会被当成切走，需要提前告诉用户。
    static var isPasscodeSet: Bool {
        var error: NSError?
        let ok = LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        if let error, error.code == LAError.passcodeNotSet.rawValue { return false }
        return ok
    }
}
