import AVFoundation

/// 打包在 App 里的声音。大多剪自 Freesound 的 CC0 录音，见 `Tools/cut_sounds.py`；想换就同名替换文件。
nonisolated enum SoundBank {
    /// 读声音、开关音频都在这里排队做。慢的时候要一秒多，不能占着主线程；排成一队，先后也不会乱。
    static let queue = DispatchQueue(label: "Sounds", qos: .userInitiated)
    /// 打香篆的声音开着。只在 `queue` 上碰。
    nonisolated(unsafe) static var isRitualPlaying = false
    static let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

    /// 滑块的位置换成音量：平方一下，听起来才是均匀变响的。
    static func gain(_ level: Double) -> Float { Float(level * level) }

    static func load(_ name: String) -> AVAudioPCMBuffer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "m4a"),
              let file = try? AVAudioFile(forReading: url),
              file.processingFormat == format,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil
        else {
            assertionFailure("读不出声音 \(name)")
            return nil
        }
        return buffer
    }
}

/// 一段首尾相接、一直循环的声音。
nonisolated final class SoundLoop {
    let node = AVAudioPlayerNode()
    private let buffer: AVAudioPCMBuffer?

    /// 每次渐变一个号，换了号，旧的就不再往下走。
    private var fadeNumber = 0

    init(_ name: String, in engine: AVAudioEngine, to output: AVAudioNode) {
        buffer = SoundBank.load(name)
        engine.attach(node)
        engine.connect(node, to: output, format: SoundBank.format)
    }

    /// 引擎每次重新转起来以后都要叫一次。
    func restart() {
        guard let buffer else { return }
        node.stop()
        node.scheduleBuffer(buffer, at: nil, options: .loops)
        node.play()
    }

    /// 音量渐变，换背景声时用。和别的一样，只在 `SoundBank.queue` 上叫。
    func fade(to target: Float, over seconds: Double, then done: (() -> Void)? = nil) {
        fadeNumber += 1
        step(1, of: 30, from: node.volume, to: target, over: seconds, number: fadeNumber, then: done)
    }

    private func step(_ i: Int, of steps: Int, from start: Float, to target: Float, over seconds: Double, number: Int, then done: (() -> Void)?) {
        nonisolated(unsafe) let work = { [self] in
            guard number == fadeNumber else { return }
            node.volume = start + (target - start) * Float(i) / Float(steps)
            if i < steps { step(i + 1, of: steps, from: start, to: target, over: seconds, number: number, then: done) } else { done?() }
        }
        SoundBank.queue.asyncAfter(deadline: .now() + seconds / Double(steps)) { work() }
    }
}
