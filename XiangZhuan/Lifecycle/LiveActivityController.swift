import ActivityKit
import FocusEngine
import Foundation
import UIKit

/// 把专注状态同步到锁屏和灵动岛的实时活动。
///
/// - 点燃时开启（只能在前台开启，点燃时 App 一定在前台）
/// - 切走、回来时更新；锁屏不更新，系统自己倒数
/// - 烧完或熄灭时显示结果，10 分钟后自动消失
/// - 回到空闲或开始打香篆时立刻移除
@MainActor
final class LiveActivityController {
    typealias State = IncenseActivityAttributes.ContentState

    /// App 被杀掉后重开，接着管上次留下的活动。
    private var activity: Activity<IncenseActivityAttributes>? = Activity<IncenseActivityAttributes>.activities.first

    /// 烧完、熄灭后的结果在锁屏上留多久。
    private let resultLingers: TimeInterval = 10 * 60

    func sync(_ phase: FocusPhase, gracePeriod: TimeInterval) {
        switch phase {
        case let .burning(start, end):
            let state = State(status: .burning, startedAt: start, endsAt: end)
            // 过了结束时间还没收到更新（App 被挂起），锁屏按"烧完了"显示。
            show(state, staleAt: end)

        case let .away(start, end, left):
            let graceEnds = left + gracePeriod
            let state = State(status: .away, startedAt: start, endsAt: end, graceEndsAt: graceEnds)
            show(state, staleAt: min(graceEnds, end))

        case let .completed(result):
            finish(State(status: .completed, startedAt: result.startedAt, endsAt: result.startedAt + result.plannedDuration, endedAt: result.endedAt))

        case let .extinguished(result):
            finish(State(status: .extinguished, startedAt: result.startedAt, endsAt: result.startedAt + result.plannedDuration, endedAt: result.endedAt))

        case .idle, .ritual:
            endAll()
        }
    }

    private func show(_ state: State, staleAt: Date) {
        let content = ActivityContent(state: state, staleDate: staleAt)
        if let activity, activity.activityState == .active {
            let id = activity.id
            runKeepingAppAwake { await Self.update(id, content) }
            return
        }
        // 上一炉留在锁屏上的结果先撤掉，再开新的。
        endAll()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(attributes: IncenseActivityAttributes(), content: content)
    }

    private func finish(_ state: State) {
        guard let activity else { return }
        self.activity = nil
        let content = ActivityContent(state: state, staleDate: nil)
        let policy = ActivityUIDismissalPolicy.after(.now + resultLingers)
        let id = activity.id
        runKeepingAppAwake { await Self.end(id, content, policy) }
    }

    private func endAll() {
        activity = nil
        for id in Activity<IncenseActivityAttributes>.activities.map(\.id) {
            runKeepingAppAwake { await Self.end(id, nil, .immediate) }
        }
    }

    /// App 马上要没了：当场撤掉，等系统收下再走。不撤的话，锁屏上会一直数到烧完。
    func endBeforeExit() {
        activity = nil
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for id in Activity<IncenseActivityAttributes>.activities.map(\.id) { await Self.end(id, nil, .immediate) }
            done.signal()
        }
        // 系统只留几秒，等太久会被直接杀掉。
        _ = done.wait(timeout: .now() + 2)
    }

    /// 更新是异步的。香在后台熄灭时，App 紧接着就会被挂起，
    /// 所以先申请一小段后台时间，等更新发出去再交还，否则锁屏上会停在旧状态。
    private func runKeepingAppAwake(_ work: @escaping @Sendable () async -> Void) {
        let task = UIApplication.shared.beginBackgroundTask(withName: "live-activity", expirationHandler: nil)
        Task.detached {
            await work()
            await MainActor.run { UIApplication.shared.endBackgroundTask(task) }
        }
    }

    // Activity 不是 Sendable，不能从主线程交给别的任务。
    // 所以只传 id，在后台任务里重新取出来再更新或结束。

    private nonisolated static func update(_ id: String, _ content: ActivityContent<State>) async {
        await Activity<IncenseActivityAttributes>.activities.first { $0.id == id }?.update(content)
    }

    private nonisolated static func end(_ id: String, _ content: ActivityContent<State>?, _ policy: ActivityUIDismissalPolicy) async {
        await Activity<IncenseActivityAttributes>.activities.first { $0.id == id }?.end(content, dismissalPolicy: policy)
    }
}
