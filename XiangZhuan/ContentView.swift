import FocusEngine
import SwiftData
import SwiftUI

/// 主界面：3D 香炉在上，状态和按钮在下。
struct ContentView: View {
    @Environment(FocusModel.self) private var focus
    @AppStorage("didShowPasscodeHint") private var didShowPasscodeHint = false
    @State private var showPasscodeHint = false
    /// 左上角的几个入口打开了。
    @State private var isMenuOpen = false
    @State private var showRecords = false
    @State private var showCollection = false
    @State private var showBook = false
    @State private var showSettings = false
    @AppStorage("guideStage") private var guide = GuideStage.ritual
    /// 得到了还没看过的印章：有的话，印谱的按钮上亮一个红点。
    @Query(filter: #Predicate<ChopRecord> { !$0.isSeen }) private var unseenChops: [ChopRecord]
    @State private var awards: ChopAwards?
    /// 场景加载好了。
    @State private var isReady = false
    /// 加载画面让开了。
    @State private var isOpen = false
    @Environment(\.scenePhase) private var scenePhase
    /// 整个屏幕的高度，和上下两组控件的边界（屏幕坐标）。
    @State private var screenHeight: CGFloat = 0
    @State private var topBarEnd: CGFloat = 0
    @State private var panelStart: CGFloat = 0

    var body: some View {
        home
        .overlay { if isGuiding { guideLayer } }
        .logoLoading(until: isReady, isOpen: $isOpen)
        .statusBarHidden(!isOpen)
        .onChange(of: focus.phase) { _, phase in
            if isGuiding {
                if case .burning = phase { guide = .finished }
                return
            }
            // 第一次打香篆时，如果手机没设锁屏密码，提前说明锁屏会让香熄灭。
            if phase == .ritual, !didShowPasscodeHint, !PasscodeCheck.isPasscodeSet {
                showPasscodeHint = true
                didShowPasscodeHint = true
            }
        }
        .tint(.brass)
        .sheet(isPresented: $showRecords) { RecordsView() }
        .fullScreenCover(isPresented: $showCollection) { CollectionView() }
        .sheet(isPresented: $showBook) { ChopBookView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        // 有的印章跟着日子走，回到 App 时重算一次，红点才不会晚。
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { focus.reviewChops() } else { focus.stopTryingSound() }
        }
        // 开着 App 过了零点，节日可能刚开始或刚结束。
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in focus.reviewChops() }
        .fullScreenCover(item: $awards) { awards in
            ChopAwardView(awards: awards) {
                focus.markChopsSeen()
                self.awards = nil
            }
        }
        // 先让人看到平时烧完的画面，再盖印。锁屏时烧完的，等回来了再说。
        .task(id: scenePhase == .active && !isMenuOpen ? focus.newChops : []) {
            guard !focus.newChops.isEmpty, scenePhase == .active else { return }
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled, !isMenuOpen, !showRecords, !showCollection, !showBook, !showSettings else { return }
            awards = ChopAwards(focus.newChops)
        }
        .modifier(RecordAlert(isOpen: isOpen))
        .alert("这台手机没有设置锁屏密码", isPresented: $showPasscodeHint) {
            Button("知道了") {}
        } message: {
            Text("燃烧时屏幕会保持常亮。没有锁屏密码时，App 无法区分锁屏和离开，锁屏超过 15 秒香也会熄灭。")
        }
    }

    /// 还没亲手点燃过第一炉，打香篆时要示范。以前就在用的人不用看。
    private var isGuiding: Bool { isOpen && !hidesInterface && guide != .finished && focus.isNewcomer }

    /// 香炉、文字和按钮。
    private var home: some View {
        // 每秒刷新一次；进度和剩余时间都由当前时间算出来。
        // 起点必须固定：写成 `.now` 会在每次重绘时重建计时，造成刷新循环。
        TimelineView(.periodic(from: .distantPast, by: 1)) { context in
            let now = context.date
            VStack(spacing: 20) {
                Spacer()
                VStack(spacing: Gap.group) {
                    if focus.phase == .idle { MoldPicker() } else { status(at: now) }
                    // 烧着的时候没有按钮，只有倒计时。
                    if !isBurning { controls.frame(minHeight: 50) }
                }
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { panelStart = $0 }
            }
            .padding(.bottom, isBurning ? burningFoot : Gap.block)
            .frame(maxWidth: .infinity)
            .background { textScrim }
            .opacity(hidesInterface ? 0 : 1)
            // 场景铺满整个屏幕，文字和按钮浮在上面。
            .background { desk(at: now) }
            .overlay(alignment: .topTrailing) { if !hidesInterface { soundToggle } }
            .overlay(alignment: .top) { if !hidesInterface, focus.phase == .idle { purpose } }
            .overlay(alignment: .topLeading) { if !hidesInterface { topButtons } }
            .onChange(of: now) { _, newValue in focus.tick(at: newValue) }
        }
    }

    /// 桌面和香炉，铺满整个屏幕。
    private func desk(at now: Date) -> some View {
        IncenseSceneView(
            state: sceneState(at: now),
            scene: focus.scene,
            controls: EdgeInsets(top: topBarEnd, leading: 0, bottom: max(screenHeight - panelStart, 0), trailing: 0),
            onTouch: focus.phase == .ritual ? { focus.ritualTouch($0) } : nil,
            isCovered: isTalking,
            onReady: { isReady = true }
        )
        .background(Color("LaunchBackground"))
        .ignoresSafeArea()
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { screenHeight = $0 }
    }

    /// 引导正在讲规则，炉子不接触摸。
    private var isTalking: Bool { isGuiding && GuideLayer.isTalking(guide, focus) }

    private var guideLayer: some View {
        GuideLayer(stage: $guide, panelStart: panelStart) {
            // 有没有锁屏密码，引导里已经一起说了。
            didShowPasscodeHint = true
            focus.requestNotifications()
        }
    }

    private var hidesInterface: Bool {
        #if DEBUG
        ScenePreview.isClean
        #else
        false
        #endif
    }

    /// 香烧着时倒计时下面留多少：紧跟在香炉下面，不落到屏幕底边。34 是大屏底部安全区的高度。
    private var burningFoot: CGFloat { max(screenHeight * 0.2 - 34, Gap.block) }

    /// 这一刻在做什么：大字一行，说明一行。
    private func status(at now: Date) -> some View {
        VStack(spacing: Gap.pair) {
            // 倒计时是这一页最要紧的，步骤名和结果小一级。
            if isBurning {
                // 系统字号开到最大时，三位数的分钟会碰到声音按钮，所以放大有个上限。
                Countdown(text: statusText(at: now)).dynamicTypeSize(...DynamicTypeSize.accessibility1)
            } else {
                Text(statusText(at: now)).font(.title2.bold()).inked(22)
            }
            switch focus.phase {
            case .ritual:
                Text(guidance)
                    .font(TextLevel.note.font)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(focus.isSpoonEmpty ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .contentTransition(.opacity)
                    .inked(15)
            case .burning, .away: Text("香在烧，别玩手机").textLevel(.note)
            case .completed: unlockNote
            case .idle, .extinguished: EmptyView()
            }
        }
    }

    @ViewBuilder private var controls: some View {
        switch focus.phase {
        case .idle:
            Button("开始") { focus.beginRitual() }
                .fontWeight(.semibold)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        case .ritual:
            // 下面的按钮比字高出一截（好点中），这一截也算在间距里。
            VStack(spacing: Gap.block - 14) {
                RitualSteps(ritual: focus.ritual)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Self.title(for: focus.ritual.step))
                    .accessibilityValue("第 \(focus.ritual.step.rawValue + 1) 步，共 \(Ritual.Step.handmade.count) 步")
                    .accessibilityAction(named: "完成这一步") { focus.completeStepForVoiceOver() }
                HStack(spacing: 4) {
                    Button(role: .cancel) { focus.cancelRitual() } label: { Self.wideLabel("放弃") }
                        .tint(.secondary)
                    // 熟练后可以一键打好，只留点香；正在自动打时不显示。
                    if focus.canQuickRitual, focus.ritual.step.rawValue < Ritual.Step.lightIncense.rawValue, !focus.isQuickRitualPlaying {
                        Button { focus.quickRitual() } label: { Self.wideLabel("快速打篆") }
                            .tint(.orange)
                    }
                }
            }
        case .burning, .away:
            EmptyView()
        case .completed, .extinguished:
            Button("再打一炉") { focus.reset() }
                .fontWeight(.semibold)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
    }

    /// 只有文字的按钮，手指不好点中，把能点的范围撑到 44 点高。
    private static func wideLabel(_ title: LocalizedStringKey) -> some View {
        Text(title).padding(.horizontal, 12).frame(minHeight: 44).contentShape(Rectangle())
    }

    /// 下方文字后面的渐暗，让字在桌面上也看得清。不挡场景的手势。
    private var textScrim: some View {
        GeometryReader { space in
            // 选模具时字多，要暗得早一些；矮屏上更要早。
            let start = focus.phase == .idle ? (space.size.height < 720 ? 0.46 : 0.56) : 0.62
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: start),
                        .init(color: .black.opacity(0.72), location: start + (focus.phase == .idle ? 0.20 : 0.24)),
                        .init(color: .black.opacity(0.85), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .opacity(isBurning ? 0 : 1)
                LinearGradient(stops: Self.burningScrim, startPoint: .top, endPoint: .bottom)
                    .opacity(isBurning ? 1 : 0)
            }
            // 和镜头一起慢慢变，不会一下子暗下去。
            .animation(.easeInOut(duration: 1.6), value: isBurning)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// 烧着的时候暗得更长更深，灰押隐到暗处，不和倒计时抢。两头放缓，看不出从哪里开始暗。
    private static let burningScrim: [Gradient.Stop] = (0...8).map { i in
        let t = Double(i) / 8
        return .init(color: .black.opacity(0.95 * t * t * (3 - 2 * t)), location: 0.48 + 0.32 * t)
    }

    private var soundToggle: some View {
        SoundButton { showSettings = true }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { topBarEnd = $0 }
    }

    /// 这一炉为了什么，在开始前选。可以不选；默认还是上次那个。烧着的时候不显示，锁屏上也没有，免得别人看到。
    private var purpose: some View {
        @Bindable var focus = focus
        let name = focus.tags.tag(focus.tagID)?.name
        return TagMenu(selection: $focus.tagID) {
            HStack(spacing: Gap.tight) {
                Image(systemName: name == nil ? "tag" : "tag.fill").imageScale(.small)
                Text(name ?? "标签").lineLimit(1)
            }
            .font(TextLevel.note.font)
            .foregroundStyle(name == nil ? .secondary : .primary)
            // 和两边的按钮一样高、一样的底。
            .padding(.horizontal, 16)
            .frame(minHeight: 38)
            .background(.white.opacity(0.08), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityLabel("标签")
        .accessibilityValue(name ?? "无标签")
        // 两边让出按钮的位置。
        .padding(.horizontal, 84)
        .padding(.top, 8)
    }

    private func open(_ choice: EntryMenu.Choice) {
        switch choice {
        case .records: showRecords = true
        case .collection:
            focus.dismissUnlocks()
            showCollection = true
        case .book:
            // 先算好再打开，新得到的才会一起展示。
            focus.reviewChops()
            showBook = true
        case .settings: showSettings = true
        }
    }

    /// 专注记录、收藏柜和印谱入口，收在一个按钮里。燃烧和打香篆时隐藏，不给分心的理由。
    @ViewBuilder private var topButtons: some View {
        switch focus.phase {
        case .idle, .completed, .extinguished:
            EntryMenu(isOpen: $isMenuOpen, hasNewChop: !unseenChops.isEmpty, onChoose: open)
        case .ritual, .burning, .away:
            EmptyView()
        }
    }

    /// 烧完后：有新解锁就报喜，没有就说最近的一件还差什么。
    @ViewBuilder private var unlockNote: some View {
        if !focus.newUnlocks.isEmpty {
            Button {
                focus.dismissUnlocks()
                showCollection = true
            } label: {
                Label("解锁了\(focus.newUnlocks.joined(separator: "、"))", systemImage: "sparkles")
            }
            .font(TextLevel.name.font)
            .tint(.orange)
        } else if let next = Unlocks.next(focus.practice), let hint = Unlocks.hint(for: next, focus.practice) {
            Text("\(hint)，得到「\(next.name)」")
                .textLevel(.note)
        }
    }

    private var isBurning: Bool {
        switch focus.phase {
        case .burning, .away: true
        default: false
        }
    }

    private static func title(for step: Ritual.Step) -> String {
        switch step {
        case .loosenAsh: "松灰"
        case .pressAsh: "压灰"
        case .sweepRim: "扫沿"
        case .placeMold: "置篆"
        case .pourPowder: "填粉"
        case .levelPowder: "刮平"
        case .tapMold: "轻敲"
        case .liftMold: "起篆"
        case .lightIncense: "点香"
        case .ready: "香已点燃"
        }
    }

    /// 每一步怎么做。
    private var guidance: String {
        switch focus.ritual.step {
        case .loosenAsh: focus.oldSeal == nil ? "用香箸来回拨，让板结的灰透气" : "用香箸把上一炉的余灰拨散，让灰透气"
        case .pressAsh: "拨动转盘，让炉子自己转，灰押从炉心往外压平"
        case .sweepRim: "再拨一圈转盘，羽尘搭着炉沿扫净浮灰"
        case .placeMold: "向下拖，把香篆模轻轻放在灰上"
        case .pourPowder: focus.isSpoonEmpty ? "香匙空了，抬手再舀一勺" : "按住往下撒，走得慢就撒得厚"
        case .levelPowder: "用香铲把粉推进槽里，多的推出边外"
        case .tapMold: "轻点模具三下，让香粉松开"
        case .liftMold: "向上拖，慢一点，稳稳提起来"
        case .lightIncense: "把线香移到香篆起头的亮点上，停一会儿"
        case .ready: " "
        }
    }

    /// 把专注状态和打香篆进度翻译成 3D 场景该显示的样子。
    private func sceneState(at now: Date) -> SceneState {
        #if DEBUG
        if let preview = ScenePreview.state { return preview }
        #endif
        let look = SceneLook(focus.loadout)
        var state = SceneState(burnProgress: focus.progress(at: now), isBurning: isBurning, look: look)
        state.haste = Float(focus.liftHaste)
        switch focus.phase {
        case .idle:
            state.isAshSmooth = false
            state.showsIncense = focus.oldSeal != nil
            state.burnProgress = focus.oldSeal ?? 0
        case .ritual:
            state = .ritual(focus.ritual.step, progress: focus.ritual.stepProgress, oldSeal: focus.oldSeal, look: look)
            state.haste = Float(focus.liftHaste)
        case .burning, .away:
            state.shot = .burn
        case .completed, .extinguished:
            state.shot = .done
        }
        return state
    }

    private func statusText(at now: Date) -> String {
        switch focus.phase {
        case .idle: return ""
        case .ritual: return Self.title(for: focus.ritual.step)
        case .burning, .away:
            let left = Int((focus.remaining(at: now) ?? 0).rounded(.up))
            return String(format: "%02d:%02d", left / 60, left % 60)
        case .completed: return "一炉香烧完了"
        case .extinguished: return "香灭了"
        }
    }
}

/// 记录打不开或没存上时说一声，不能悄悄丢。
private struct RecordAlert: ViewModifier {
    /// 加载画面让开了。
    var isOpen: Bool
    @Environment(FocusModel.self) private var focus

    func body(content: Content) -> some View {
        let isShut = focus.recordProblem == .cannotOpen
        let isShown = Binding { isOpen && focus.recordProblem != nil } set: { if !$0 { focus.recordProblem = nil } }
        content.alert(isShut ? "打不开专注记录" : "没能保存专注记录", isPresented: isShown) {
            Button("知道了") {}
        } message: {
            Text(isShut ? "这次打开期间的记录不会保存。请检查手机的剩余空间，然后重新打开 App。" : "请检查手机的剩余空间。在关闭 App 之前，会在下次保存时重试。")
        }
    }
}

/// 倒计时。香烧着时一页只有它，比别处的大字再大一级。
private struct Countdown: View {
    var text: String
    @ScaledMetric(relativeTo: .largeTitle) private var size = 48

    var body: some View {
        Text(text).font(.system(size: size, weight: .bold).monospacedDigit()).inked(48)
    }
}

/// 各步骤的小圆点，加当前步骤的进度条。
private struct RitualSteps: View {
    var ritual: Ritual

    var body: some View {
        VStack(spacing: Gap.pair) {
            HStack(spacing: Gap.tight) {
                ForEach(Ritual.Step.handmade, id: \.self) { step in
                    Circle()
                        .fill(step.rawValue <= ritual.step.rawValue ? Color.orange : Color.secondary.opacity(0.3))
                        .frame(width: 7, height: 7)
                }
            }
            ProgressView(value: ritual.stepProgress)
                .tint(.orange)
                .frame(width: 160)
        }
    }
}

#Preview {
    let container = try! ModelContainer(for: FocusRecord.self, ChopRecord.self, TagRecord.self, configurations: .init(isStoredInMemoryOnly: true))
    ContentView()
        .environment(FocusModel(records: container.mainContext))
        .modelContainer(container)
}
