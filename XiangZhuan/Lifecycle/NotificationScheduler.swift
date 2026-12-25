import UserNotifications

/// 本地通知：切走时的"快回来"警告、香灭了、烧完了。
struct NotificationScheduler {
    private enum ID {
        static let warning = "incense.warning"
        static let completion = "incense.completion"
        static let extinguished = "incense.extinguished"
    }

    private var center: UNUserNotificationCenter { .current() }

    func requestAuthorization() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// 切走后马上提醒。`secondsLeft` 是宽限期剩下的秒数。
    func scheduleWarning(secondsLeft: Int) {
        add(id: ID.warning, title: "香快灭了", body: "\(secondsLeft) 秒内回来，香还能继续烧。", after: 1)
    }

    func cancelWarning() { cancel(ID.warning) }

    func scheduleCompletion(at date: Date) {
        add(id: ID.completion, title: "一炉香烧完了", body: "这次专注完成了。", after: date.timeIntervalSinceNow)
    }

    func cancelCompletion() { cancel(ID.completion) }

    func notifyExtinguished() {
        add(id: ID.extinguished, title: "香灭了", body: "离开超过 10 秒，这炉香熄灭了。", after: 1)
    }

    func cancelAll() {
        center.removePendingNotificationRequests(withIdentifiers: [ID.warning, ID.completion])
    }

    private func add(id: String, title: String, body: String, after seconds: TimeInterval) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    private func cancel(_ id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }
}
