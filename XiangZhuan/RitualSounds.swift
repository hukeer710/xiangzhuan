import AVFoundation
import FocusEngine

/// 打香篆时手边的声音：拨灰、压灰、扫炉沿、撒粉、刮粉，还有敲模具的那一下。
///
/// 摩擦的声音一直在循环，手动得快就响一点、亮一点，手停就静下来。
/// 所有事都排到 `SoundBank.queue` 上做，里面的东西也只在那里碰，所以可以放心地标成 Sendable。
nonisolated final class RitualSounds: @unchecked Sendable {
    private var player: Player?
    private var volumes: [Ritual.Step: Float] = [:]
    /// 轮流用，连着敲时上一下的余音不会被掐断。
    private var nextHit = 0
    private var volume: Float = 1
    private var sampleNumber = 0

    /// 打香篆开始时先把声音读好，手碰到灰的那一刻就有声音。
    /// - Parameter opens: 顺便把音频打开。声音关着时不用。
    func prepare(opens: Bool) {
        SoundBank.queue.async { [self] in
            sampleNumber += 1
            if opens { start() } else if player == nil { player = Player() }
        }
    }

    /// 每帧调用。`effort` 是手的快慢，0 = 停着。
    func rub(_ step: Ritual.Step, effort: Double) {
        SoundBank.queue.async { [self] in
            if effort > 0.02 { start() }
            guard let player, player.engine.isRunning else { return }
            for (key, loop) in player.loops {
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
                let band = player.tone.bands[0]
                band.frequency += (1600 + 7000 * Float(effort) - band.frequency) * 0.12
            }
        }
    }

    /// 敲一下模具。
    func knock() {
        SoundBank.queue.async { [self] in hit() }
    }

    /// 调音量，0...1。
    func setVolume(_ level: Double) {
        SoundBank.queue.async { [self] in
            volume = SoundBank.gain(level)
            player?.engine.mainMixerNode.outputVolume = volume
        }
    }

    /// 没在打香篆时试听：敲一下，响完就关。这时开始打香篆的话，就不关了。
    func sample() {
        SoundBank.queue.async { [self] in
            sampleNumber += 1
            let number = sampleNumber
            hit()
            SoundBank.queue.asyncAfter(deadline: .now() + 1.5) { [self] in
                if number == sampleNumber { stop() }
            }
        }
    }

    private func hit() {
        guard start(), let player, let tap = player.tap else { return }
        let node = player.hits[nextHit]
        nextHit = (nextHit + 1) % player.hits.count
        node.scheduleBuffer(tap, at: nil, options: .interrupts)
        node.play()
    }

    func stop() {
        SoundBank.queue.async { [self] in
            SoundBank.isRitualPlaying = false
            guard let player else { return }
            for (key, loop) in player.loops { volumes[key] = 0; loop.node.volume = 0 }
            if player.engine.isRunning { player.engine.pause() }
        }
    }

    @discardableResult
    private func start() -> Bool {
        let player = player ?? Player()
        self.player = player
        if player.engine.isRunning { return true }
        do {
            // 不打断别的 App 的音乐；静音键打开时不出声。
            try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            player.engine.mainMixerNode.outputVolume = volume
            try player.engine.start()
            player.loops.values.forEach { $0.restart() }
            SoundBank.isRitualPlaying = true
            return true
        } catch {
            // 没有声音也不影响打香篆。
            return false
        }
    }

    /// 引擎和接在上面的声音。
    private final class Player {
        let engine = AVAudioEngine()
        /// 手越慢声音越闷，越快越亮。
        let tone = AVAudioUnitEQ(numberOfBands: 1)
        private(set) var loops: [Ritual.Step: SoundLoop] = [:]
        let hits = [AVAudioPlayerNode(), AVAudioPlayerNode(), AVAudioPlayerNode()]
        let tap = SoundBank.load("knock")

        private static let files: [Ritual.Step: String] = [
            .loosenAsh: "stir", .pressAsh: "press", .sweepRim: "feather", .pourPowder: "pour", .levelPowder: "scrape",
        ]

        init() {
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
        }
    }
}
