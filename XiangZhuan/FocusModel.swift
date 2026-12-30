import FocusEngine
import Observation
import SwiftData
import SwiftUI
import UIKit

/// 界面层和 FocusEngine 之间的桥。
///
/// - 把用户操作和系统事件（切走、锁屏、回来）转成 FocusSession 的事件
/// - 每次状态变化后同步副作用：通知、屏幕常亮、后台任务、存档
@MainActor
@Observable
final class FocusModel {
    /// 只通过 `update` 修改：值没变就不写入，避免无谓地触发界面刷新。
    private(set) var session: FocusSession

    private func update(_ change: (inout FocusSession) -> Void) {
        var next = session
        change(&next)
        guard next != session else { return }
        let old = session
        session = next
        saveSession()
        syncEffects(from: old.phase)
    }

    var phase: FocusPhase { session.phase }

    /// 打香篆进行到哪一步。每次开始打香篆时重置；不存档，App 重开后从头打。
    private(set) var ritual = Ritual()
    @ObservationIgnored private let haptics = Haptics()
    @ObservationIgnored private let ambience = BurnAmbience()

    /// 声音开关，管打香篆的声音和背景声，记在本机。
    var isSoundOn: Bool = UserDefaults.standard.object(forKey: "soundOn") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(isSoundOn, forKey: "soundOn")
            syncSound()
        }
    }
    /// 香燃烧时放哪种背景声，记在本机。烧着的时候也能换。
    var background: BackgroundSound = UserDefaults.standard.string(forKey: "backgroundSound").flatMap(BackgroundSound.init) ?? .burn {
        didSet {
            UserDefaults.standard.set(background.rawValue, forKey: "backgroundSound")
            ambience.choose(background)
            // 选了一种，就是想听。
            if background != .none, !isSoundOn { isSoundOn = true }
            syncSound()
            tryBackground()
        }
    }
    /// 两种音量，0...1，记在本机。
    var backgroundVolume: Double = UserDefaults.standard.object(forKey: "backgroundVolume") as? Double ?? 1 {
        didSet {
            UserDefaults.standard.set(backgroundVolume, forKey: "backgroundVolume")
            ambience.setVolume(backgroundVolume)
        }
    }
    var ritualVolume: Double = UserDefaults.standard.object(forKey: "ritualVolume") as? Double ?? 1 {
        didSet {
            UserDefaults.standard.set(ritualVolume, forKey: "ritualVolume")
            sounds.setVolume(ritualVolume)
        }
    }
    @ObservationIgnored private let sounds = RitualSounds()

    /// 案上的灰、粉和手。
    @ObservationIgnored let table = RitualTable()
    @ObservationIgnored private(set) lazy var scene: IncenseScene = {
        #if DEBUG
        if ScenePreview.state != nil { return IncenseScene(table: ScenePreview.table) }
        #endif
        return IncenseScene(table: table)
    }()
    /// 灰面上还留着上一炉的香篆，烧到了几成；没有就是 nil。下一炉要先把它拨散。
    private(set) var oldSeal: Double?
    /// 香匙空了，要抬手再舀。
    private(set) var isSpoonEmpty = false
    /// 起篆时提得多急，0...1。
    private(set) var liftHaste: Double = 0

    /// 这次触摸从哪里开始归当前这一步管。一步做完后，要抬手再按下才算下一步的。
    @ObservationIgnored private var touchedStep: Ritual.Step?
    @ObservationIgnored private var isTouchSpent = false
    @ObservationIgnored private var isTouching = false {
        didSet { if isTouching != isHandOn { isHandOn = isTouching } }
    }
    /// 手正按在炉子上，新手引导的示范要让开。
    private(set) var isHandOn = false
    @ObservationIgnored private var lastPull: (height: CGFloat, time: Date)?
    @ObservationIgnored private var pullSpeed: CGFloat = 0

    @ObservationIgnored private let records: RecordStore
    var recordProblem: RecordHealth.Problem? {
        get { records.health.problem }
        set { records.health.problem = newValue }
    }
    /// 还一炉都没烧完过。
    var isNewcomer: Bool { finished.completed == 0 }

    // MARK: 收藏

    /// 到现在为止烧完的炉（熄灭的不算），决定解锁了哪些收藏品。
    private var finished = Practice()
    /// 刚烧完这一炉得到的印章，烧完的画面之后展示。开始下一炉时清空。
    private(set) var newChops: [EarnedChop] = []
    /// 每枚印章做到了多少。
    private(set) var chopTally: [String: Int] = [:]

    /// 进度跟着日子走，过了一天要重算。回到 App、打开印谱时各叫一次。
    func reviewChops() {
        refreshFestivals()
        let review = records.reviewChops()
        note(review)
        // 补发了印章，跟着它来的收藏品也有了。
        if !review.fresh.isEmpty { finished = records.practice() }
    }

    /// 正在过的节日，决定节日篆模能不能用。一炉开始以后就不再变：跨过了最后一天，这一炉照样算数。
    private var openFestivals: Set<String> = []
    /// 快到的和正在过的节日，决定节日篆模在收藏柜里看不看得到。
    private var nearFestivals: Set<String> = []

    private func refreshFestivals() {
        nearFestivals = ChopBook.openFestivals(at: ChopClock.now, daysAhead: Unlocks.festivalNoticeDays)
        guard phase == .idle else { return }
        let before = loadout[.mold]
        openFestivals = ChopBook.openFestivals(at: ChopClock.now)
        // 节日过完了，没留下来的篆模收回去，换回默认的。
        if chosenLoadout[.mold].isSeasonal, !isUnlocked(chosenLoadout[.mold]) { chosenLoadout = loadout }
        // 模具换了，灰面上那个旧香篆就对不上了。
        if loadout[.mold] != before {
            oldSeal = nil
            prepareTable()
        }
    }

    private func note(_ review: ChopBook.Review) { chopTally = review.tally }

    func markChopsSeen() {
        records.markChopsSeen()
        newChops = []
    }

    /// 刚烧完这一炉新解锁的东西（收藏品名字，或"快速打篆"），烧完的画面上提示一下。开始下一炉时清空。
    private(set) var newUnlocks: [String] = []
    /// 用户选的装备。没解锁的会被 `loadout` 换回默认款。
    private var chosenLoadout: Loadout = Loadout.load() {
        didSet { chosenLoadout.save() }
    }

    /// 实际生效的装备。
    var loadout: Loadout { chosenLoadout.validated(practice) }

    /// 算解锁用的成绩。调试时可以用 `-bonusCompletions 10` 当作每块模具都多烧了 10 炉。
    var practice: Practice {
        var practice = finished
        practice.openFestivals = openFestivals
        practice.nearFestivals = nearFestivals
        #if DEBUG
        let bonus = UserDefaults.standard.integer(forKey: "bonusCompletions")
        if bonus > 0 {
            practice.completed += bonus
            practice.handmade += bonus
            practice.minutes += bonus * 60
            for mold in Catalog.items(in: .mold) where !mold.isSeasonal { practice.perMold[mold.id, default: 0] += bonus }
        }
        #endif
        return practice
    }

    func isUnlocked(_ item: CollectionItem) -> Bool { Unlocks.isUnlocked(item, practice) }
    /// 收藏柜里摆不摆。
    func isShown(_ item: CollectionItem) -> Bool { Unlocks.isShown(item, practice) }
    /// 只在这个节日里能用，还没有留下来。
    func isOnLoan(_ item: CollectionItem) -> Bool { Unlocks.isOnLoan(item, practice) }

    /// 这一炉烧多少分钟，只能在当前模具的范围里调。
    var minutes: Int {
        get { loadout.minutes }
        set { chosenLoadout.minutes = newValue }
    }

    func equip(_ item: CollectionItem) {
        guard isUnlocked(item) else { return }
        let before = loadout
        chosenLoadout.equip(item)
        table.use(SceneLook(loadout).tools)
        // 换了模具或香，灰面上那个旧香篆就对不上了，当作已经清理过。
        if before[.mold] != loadout[.mold] || before[.incense] != loadout[.incense] {
            oldSeal = nil
            if phase == .idle { prepareTable() }
        }
    }

    func dismissUnlocks() { newUnlocks = [] }

    // MARK: 标签

    private(set) var tags = TagBook.defaults
    /// 这一炉的标签，空的就是没加。记在本机：下次默认还是它；燃烧途中 App 被系统杀掉，回来也不会丢。
    var tagID: String = UserDefaults.standard.string(forKey: "tagID") ?? "" {
        didSet { UserDefaults.standard.set(tagID, forKey: "tagID") }
    }

    func editTags(_ change: (inout TagBook) -> Void) {
        var next = tags
        change(&next)
        guard next != tags else { return }
        tags = next
        records.save(next)
        // 正选着的被删掉了，就当没选。
        if tags.tag(tagID)?.isRetired ?? true, !tagID.isEmpty { tagID = "" }
    }

    func setTag(_ id: String, on record: FocusRecord) { records.setTag(id, on: record) }

    // MARK: 快速打篆

    /// 亲手打过几炉后才能用快速打篆。
    var canQuickRitual: Bool { Unlocks.isQuickRitualUnlocked(practice) }
    /// 快速打篆的动画正在播放。
    private(set) var isQuickRitualPlaying = false
    @ObservationIgnored private var quickRitualTask: Task<Void, Never>?

    /// 自动把剩下的步骤依次做完，只把点香留给你自己来。
    func quickRitual() {
        guard phase == .ritual, canQuickRitual, ritual.step.rawValue < Ritual.Step.lightIncense.rawValue, !isQuickRitualPlaying else { return }
        isQuickRitualPlaying = true
        isTouchSpent = true
        isHandmade = false
        table.liftHand()
        quickRitualTask = Task { [weak self] in
            let frame: Double = 1.0 / 60
            var last = ContinuousClock.now
            while let self, !Task.isCancelled, self.phase == .ritual, self.ritual.step != .lightIncense {
                let now = ContinuousClock.now
                let step = self.ritual.step
                let amount = min((now - last) / .seconds(1), 0.1) / Self.quickSeconds(step)
                last = now
                if step == .tapMold {
                    self.tapMold(at: self.table.outline.half * [0.55, 0.55])
                    try? await Task.sleep(for: .seconds(0.24))
                } else {
                    let event = self.ritual.advance(by: amount)
                    if case .completed = event {} else {
                        self.table.play(step, at: Float(self.ritual.stepProgress), seconds: Float(Self.quickSeconds(step)))
                    }
                    self.handle(event)
                    try? await Task.sleep(for: .seconds(frame))
                }
            }
            self?.table.liftHand()
            self?.isQuickRitualPlaying = false
        }
    }

    private static func quickSeconds(_ step: Ritual.Step) -> Double {
        switch step {
        case .pressAsh: 2.6
        case .loosenAsh, .pourPowder, .levelPowder: 1.7
        case .sweepRim: 1.2
        case .liftMold: 1.0
        default: 0.7
        }
    }

    private func stopQuickRitual() {
        quickRitualTask?.cancel()
        quickRitualTask = nil
        isQuickRitualPlaying = false
    }
    @ObservationIgnored private let notifications = NotificationScheduler()
    @ObservationIgnored private let liveActivity = LiveActivityController()
    @ObservationIgnored private var lifecycle: LifecycleMonitor?
    /// 正被人划掉：只存档、记录，不再发通知，锁屏上的倒计时也直接撤掉。
    @ObservationIgnored private var isQuitting = false
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private var graceTimer: Task<Void, Never>?
    @ObservationIgnored private var scheduledCompletion: Date?
    @ObservationIgnored private var endTimer: Task<Void, Never>?

    init(records: ModelContext) {
        let store = RecordStore(context: records)
        self.records = store
        finished = store.practice()
        tags = store.tags()
        session = Self.loadSession() ?? FocusSession()
        // 上次的一炉还没完：开始时用的节日篆模接着用，哪怕节日已经过了。
        if phase != .idle, case let .festival(id) = chosenLoadout[.mold].rule { openFestivals = [id] }
        // 以前的记录够得上的印章，这时补发；打开印谱时一起展示。
        reviewChops()
        // App 被系统杀掉后重新启动：先只看该烧完还是该灭。
        // 是不是"回来了"等 `didBecomeActive` 再说：系统也可能只在后台启动它，那时人并没有回来。
        session.tick(at: .now)
        ambience.choose(background)
        ambience.setVolume(backgroundVolume)
        sounds.setVolume(ritualVolume)
        ambience.onHeadphonesLost = { [weak self] in self?.isSoundOn = false }
        syncEffects(from: nil)
        table.use(SceneLook(loadout).tools)
        prepareTable()
        table.onFrame = { [weak self] dt in self?.ritualFrame(Double(dt)) }
        lifecycle = LifecycleMonitor(handlers: .init(
            didEnterBackground: { [weak self] now, locked in
                guard let self else { return }
                update { locked ? $0.didLock(at: now) : $0.didLeave(at: now) }
            },
            didLock: { [weak self] now in self?.update { $0.didLock(at: now, signalDelay: LifecycleMonitor.lockSignalDelay) } },
            didBecomeActive: { [weak self] now in self?.update { $0.didReturn(at: now) } },
            willTerminate: { [weak self] in
                // 香没烧完就被划掉，这一炉就灭了：记下来，再打开时不会接着烧。
                // 锁屏上的倒计时、排好的"烧完了"也都撤掉。
                guard let self else { return }
                switch session.phase {
                case .burning, .away:
                    isQuitting = true
                    update { $0.didQuit(at: .now) }
                    liveActivity.endBeforeExit()
                default: break
                }
            }
        ))
    }

    // MARK: - 用户操作

    func beginRitual() {
        // 每一炉都用新的会话，调试时长的改动也能立刻生效。
        switch session.phase {
        case .idle, .completed, .extinguished:
            // 从烧完的画面直接开始下一炉，中间没有回到空闲，先收拾好。
            if session.phase != .idle { update { $0.reset() } }
            refreshFestivals()
            update { session in
                session = FocusSession(config: config)
                session.beginRitual()
            }
            ritual = Ritual()
            isHandmade = true
            newUnlocks = []
            newChops = []
            liftHaste = 0
            isSpoonEmpty = false
            isTouchSpent = false
            prepareTable()
            sounds.prepare(opens: isSoundOn)
            ambience.prepare()
            #if DEBUG
            // `-startStep 5`：前面几步直接算做完，从第 5 步（填粉）开始，调手感用。
            let start = UserDefaults.standard.integer(forKey: "startStep")
            while ritual.step.rawValue < start - 1, ritual.step != .lightIncense { handle(ritual.advance(by: 1)) }
            isTouchSpent = false
            #endif
        default:
            break
        }
    }
    func cancelRitual() {
        stopQuickRitual()
        update { $0.cancelRitual() }
        // 做到一半放弃：灰已经动过了，下次从松散的旧灰开始。
        oldSeal = nil
        refreshFestivals()
        prepareTable()
    }

    /// 按当前的模具和旧香篆，把灰面备好。
    private func prepareTable() {
        table.reset(mold: Appearance.mold(loadout[.mold]), isPressed: oldSeal != nil)
    }

    private func ignite() {
        guard ritual.isReady else { return }
        sounds.stop()
        update { $0.ignite(at: .now) }
        requestNotifications()
    }

    /// 新手引导讲完离开会提醒就问；没有引导的，点燃时再问。以前问过的不会再弹。
    func requestNotifications() { Task { await notifications.requestAuthorization() } }

    /// 离开期间不在这里判定：锁屏信号会晚到，要等 `startGraceWatch` 或回到 App 时再下结论。
    func tick(at now: Date) {
        if case .away = session.phase { return }
        update { $0.tick(at: now) }
    }
    func reset() {
        // 烧剩的灰还在炉里，下一炉先把它拨散。
        oldSeal = progress(at: .now)
        update { $0.reset() }
        refreshFestivals()
        prepareTable()
        newUnlocks = []
        newChops = []
    }

    func progress(at now: Date) -> Double { session.progress(at: now) }
    func remaining(at now: Date) -> TimeInterval? { session.remaining(at: now) }

    // MARK: - 打香篆手势

    private enum Gesture {
        /// 拉模具要拖多远（屏幕点数）。
        static let pullDistance: CGFloat = 220
        /// 手指挪动小于这个距离算敲一下。
        static let tapSlop: CGFloat = 16
        /// 线香要停多久才引燃（秒）；移开后火气散得快一点。
        static let lightSeconds = 1.6, coolSeconds = 0.9
        /// 提模具的速度（点/秒）：慢于前者算稳，快于后者算太急。
        static let calmPull: CGFloat = 420, hastyPull: CGFloat = 1100
    }

    func ritualTouch(_ touch: RitualTouch) {
        guard phase == .ritual, !isQuickRitualPlaying else { return }
        isTouching = touch.phase != .ended
        if touch.phase == .ended {
            endTouch(touch)
            return
        }
        guard !isTouchSpent else { return }
        let step = ritual.step
        let isNew = touchedStep == nil
        touchedStep = step

        switch step.gesture {
        case .work:
            // 拨转盘时手指就按在盘上，不用避开工具尖端。
            let point = RitualTable.isSpun(step) ? touch.finger : touch.tip
            if isNew {
                table.touchDown(step, at: point)
                isSpoonEmpty = false
            } else {
                table.move(step, to: point)
            }
            if step == .pourPowder, table.spoonful <= 0, !isSpoonEmpty { isSpoonEmpty = true }
            handle(ritual.work(to: table.progress(step)))
        case .pull:
            let height = step == .placeMold ? touch.translation.height : -touch.translation.height
            trackPull(height, at: touch.time)
            let before = ritual.stepProgress
            ritual.pull(to: Double(height / Gesture.pullDistance))
            tickOnQuarter(from: before, to: ritual.stepProgress)
        case .hold:
            if isNew { table.touchDown(step, at: touch.tip) } else { table.move(step, to: touch.tip) }
        case .tap, nil:
            break
        }
    }

    private func endTouch(_ touch: RitualTouch) {
        let step = touchedStep, wasSpent = isTouchSpent
        touchedStep = nil
        // 有的步骤松手才算完成，下面的 handle 会把触摸标成"用过了"；但手已经抬起来，下一次按下是新的。
        defer { isTouchSpent = false }
        lastPull = nil
        isSpoonEmpty = false
        table.liftHand()
        guard !wasSpent, step == ritual.step || step == nil else { return }
        switch ritual.step.gesture {
        case .pull:
            let landing = ritual.step == .placeMold ? (1 - ritual.stepProgress) / 2.4 : 0
            if ritual.step == .liftMold {
                let hurry = (pullSpeed - Gesture.calmPull) / (Gesture.hastyPull - Gesture.calmPull)
                // 只分稳、有点急、太急三档，免得来回重做网格。
                liftHaste = Double((min(max(hurry, 0), 1) * 2).rounded() / 2)
            }
            handle(ritual.releasePull(), delay: landing)
            pullSpeed = 0
        case .tap where hypot(touch.translation.width, touch.translation.height) < Gesture.tapSlop:
            tapMold(at: touch.finger)
        default:
            break
        }
    }

    private func tapMold(at p: SIMD2<Float>) {
        table.tap(at: p)
        haptics.knock()
        if isSoundOn { sounds.knock() }
        handle(ritual.tap())
    }

    /// 记下提模具最快的时候有多快。
    private func trackPull(_ height: CGFloat, at time: Date) {
        if let last = lastPull {
            let dt = time.timeIntervalSince(last.time)
            if dt > 0.004 { pullSpeed = max(pullSpeed * 0.98, abs(height - last.height) / dt * 0.6 + pullSpeed * 0.4) }
        }
        lastPull = (height, time)
    }

    /// 场景每帧叫一次：点香的计时、手上和耳边的沙沙感。
    private func ritualFrame(_ dt: Double) {
        guard phase == .ritual else { return }
        let step = ritual.step
        if step == .lightIncense {
            let near = table.isAtSealHead
            // 没在点的时候别动它，不然界面每帧都要重画。
            if near || ritual.stepProgress > 0 { handle(ritual.hold(by: near ? dt / Gesture.lightSeconds : -dt / Gesture.coolSeconds)) }
        }
        // 手松开了，盘子还在滑，灰也还在压。
        if RitualTable.isSpun(step), table.isToolDown, !isQuickRitualPlaying {
            handle(ritual.work(to: table.progress(step)))
        }
        // 香匙停在一处，粉也还在往下撒。
        if step == .pourPowder, isTouching, !isTouchSpent, !isQuickRitualPlaying {
            if table.spoonful > 0 { handle(ritual.work(to: table.progress(step))) } else if !isSpoonEmpty { isSpoonEmpty = true }
        }
        // 手停下来，声音和震动也跟着停。
        var effort = step.gesture == .work ? Double(table.effort) : 0
        // 底下的灰越松，压着越沉；压实了只剩轻轻的摩擦。听声音就知道哪儿还没平。
        if step == .pressAsh { effort *= 0.35 + 0.65 * min(Double(table.ashUnderBlade) / 0.004, 1) }
        if !isQuickRitualPlaying { haptics.rub(step, effort: effort, dt) }
        sounds.rub(step, effort: isSoundOn ? effort : 0)
    }

    /// 读屏用户没法对准灰面，直接做完这一步。
    func completeStepForVoiceOver() {
        guard phase == .ritual, !isQuickRitualPlaying else { return }
        handle(ritual.advance(by: 1))
    }

    /// - Parameter delay: 模具还要一小会儿才落到灰上，震动和声音等它落稳。
    private func handle(_ event: Ritual.Event, delay: Double = 0) {
        switch event {
        case let .completed(step):
            table.liftHand()
            table.finish(step)
            touchedStep = nil
            // 手指还按着的话，要抬起来再按才算下一步。盘子自己滑着做完的，就不用等。
            isTouchSpent = isTouching && !isQuickRitualPlaying
            isSpoonEmpty = false
            switch step {
            case .placeMold:
                Task { [haptics] in
                    try? await Task.sleep(for: .seconds(delay))
                    haptics.thud()
                }
            case .tapMold: break
            case .lightIncense:
                haptics.lit()
                ignite()
            default: haptics.stepDone()
            }
        case .springBack: haptics.springBack()
        case .none, .progressed: break
        }
    }

    /// 拉模具时每过四分之一震一下，手上能感觉到进度。
    private func tickOnQuarter(from old: Double, to new: Double) {
        if Int(old * 4) != Int(new * 4) { haptics.tick() }
    }

    // MARK: - 副作用

    /// 只有香在烧、而且开着声音时才播放背景声。锁屏时照样响；切走就静下来。
    private func syncSound() {
        guard isSoundOn, background != .none else { return ambience.stop() }
        switch session.phase {
        case .burning: ambience.start()
        case .away: ambience.hush()
        default: ambience.stop()
        }
    }

    /// 香烧着时本来就在响，打香篆时手上正有声音，都不用试听。
    private var canTrySound: Bool { isSoundOn && !isInSession }

    /// 正在打香篆，或者香正烧着。
    var isInSession: Bool {
        switch phase {
        case .idle, .completed, .extinguished: false
        case .ritual, .burning, .away: true
        }
    }

    func tryBackground() { if canTrySound, background != .none { ambience.tryOut() } }

    func tryRitualSound() { if canTrySound { sounds.sample() } }

    /// 离开 App 或关掉声音设置了，还在试听的话就停。
    func stopTryingSound() { ambience.stopTrying() }

    /// 锁屏后因为在放声音，App 一直醒着，要自己到点收尾，不然声音不会停。
    /// 晚两秒：先让系统把"烧完了"的通知发出去，收尾时会撤掉还没发的通知。
    private func watchForEnd(_ end: Date) {
        endTimer?.cancel()
        endTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow) + 2))
            guard !Task.isCancelled else { return }
            self?.tick(at: .now)
        }
    }

    /// 让通知、屏幕常亮、后台任务和声音和当前状态保持一致。可以重复调用。
    private func syncEffects(from oldPhase: FocusPhase?) {
        defer {
            syncSound()
            if !isQuitting { liveActivity.sync(session.phase, gracePeriod: session.config.gracePeriod) }
        }
        switch session.phase {
        case let .burning(_, end):
            UIApplication.shared.isIdleTimerDisabled = true
            notifications.cancelWarning()
            stopGraceWatch()
            watchForEnd(end)
            // 锁屏或在前台时都会烧完，提前排好"烧完了"的通知。
            if scheduledCompletion != end {
                notifications.scheduleCompletion(at: end)
                scheduledCompletion = end
            }

        case .away:
            // 切走期间如果香灭了，就不该再收到"烧完了"。
            notifications.cancelCompletion()
            scheduledCompletion = nil
            if case .burning = oldPhase { startGraceWatch() }

        case let .completed(result):
            let before = practice, couldQuick = canQuickRitual
            if records.save(result, loadout: loadout, isHandmade: isHandmade, tagID: tagID) {
                // 先看得了哪些印章，有的收藏品跟着印章来。
                let review = records.reviewChops()
                note(review)
                newChops = review.fresh
                finished = records.practice()
                newUnlocks = Unlocks.newlyUnlocked(from: before, to: practice).map(\.spokenName)
                if !couldQuick, canQuickRitual { newUnlocks.insert("快速打篆", at: 0) }
            }
            resetEffects()

        case let .extinguished(result):
            records.save(result, loadout: loadout, isHandmade: isHandmade, tagID: tagID)
            if case .away = oldPhase, !isQuitting { notifications.notifyExtinguished() }
            resetEffects()

        case .idle, .ritual:
            resetEffects()
        }
    }

    private func resetEffects() {
        sounds.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        notifications.cancelAll()
        scheduledCompletion = nil
        endTimer?.cancel()
        endTimer = nil
        stopGraceWatch()
    }

    /// 切走后申请一段后台时间，等到能下结论为止：
    /// 1. 切走后很快锁了屏，锁屏信号约晚 10 秒才到，到了就撤回离开判定
    /// 2. 过了宽限期、也等不到锁屏信号，判定熄灭，发出"香灭了"
    ///
    /// 最久约 26 秒，系统给的后台时间约 30 秒，够用；宽限期不能再长了。
    private func startGraceWatch() {
        if backgroundTask == .invalid {
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "incense-grace") { [weak self] in
                self?.stopGraceWatch()
            }
        }
        graceTimer?.cancel()
        let verdict = Date.now.addingTimeInterval((session.graceRemaining(at: .now) ?? 0) + LifecycleMonitor.lockSignalDelay + 0.5)
        graceTimer = Task { [weak self] in
            // 晚半秒再提醒。划掉 App 时也会先进后台，马上又没了；这时要是已经发了提醒，
            // 系统会为了问它弹不弹，把刚划掉的 App 在后台重新叫起来。
            try? await Task.sleep(for: .seconds(0.5))
            guard !Task.isCancelled else { return }
            self?.notifications.warnNow()
            // 通知偶尔收不到，所以自己也看着。
            while Date.now < verdict {
                try? await Task.sleep(for: .seconds(0.5))
                guard !Task.isCancelled, let self else { return }
                if LifecycleMonitor.isDataLocked {
                    update { $0.didLock(at: .now, signalDelay: LifecycleMonitor.lockSignalDelay) }
                    return
                }
            }
            self?.update { $0.tick(at: .now) }
        }
    }

    private func stopGraceWatch() {
        graceTimer?.cancel()
        graceTimer = nil
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }

    // MARK: - 存档

    private static let storageKey = "focus.session"

    private static func loadSession() -> FocusSession? {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(FocusSession.self, from: data)
    }

    private func saveSession() {
        if let data = try? JSONEncoder().encode(session) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    /// 时长由模具决定。调试时启动参数 `-burnSeconds 60` 可以把一炉香缩短到 60 秒。
    private var config: FocusConfig {
        #if DEBUG
        let seconds = UserDefaults.standard.double(forKey: "burnSeconds")
        if seconds > 0 { return FocusConfig(burnDuration: seconds) }
        #endif
        return FocusConfig(burnDuration: TimeInterval(loadout.minutes * 60))
    }

    /// 这一炉是不是亲手打的。燃烧途中 App 可能被系统杀掉，所以记在本机。
    private var isHandmade: Bool {
        get { UserDefaults.standard.object(forKey: "isHandmade") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "isHandmade") }
    }
}

private extension Loadout {
    static let storageKey = "loadout"

    static func load() -> Loadout {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let loadout = try? JSONDecoder().decode(Loadout.self, from: data) else { return Loadout() }
        return loadout
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
