import ActivityKit
import Foundation

/// 锁屏和灵动岛上的实时活动：App 和小组件扩展共用这份数据格式。
///
/// 只传时间点，倒计时和进度条由系统按时间自己画：
/// App 被挂起后不用再更新，锁屏上的数字照样在走。
struct IncenseActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Status: String, Codable, Hashable {
            /// 香在烧（锁屏也算）。
            case burning
            /// 切到了别的 App，宽限期在倒数。
            case away
            case completed
            case extinguished
        }

        var status: Status
        var startedAt: Date
        var endsAt: Date
        /// 切走时宽限期到什么时候结束。只在 `away` 时有值。
        var graceEndsAt: Date?
        /// 烧完或熄灭的时刻。
        var endedAt: Date?
    }
}
