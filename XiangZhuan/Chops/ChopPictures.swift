import FocusEngine
import SwiftUI
import UIKit

extension Color {
    /// 按钮和进度条的黄铜色，整个 App 一样。
    static let brass = Color(red: 0.80, green: 0.52, blue: 0.25)
    /// 印泥的朱红。只用来画印文，文字和按钮不用。
    static let cinnabar = Color(red: 0.72, green: 0.22, blue: 0.16)
    /// 宣纸。
    static let xuan = Color(red: 0.90, green: 0.86, blue: 0.78)
}

/// 一枚印章的照片：得到了的，刻好的印章旁边盖着印文；没得到的，一块石料或者合着的锦盒。
/// 用 `Tools/shoot_chops.sh` 拍好放在 `Thumbnails` 里，列表里不用现画立体的。
struct ChopPhoto: View {
    var chop: Chop
    /// 得到的是第几档；nil 是还没得到。
    var level: Int?
    /// 再次得到的那一枚。石头和第一次的不同，提前拍的照片对不上，要现拍。
    var again: EarnedChop?
    @Environment(FocusModel.self) private var focus
    @State private var fresh: (id: String, image: UIImage)?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let fresh, fresh.id == again?.id {
                    Image(uiImage: fresh.image).resizable().scaledToFill()
                } else if let image = UIImage.chopPhoto(level.map { "\(chop.id)_\($0)" } ?? "blank_\(chop.riddle == nil ? chop.id : "casket")") {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Color.xuan.opacity(0.2)
                }
            }
            .clipShape(.rect(cornerRadius: 14))
            .task(id: again?.id) {
                guard let again, let image = await ChopPhotographer.shared.photo(of: again, scene: focus.scene), !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.25)) { fresh = (again.id, image) }
            }
            .accessibilityHidden(true)
    }
}

private extension UIImage {
    static func chopPhoto(_ name: String) -> UIImage? {
        Bundle.main.url(forResource: "chop_\(name)", withExtension: "jpg").flatMap { UIImage(contentsOfFile: $0.path) }
    }
}

/// 平面的印文。
struct ChopPrint: View {
    var chop: Chop
    var level: Int
    var size: CGFloat
    @State private var image: CGImage?

    private static let cache = NSCache<NSString, CGImage>()

    var body: some View {
        Color.cinnabar
            .mask {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit().luminanceToAlpha()
                }
            }
            .frame(width: size, height: size)
            .task(id: "\(chop.id)/\(level)") {
                let key = "\(chop.id)/\(level)" as NSString
                if let ready = Self.cache.object(forKey: key) { image = ready; return }
                let design = ChopDesign(chop), face = design.face(ChopGrade(rawValue: level) ?? .stone)
                guard let made = await Task.detached(operation: { ChopCarving.impression(design.form, face, pixels: 256) }).value else { return }
                Self.cache.setObject(made, forKey: key)
                image = made
            }
            .accessibilityHidden(true)
    }
}

/// 印章的说法，几个页面共用。
enum ChopText {
    static func day(_ date: Date) -> String { date.formatted(.dateTime.year().month().day()) }

    /// 还没到的写哪天开始，正在过的写还剩几天。
    static func window(_ issue: ChopIssue, now: Date = ChopClock.now) -> String {
        let monthDay = Date.FormatStyle.dateTime.month().day()
        if now < issue.window.start { return issue.window.start.formatted(monthDay) }
        guard issue.isOpen(at: now) else { return "\(issue.occasion) 年" }
        let left = issue.daysLeft(at: now)
        return left == 1 ? "最后一天" : "还有 \(left) 天"
    }

    /// 升到这一档叫什么：常设的每档有自己的名字，月令印三档同名，说印材。
    static func rank(_ chop: Chop, _ level: Int) -> String {
        chop.category == .monthly ? ChopGrade(rawValue: level)?.name ?? "" : chop.levels[level].name
    }

    /// "23 / 100 炉"。只要做到一次的没有进度可写。
    static func progress(_ chop: Chop, _ level: Int, _ tally: [String: Int]) -> (done: Int, goal: Int, text: String)? {
        let goal = chop.levels[level].goal
        guard goal > 1, chop.riddle == nil else { return nil }
        let done = min(tally[chop.id] ?? 0, goal)
        return (done, goal, "\(done) / \(goal) \(chop.unit)")
    }
}

/// 印谱里的一格：常设的一枚，或者有日子的印章某一年的那一枚。
struct ChopSlot: Hashable, Identifiable {
    var chop: Chop
    /// 哪一年的。常设的是 nil。
    var occasion: String?
    var id: String { occasion.map { "\(chop.id)/\($0)" } ?? chop.id }

    init(_ chop: Chop, occasion: String? = nil) { (self.chop, self.occasion) = (chop, occasion) }
    init(_ issue: ChopIssue) { (chop, occasion) = (issue.chop, issue.occasion) }

    var issue: ChopIssue? { occasion.flatMap { ChopBook.issue(chop, occasion: $0) } }

    /// 眼前这一枚：这个月的月令印；正在过的节日，或者下一个还没得到的。
    static func current(_ category: ChopCategory, earned: Set<String>) -> ChopSlot? {
        switch category {
        case .monthly: ChopSlot(ChopBook.monthIssue(at: ChopClock.now))
        case .festival: ChopBook.festivalIssue(at: ChopClock.now, earned: earned).map(ChopSlot.init)
        default: nil
        }
    }
}

/// 同一枚印章得到过的记录，按得到的先后。
struct ChopHistory {
    var slot: ChopSlot
    var chop: Chop { slot.chop }
    var earned: [EarnedChop]

    init(_ slot: ChopSlot, _ records: [ChopRecord]) {
        self.slot = slot
        earned = records.map(\.earned).filter { $0.issueID == slot.id }.sorted { ($0.date, $0.level) < ($1.date, $1.level) }
    }

    /// 进度还数不数：过了日子的不会再动。
    var isLive: Bool { slot.issue?.isOpen(at: ChopClock.now) ?? true }

    /// 现在是第几档。
    var level: Int? { earned.map(\.level).max() }
    /// 还能往上升的那一档；到顶了是 nil。没得到过的就是第一档。
    var nextLevel: Int? {
        let next = level.map { $0 + 1 } ?? 0
        return next < chop.levels.count ? next : nil
    }
}
