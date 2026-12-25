import AVFoundation

/// 燃烧白噪音：低沉的气流声，一直循环。
@MainActor
final class BurnAmbience {
    private let engine = AVAudioEngine()
    private var fire: SoundLoop?
    private var fadeTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    private enum State { case stopped, playing, hushed }
    private var state = State.stopped

    /// 耳机拔掉或断开了。这时不能突然改从扬声器出声，交给外面把声音关掉。
    var onHeadphonesLost: (() -> Void)?

    /// 最大音量。白噪音应该是背景，不能抢注意力。
    private let volume: Float = 0.8

    func start() {
        guard state != .playing else { return }
        let wasHushed = state == .hushed
        state = .playing
        guard run() else { state = .stopped; return }
        fade(to: volume, over: wasHushed ? 1 : 2)
    }

    /// 切走了：先静下来，但引擎不停。
    /// 如果随后发现其实是锁屏，还能接着响；停掉的话，后台里就开不起来了。
    func hush() {
        guard state == .playing else { return }
        state = .hushed
        fade(to: 0, over: 1.2)
    }

    func stop() {
        guard state != .stopped else { return }
        state = .stopped
        fade(to: 0, over: 1.2) { [weak self] in
            guard let self, state == .stopped else { return }
            engine.pause()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// 打开音频会话，让引擎转起来。
    private func run() -> Bool {
        do {
            // .playback：锁屏后继续响（还要 Info.plist 里的后台音频）。静音键管不住它，要用 App 里的声音按钮关。
            // .mixWithOthers：不打断别的 App 的音乐。
            try AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            prepare()
            if !engine.isRunning {
                engine.mainMixerNode.outputVolume = 0
                try engine.start()
                fire?.restart()
            }
            return true
        } catch {
            return false
        }
    }

    /// 来电、闹钟会打断声音，插拔耳机会让引擎停下；事情过去后接着响。
    private func observe() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                guard type == AVAudioSession.InterruptionType.ended.rawValue else { return }
                MainActor.assumeIsolated { self?.resume() }
            },
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resume() }
            },
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
                let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
                MainActor.assumeIsolated {
                    guard let self, self.state != .stopped else { return }
                    // 不渐弱，马上收声。
                    self.fadeTask?.cancel()
                    self.engine.mainMixerNode.outputVolume = 0
                    self.onHeadphonesLost?()
                }
            },
        ]
    }

    private func resume() {
        guard state != .stopped, run() else { return }
        fade(to: state == .playing ? volume : 0, over: 1)
    }

    /// 把声音读进内存。打香篆开始时就先读好，点燃那一刻画面才不会顿。
    func prepare() {
        guard fire == nil else { return }
        fire = SoundLoop("burn", in: engine, to: engine.mainMixerNode)
        observe()
    }

    /// 音量渐变，避免突然出声或戛然而止。
    private func fade(to target: Float, over seconds: Double, then done: (@MainActor () -> Void)? = nil) {
        fadeTask?.cancel()
        let mixer = engine.mainMixerNode
        let start = mixer.outputVolume
        fadeTask = Task {
            let steps = 30
            for i in 1...steps {
                try? await Task.sleep(for: .seconds(seconds / Double(steps)))
                if Task.isCancelled { return }
                mixer.outputVolume = start + (target - start) * Float(i) / Float(steps)
            }
            done?()
        }
    }
}
