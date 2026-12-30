import SwiftData
import SwiftUI

@main
struct XiangZhuanApp: App {
    private let container: ModelContainer
    @State private var focus: FocusModel

    init() {
        if AppVersion.isBeta { BetaTester.mark() }
        // 记录库打不开（比如磁盘满）时退回内存库：App 照常能用，只是这次的记录不会保存，首页会说明。
        let isFake = Self.fakeRecords > 0
        let saved = isFake || Self.isStoreBroken ? nil : try? ModelContainer(for: FocusRecord.self, ChopRecord.self, TagRecord.self)
        let container = saved ?? (try! ModelContainer(for: FocusRecord.self, ChopRecord.self, TagRecord.self, configurations: .init(isStoredInMemoryOnly: true)))
        #if DEBUG
        if isFake { RecordStore(context: container.mainContext).fake(days: Self.fakeRecords) }
        #endif
        self.container = container
        let focus = FocusModel(records: container.mainContext)
        if saved == nil, !isFake { focus.recordProblem = .cannotOpen }
        _focus = State(initialValue: focus)
    }

    /// 调试时用 `-fakeRecords 40` 假装过去 40 天每天都烧过香。只放在内存里，不碰真的记录。
    private static var fakeRecords: Int {
        #if DEBUG
        UserDefaults.standard.integer(forKey: "fakeRecords")
        #else
        0
        #endif
    }

    /// 调试时用 `-brokenStore 1` 假装记录库打不开。
    private static var isStoreBroken: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "brokenStore")
        #else
        false
        #endif
    }

    var body: some Scene {
        WindowGroup {
            content
                .environment(focus)
                .preferredColorScheme(.dark)
        }
        .modelContainer(container)
    }

    @ViewBuilder private var content: some View {
        #if DEBUG
        if ChopPreview.request != nil { ChopPreview(scene: focus.scene) } else { ContentView() }
        #else
        ContentView()
        #endif
    }
}
