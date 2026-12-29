import AVFoundation

/// 香燃烧时的背景声，一直循环。放哪一种由 `BackgroundSound` 定，中途也能换。
///
/// 和 `RitualSounds` 一样，所有事都排到 `SoundBank.queue` 上做：打开音频最久要一秒多，在主线程上画面会停住。
nonisolated final class BurnAmbience: @unchecked Sendable {
    private var engine: AVAudioEngine?
    private var sound = BackgroundSound.burn
    private var loop: SoundLoop?
    /// 每次渐变一个号，换了号，旧的就不再往下走。
    private var fadeNumber = 0
    private var observers: [NSObjectProtocol] = []

    /// `trying` 是没在烧香时试听。
    private enum State { case stopped, playing, hushed, trying }
    private var state = State.stopped
    private var tryNumber = 0

    /// 耳机拔掉或断开了。这时不能突然改从扬声器出声，交给外面把声音关掉。
    /// 只在刚建好、还没出过声时设一次。
    var onHeadphonesLost: (@MainActor @Sendable () -> Void)?

    /// 音量。最响也只到 0.8：应该是背景，不能抢注意力。
    private var volume: Float = 0.8

    func start() {
        SoundBank.queue.async { [self] in
            guard state != .playing else { return }
            let wasHushed = state == .hushed
            state = .playing
            guard run() else { state = .stopped; return }
            fade(to: volume, over: wasHushed ? 1 : 2)
        }
    }

    /// 调音量，0...1。正在响的话马上跟着变。
    func setVolume(_ level: Double) {
        SoundBank.queue.async { [self] in
            volume = 0.8 * SoundBank.gain(level)
            guard state == .playing || state == .trying else { return }
            fade(to: volume, over: 0.1)
        }
    }

    /// 换一种背景声。正在响的话，旧的淡出、新的淡入。
    func choose(_ new: BackgroundSound) {
        SoundBank.queue.async { [self] in
            guard new != sound else { return }
            sound = new
            // 还没建好，等要放的时候再读。
            guard let engine else { return }
            let old = loop
            loop = make(in: engine)
            if engine.isRunning {
                loop?.node.volume = 0
                loop?.restart()
                loop?.fade(to: 1, over: 1)
                old?.fade(to: 0, over: 1) {
                    old?.node.stop()
                    old.map { engine.detach($0.node) }
                }
            } else {
                old.map { engine.detach($0.node) }
            }
        }
    }

    /// 没在烧香时试听几秒，自己停。连着换，就从最后一次算起。
    func tryOut() {
        SoundBank.queue.async { [self] in
            guard state == .stopped || state == .trying else { return }
            tryNumber += 1
            let number = tryNumber
            if state == .stopped {
                state = .trying
                guard run() else { state = .stopped; return }
                fade(to: volume, over: 0.6)
            }
            SoundBank.queue.asyncAfter(deadline: .now() + 8) { [weak self] in
                guard let self, state == .trying, number == tryNumber else { return }
                stop()
            }
        }
    }

    /// 离开 App 时，试听马上停；烧着的香不受影响。
    func stopTrying() {
        SoundBank.queue.async { [self] in if state == .trying { stop() } }
    }

    /// 切走了：先静下来，但引擎不停。
    /// 如果随后发现其实是锁屏，还能接着响；停掉的话，后台里就开不起来了。
    func hush() {
        SoundBank.queue.async { [self] in
            guard state == .playing else { return }
            state = .hushed
            fade(to: 0, over: 1.2)
        }
    }

    func stop() {
        SoundBank.queue.async { [self] in
            guard state != .stopped else { return }
            state = .stopped
            fade(to: 0, over: 1.2) { [self] in
                guard state == .stopped else { return }
                engine?.pause()
                // 试听刚停就开始打香篆，那边正用着，不能关。
                guard !SoundBank.isRitualPlaying else { return }
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    /// 把声音读进内存。打香篆开始时就先读好，点燃那一刻马上就能响。
    func prepare() {
        SoundBank.queue.async { [self] in _ = build() }
    }

    private func build() -> AVAudioEngine {
        if let engine { return engine }
        let engine = AVAudioEngine()
        self.engine = engine
        loop = make(in: engine)
        observe(engine)
        return engine
    }

    private func make(in engine: AVAudioEngine) -> SoundLoop? {
        sound == .none ? nil : SoundLoop(sound.rawValue, in: engine, to: engine.mainMixerNode)
    }

    /// 打开音频会话，让引擎转起来。
    private func run() -> Bool {
        do {
            // .playback：锁屏后继续响（还要 Info.plist 里的后台音频）。静音键管不住它，要用 App 里的声音按钮关。
            // .mixWithOthers：不打断别的 App 的音乐。
            try AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            let engine = build()
            if !engine.isRunning {
                engine.mainMixerNode.outputVolume = 0
                try engine.start()
                loop?.restart()
            }
            return true
        } catch {
            return false
        }
    }

    /// 来电、闹钟会打断声音，插拔耳机会让引擎停下；事情过去后接着响。
    private func observe(_ engine: AVAudioEngine) {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                guard type == AVAudioSession.InterruptionType.ended.rawValue else { return }
                SoundBank.queue.async { [weak self] in self?.resume() }
            },
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
                SoundBank.queue.async { [weak self] in self?.resume() }
            },
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil) { [weak self] note in
                let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
                SoundBank.queue.async { [weak self] in self?.loseHeadphones() }
            },
        ]
    }

    private func loseHeadphones() {
        guard state != .stopped else { return }
        // 不渐弱，马上收声。
        fadeNumber += 1
        engine?.mainMixerNode.outputVolume = 0
        // 试听停掉就好，不用把声音关了。
        if state == .trying { return stop() }
        Task { @MainActor [onHeadphonesLost] in onHeadphonesLost?() }
    }

    private func resume() {
        if state == .trying { return stop() }
        guard state != .stopped, run() else { return }
        fade(to: state == .playing ? volume : 0, over: 1)
    }

    /// 音量渐变，避免突然出声或戛然而止。
    private func fade(to target: Float, over seconds: Double, then done: (@Sendable () -> Void)? = nil) {
        guard let mixer = engine?.mainMixerNode else { done?(); return }
        fadeNumber += 1
        step(1, of: 30, from: mixer.outputVolume, to: target, over: seconds, number: fadeNumber, then: done)
    }

    private func step(_ i: Int, of steps: Int, from start: Float, to target: Float, over seconds: Double, number: Int, then done: (@Sendable () -> Void)?) {
        SoundBank.queue.asyncAfter(deadline: .now() + seconds / Double(steps)) { [weak self] in
            guard let self, number == fadeNumber else { return }
            engine?.mainMixerNode.outputVolume = start + (target - start) * Float(i) / Float(steps)
            if i < steps { step(i + 1, of: steps, from: start, to: target, over: seconds, number: number, then: done) } else { done?() }
        }
    }
}
