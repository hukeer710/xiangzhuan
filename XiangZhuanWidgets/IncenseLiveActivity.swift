import ActivityKit
import SwiftUI
import WidgetKit

/// 燃烧时显示在锁屏和灵动岛上的实时活动。
struct IncenseLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: IncenseActivityAttributes.self) { context in
            LockScreenView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Color(red: 0.09, green: 0.07, blue: 0.06).opacity(0.92))
                .activitySystemActionForegroundColor(.orange)
        } dynamicIsland: { context in
            let shown = Shown(context.state, isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(shown.title, systemImage: shown.symbol)
                        .font(.headline)
                        .foregroundStyle(shown.tint)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimerText(state: context.state, shown: shown)
                        .font(.title2.monospacedDigit().weight(.semibold))
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        BurnBar(state: context.state, shown: shown)
                        Text(shown.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: shown.symbol)
                    .foregroundStyle(shown.tint)
            } compactTrailing: {
                TimerText(state: context.state, shown: shown)
                    .monospacedDigit()
                    .frame(maxWidth: 52)
                    .foregroundStyle(shown.tint)
            } minimal: {
                Image(systemName: shown.symbol)
                    .foregroundStyle(shown.tint)
            }
            .keylineTint(.orange)
        }
    }
}

/// 根据状态决定显示什么。时间到了（isStale）还没收到更新时，按"烧完了"显示。
private struct Shown {
    enum Kind { case burning, away, completed, extinguished }
    var kind: Kind

    init(_ state: IncenseActivityAttributes.ContentState, isStale: Bool) {
        switch state.status {
        case .burning: kind = isStale ? .completed : .burning
        case .away: kind = isStale ? .extinguished : .away
        case .completed: kind = .completed
        case .extinguished: kind = .extinguished
        }
    }

    var title: String {
        switch kind {
        case .burning: "香在烧"
        case .away: "香快灭了"
        case .completed: "一炉香烧完了"
        case .extinguished: "香灭了"
        }
    }

    var subtitle: String {
        switch kind {
        case .burning: "放下手机，静一静"
        case .away: "回到香篆，香还能接着烧"
        case .completed: "起来走走，喝口水"
        case .extinguished: "离开太久，下次再来"
        }
    }

    var symbol: String {
        switch kind {
        case .burning, .away: "flame.fill"
        case .completed: "checkmark.circle.fill"
        case .extinguished: "smoke.fill"
        }
    }

    var tint: Color {
        switch kind {
        case .burning, .completed: .orange
        case .away: .red
        case .extinguished: .secondary
        }
    }

    var isLive: Bool { kind == .burning || kind == .away }
}

private extension IncenseActivityAttributes.ContentState {
    /// 结束的时刻。没收到最终结果（过期了）时：切走状态按宽限期结束算，燃烧状态按计划结束算。
    var finishedAt: Date {
        endedAt ?? (status == .away ? graceEndsAt : nil) ?? endsAt
    }
}

/// 倒计时：燃烧时倒数剩余时间，切走时倒数宽限期；结束后显示实际烧了多久。
private struct TimerText: View {
    var state: IncenseActivityAttributes.ContentState
    var shown: Shown

    var body: some View {
        switch shown.kind {
        case .burning:
            Text(timerInterval: state.startedAt...state.endsAt, countsDown: true)
                .multilineTextAlignment(.trailing)
        case .away:
            // 起点用点燃时刻而不是现在：宽限期刚过时重画，"现在"会晚于终点，区间颠倒会崩溃。
            Text(timerInterval: state.startedAt...(state.graceEndsAt ?? state.endsAt), countsDown: true)
                .multilineTextAlignment(.trailing)
        case .completed, .extinguished:
            let seconds = max(Int(state.finishedAt.timeIntervalSince(state.startedAt)), 0)
            Text(seconds < 60 ? "\(seconds) 秒" : "\(seconds / 60) 分钟")
                .multilineTextAlignment(.trailing)
        }
    }
}

/// 进度条：表示这炉香烧了多少。
private struct BurnBar: View {
    var state: IncenseActivityAttributes.ContentState
    var shown: Shown

    var body: some View {
        if shown.isLive {
            ProgressView(timerInterval: state.startedAt...state.endsAt, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(shown.tint)
        } else {
            let total = state.endsAt.timeIntervalSince(state.startedAt)
            let burned = state.finishedAt.timeIntervalSince(state.startedAt)
            ProgressView(value: total > 0 ? min(burned / total, 1) : 1)
                .tint(shown.tint)
        }
    }
}

private struct LockScreenView: View {
    var state: IncenseActivityAttributes.ContentState
    var isStale: Bool

    var body: some View {
        let shown = Shown(state, isStale: isStale)
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: shown.symbol)
                    .font(.title2)
                    .foregroundStyle(shown.tint)
                    .frame(width: 40, height: 40)
                    .background(shown.tint.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(shown.title).font(.headline)
                    Text(shown.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TimerText(state: state, shown: shown)
                    .font(.title.monospacedDigit().weight(.semibold))
                    .foregroundStyle(shown.kind == .away ? .red : .primary)
                    .frame(maxWidth: 110, alignment: .trailing)
            }
            BurnBar(state: state, shown: shown)
        }
        .padding(16)
        .foregroundStyle(.white)
    }
}

#Preview("燃烧中", as: .content, using: IncenseActivityAttributes()) {
    IncenseLiveActivity()
} contentStates: {
    IncenseActivityAttributes.ContentState(status: .burning, startedAt: .now - 300, endsAt: .now + 1200)
    IncenseActivityAttributes.ContentState(status: .away, startedAt: .now - 300, endsAt: .now + 1200, graceEndsAt: .now + 8)
    IncenseActivityAttributes.ContentState(status: .completed, startedAt: .now - 1500, endsAt: .now, endedAt: .now)
}
