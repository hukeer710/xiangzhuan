import AVFoundation
import FocusEngine

/// 打香篆时手边的声音：拨灰、压灰、扫炉沿、撒粉、刮粉，还有敲模具的那一下。
///
/// 摩擦的声音一直在循环，手动得快就响一点、亮一点，手停就静下来。
@MainActor
final class RitualSounds {
    private let engine = AVAudioEngine()
    /// 手越慢声音越闷，越快越亮。
    private let tone = AVAudioUnitEQ(numberOfBands: 1)
    private var loops: [Ritual.Step: SoundLoop] = [:]
    private var volumes: [Ritual.Step: Float] = [:]
    /// 轮流用，连着敲时上一下的余音不会被掐断。
    private let hits = [AVAudioPlayerNode(), AVAudioPlayerNode(), AVAudioPlayerNode()]
    private var nextHit = 0
    private var tap: AVAudioPCMBuffer?

    private static let files: [Ritual.Step: String] = [
        .loosenAsh: "stir", .pressAsh: "press", .sweepRim: "feather", .pourPowder: "pour", .levelPowder: "scrape",
    ]

    /// 把声音读进内存。打香篆开始时读好，手碰到灰的那一刻才不会顿。
    func prepare() {
        guard loops.isEmpty else { return }
        engine.attach(tone)
        hits.forEach { engine.attach($0) }
        let rubbing = AVAudioMixerNode()
        engine.attach(rubbing)
        engine.connect(rubbing, to: tone, format: SoundBank.format)
        engine.connect(tone, to: engine.mainMixerNode, format: SoundBank.format)
        hits.forEach { engine.connect($0, to: engine.mainMixerNode, format: SoundBank.format) }
        tone.bands[0].filterType = .lowPass
        tone.bands[0].frequency = 2000
        tone.bands[0].bypass = false
        for (step, name) in Self.files {
            let loop = SoundLoop(name, in: engine, to: rubbing)
            loop.node.volume = 0
            loops[step] = loop
        }
        tap = SoundBank.load("knock")
        // 第一次打开音频要一两百毫秒，先在后台打开，手碰到灰时就不用等。
        Task.detached(priority: .userInitiated) { try? Self.openSession() }
    }

    /// 不打断别的 App 的音乐；静音键打开时不出声。
    nonisolated private static func openSession() throws {
        try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try AVAudioSession.sharedInstance().setActive(true)
    }

    /// 每帧调用。`effort` 是手的快慢，0 = 停着。
    func rub(_ step: Ritual.Step, effort: Double) {
        if effort > 0.02 { start() }
        guard engine.isRunning else { return }
        for (key, loop) in loops {
            let target = key == step ? Float(effort.squareRoot()) : 0
            let old = volumes[key] ?? 0
            // 起得快，收得慢，手一顿一顿时声音不会跟着一断一断。
            var new = old + (target - old) * (target > old ? 0.22 : 0.09)
            if new < 0.001 { new = 0 }
            guard new != old else { continue }
            volumes[key] = new
            loop.node.volume = new
        }
        if effort > 0.02 {
            let band = tone.bands[0]
            band.frequency += (1600 + 7000 * Float(effort) - band.frequency) * 0.12
        }
    }

    /// 敲一下模具。
    func knock() {
        guard start(), let tap else { return }
        let node = hits[nextHit]
        nextHit = (nextHit + 1) % hits.count
        node.scheduleBuffer(tap, at: nil, options: .interrupts)
        node.play()
    }

    func stop() {
        for (key, loop) in loops { volumes[key] = 0; loop.node.volume = 0 }
        if engine.isRunning { engine.pause() }
    }

    @discardableResult
    private func start() -> Bool {
        if engine.isRunning { return true }
        do {
            try Self.openSession()
            prepare()
            try engine.start()
            loops.values.forEach { $0.restart() }
            return true
        } catch {
            // 没有声音也不影响打香篆。
            return false
        }
    }
}
