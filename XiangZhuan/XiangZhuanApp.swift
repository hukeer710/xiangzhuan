import SwiftData
import SwiftUI

@main
struct XiangZhuanApp: App {
    private let container: ModelContainer
    @State private var focus: FocusModel

    init() {
        // 记录库打不开（比如磁盘满）时退回内存库：App 照常能用，只是这次的记录不会保存。
        let container = (try? ModelContainer(for: FocusRecord.self))
            ?? (try! ModelContainer(for: FocusRecord.self, configurations: .init(isStoredInMemoryOnly: true)))
        self.container = container
        _focus = State(initialValue: FocusModel(records: container.mainContext))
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
        if ChopSamples.request != nil { ChopSamples(scene: focus.scene) } else { ContentView() }
        #else
        ContentView()
        #endif
    }
}
