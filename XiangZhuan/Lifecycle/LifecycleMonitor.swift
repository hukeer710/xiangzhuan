import UIKit

/// 把系统的前后台和锁屏通知翻译成四个事件：切走、锁屏、回来、被划掉。
///
/// 每个事件都带上通知到达时的时间点。判断逻辑全部在 FocusEngine 里，这里只负责转发。
@MainActor
final class LifecycleMonitor {
    struct Handlers {
        /// 进入后台。`screenLocked` 为 true 表示此刻已经锁屏。
        var didEnterBackground: (_ now: Date, _ screenLocked: Bool) -> Void
        /// 系统锁上了加密数据，说明已经锁屏。比真正锁屏晚约 `lockSignalDelay` 秒。
        var didLock: (_ now: Date) -> Void
        /// 回到前台。
        var didBecomeActive: (_ now: Date) -> Void
        /// 被人从多任务里划掉，马上就没了。App 要是已经被系统挂起，收不到这个。
        var willTerminate: () -> Void
    }

    /// 系统锁屏后多久才锁上加密数据。iPhone 17 Pro Max（iOS 27.2）上量到 10.2 秒。
    static let lockSignalDelay: TimeInterval = 10.3
    /// 按侧边键时，失去焦点和进后台几乎同时发生（真机量到 0.00 秒）；
    /// 上滑回桌面要等动画走完（量到 0.78 秒）。间隔小于这个数就是锁屏。
    private static let lockGap: TimeInterval = 0.15
    static var isDataLocked: Bool { !UIApplication.shared.isProtectedDataAvailable }

    private var resignedAt: Date?

    /// 监听随 App 存活，不需要移除。
    private var tokens: [NSObjectProtocol] = []

    init(handlers: Handlers) {
        let center = NotificationCenter.default
        func observe(_ name: Notification.Name, _ body: @escaping @MainActor (Date) -> Void) -> NSObjectProtocol {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                let now = Date.now
                MainActor.assumeIsolated { body(now) }
            }
        }
        tokens = [
            observe(UIApplication.willResignActiveNotification) { [weak self] now in self?.resignedAt = now },
            observe(UIApplication.didEnterBackgroundNotification) { [weak self] now in
                let gap = self?.resignedAt.map { now.timeIntervalSince($0) } ?? .infinity
                handlers.didEnterBackground(now, gap < Self.lockGap || Self.isDataLocked)
            },
            observe(UIApplication.protectedDataWillBecomeUnavailableNotification) { now in
                handlers.didLock(now)
            },
            observe(UIApplication.didBecomeActiveNotification) { now in
                handlers.didBecomeActive(now)
            },
            observe(UIApplication.willTerminateNotification) { _ in handlers.willTerminate() },
        ]
    }
}
