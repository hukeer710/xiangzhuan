#if DEBUG
import SwiftUI
import FocusEngine

/// 只看一枚印章，拍照片和调样子用。只在调试版里有，用启动参数 `-chopPreview` 打开。
///
/// 例：`-chopPreview "days 2 face"` 百日玉印，印面朝人；`-chopPreview "days blank"` 没刻字的石料。
/// 有日子的也一样：`month.8 1`、`festival.newyear 0 note`。
struct ChopPreview: View {
    static let request = UserDefaults.standard.string(forKey: "chopPreview")

    let scene: IncenseScene
    @State private var stage = ChopStage(isPhoto: true)

    var body: some View {
        let words = (Self.request ?? "").split(separator: " ").map(String.init)
        if let exhibit = Self.exhibit(words) {
            ChopStageView(exhibit: exhibit, stage: stage, scene: scene)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)
                .ignoresSafeArea()
                .task {
                    guard words.contains("face") else { return }
                    try? await Task.sleep(for: .seconds(0.5))
                    stage.turnOver(true)
                }
        }
    }

    private static func exhibit(_ words: [String]) -> ChopExhibit? {
        guard let id = words.first else { return nil }
        let level = words.compactMap(Int.init).first ?? 0, grade = ChopGrade(rawValue: level) ?? .stone
        guard let chop = ChopBook.chop(id: id) else { return nil }
        if words.contains("blank") { return ChopExhibit(blank: chop) }
        // 照片上不写日期：每个人得到的日子不一样。
        guard words.contains("note") else { return ChopExhibit(id: id, design: ChopDesign(chop), grade: grade, note: []) }
        let date = Calendar.current.date(from: DateComponents(year: 2027, month: 11, day: 25))!
        return ChopExhibit(EarnedChop(chopID: id, level: level, occasion: chop.category.isDated ? "2027" : "", date: date, mold: "mold.baoxiang", duration: 115 * 60))
    }
}
#endif
