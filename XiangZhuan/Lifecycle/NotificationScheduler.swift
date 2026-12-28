import UserNotifications

/// 本地通知：切走时的"快回来"警告、香灭了、烧完了。
struct NotificationScheduler {
    private enum ID {
        static let warning = "incense.warning"
        static let completion = "incense.completion"
        static let extinguished = "incense.extinguished"
    }

    private var center: UNUserNotificationCenter { .current() }

    /// 刚切走的那一刻，系统还当 App 在前台，不说一声就会把横幅压掉。
    private final class Presenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
        func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
            // 别的提醒在前台时不用弹，画面上都看得到。
            notification.request.identifier == ID.warning ? [.banner, .list, .sound] : []
        }
    }
    /// 系统不会留着它，要自己留着。
    private let presenter = Presenter()

    init() { center.delegate = presenter }

    func requestAuthorization() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// 一切走就提醒。不写还剩几秒，只写一共几秒：通知里的数字不会走，弹出来就已经不准了；会走的倒计时在灵动岛和锁屏上。
    func warnNow() {
        add(id: ID.warning, title: "香快灭了", body: "离开满 15 秒就会熄灭，现在回来还能接着烧。", after: nil)
    }

    func cancelWarning() { cancel(ID.warning) }

    func scheduleCompletion(at date: Date) {
        add(id: ID.completion, title: "一炉香烧完了", body: "这次专注完成了。", after: date.timeIntervalSinceNow)
    }

    func cancelCompletion() { cancel(ID.completion) }

    func notifyExtinguished() {
        add(id: ID.extinguished, title: "香灭了", body: "离开超过 15 秒，这炉香熄灭了。", after: 1)
    }

    func cancelAll() {
        center.removePendingNotificationRequests(withIdentifiers: [ID.warning, ID.completion])
    }

    private func add(id: String, title: String, body: String, after seconds: TimeInterval?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        // 不给时间就是立刻弹。
        let trigger = seconds.map { UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0), repeats: false) }
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    private func cancel(_ id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }
}
