import AVFoundation

enum SoundscapeScene: String, CaseIterable, Identifiable {
    case rain, stream, pine, temple

    var id: String { rawValue }
    var title: String {
        switch self {
        case .rain: "雨夜"
        case .stream: "溪声"
        case .pine: "松风"
        case .temple: "古寺"
        }
    }
    var symbol: String {
        switch self {
        case .rain: "cloud.rain"
        case .stream: "water.waves"
        case .pine: "wind"
        case .temple: "bell"
        }
    }
}

final class AmbientPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var attached = false
    private(set) var isPlaying = false
    private var generation = 0
    private var buffer: AVAudioPCMBuffer?
    private var volume: Float = 1
    var onFailure: (() -> Void)?

    init() {
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if raw == AVAudioSession.InterruptionType.ended.rawValue { self?.resume() }
        }
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.resume()
        }
        center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.isPlaying else { return }
            self.isPlaying = false
            self.onFailure?()
        }
    }

    func start(_ scene: SoundscapeScene, volume: Float) {
        stop()
        generation += 1
        let token = generation
        let format = format
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let buffer = Self.render(scene, format: format)
            DispatchQueue.main.async {
                guard let self, token == self.generation, let buffer else { return }
                self.play(buffer, volume: volume)
            }
        }
    }

    func setVolume(_ volume: Float) {
        self.volume = max(0, min(1, volume))
        node.volume = self.volume
    }

    func stop() {
        generation += 1
        guard isPlaying else { return }
        node.stop()
        engine.stop()
        isPlaying = false
        buffer = nil
    }

    private func resume() {
        guard isPlaying, let buffer else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            if !engine.isRunning { try engine.start() }
            node.stop()
            node.volume = volume
            node.scheduleBuffer(buffer, at: nil, options: .loops)
            node.play()
        } catch {
            isPlaying = false
            onFailure?()
        }
    }

    private func play(_ buffer: AVAudioPCMBuffer, volume: Float) {
        do {
            let session = AVAudioSession.sharedInstance()
            try SoundSession.apply()
            try session.setActive(true)
            if !attached {
                engine.attach(node)
                engine.connect(node, to: engine.mainMixerNode, format: format)
                attached = true
            }
            try engine.start()
            self.buffer = buffer
            self.volume = volume
            node.volume = volume
            node.scheduleBuffer(buffer, at: nil, options: .loops)
            node.play()
            isPlaying = true
        } catch {
            isPlaying = false
            onFailure?()
        }
    }

    private static let sampleRate = 44_100.0
    private static let seconds = 24.0
    private static let fade = 1.5

    static func render(_ scene: SoundscapeScene, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let total = Int(sampleRate * (seconds + fade))
        var samples = [Float](repeating: 0, count: total)
        var rng = SystemRandomNumberGenerator()
        func white() -> Float { Float.random(in: -1...1, using: &rng) }

        switch scene {
        case .rain:
            var lp = Float(0), hp = Float(0), prev = Float(0)
            for i in 0..<total {
                lp += 0.35 * (white() - lp)
                hp = 0.985 * (hp + lp - prev); prev = lp
                samples[i] = hp * 0.32
            }
            let drops = Int(seconds + fade) * 26
            for _ in 0..<drops {
                let start = Int.random(in: 0..<total, using: &rng)
                let length = Int.random(in: 220...900, using: &rng)
                let amp = Float.random(in: 0.05...0.32, using: &rng)
                var smooth = Float(0)
                for j in 0..<length where start + j < total {
                    smooth += 0.5 * (white() - smooth)
                    samples[start + j] += smooth * amp * expf(-Float(j) / Float(length) * 5)
                }
            }
        case .stream:
            var brown = Float(0), band = Float(0), bandLow = Float(0)
            for i in 0..<total {
                let t = Double(i) / sampleRate
                brown = (brown + 0.02 * white()) * 0.998
                bandLow += 0.18 * (white() - bandLow)
                band += 0.06 * (bandLow - band)
                let swell = Float(0.55 + 0.25 * sin(2 * .pi * 0.21 * t) + 0.2 * sin(2 * .pi * 0.53 * t + 1.3))
                let gurgle = Float(max(0, sin(2 * .pi * 1.7 * t) * sin(2 * .pi * 0.37 * t)))
                samples[i] = brown * 2.6 * swell + (bandLow - band) * 0.45 * (0.3 + gurgle)
            }
        case .pine:
            var brown = Float(0), lp = Float(0)
            for i in 0..<total {
                let t = Double(i) / sampleRate
                brown = (brown + 0.02 * white()) * 0.997
                let gust = Float(0.35 + 0.65 * pow(0.5 + 0.5 * sin(2 * .pi * t / 12.5), 2))
                let cutoff = 0.02 + 0.06 * gust
                lp += cutoff * (brown * 3 - lp)
                samples[i] = lp * 2.2 * gust
            }
        case .temple:
            var brown = Float(0)
            for i in 0..<total {
                brown = (brown + 0.02 * white()) * 0.996
                samples[i] = brown * 0.9
            }
            let partials: [(ratio: Double, amp: Double, decay: Double)] = [(0.5, 0.35, 9), (1, 1, 7), (2.0, 0.45, 4.5), (2.76, 0.35, 3.2), (4.07, 0.2, 2), (5.4, 0.1, 1.4)]
            let f0 = 196.0
            for strike in [0.6, 12.6] {
                let start = Int(strike * sampleRate)
                let length = Int(10 * sampleRate)
                for j in 0..<length where start + j < total {
                    let t = Double(j) / sampleRate
                    var v = 0.0
                    for p in partials { v += p.amp * sin(2 * .pi * f0 * p.ratio * t) * exp(-t / p.decay * 2.2) }
                    let attack = min(1, t / 0.004)
                    samples[start + j] += Float(v * attack * 0.16)
                }
            }
        }

        let loop = Int(sampleRate * seconds)
        let fadeCount = total - loop
        for j in 0..<fadeCount {
            let w = Float(j) / Float(fadeCount)
            samples[j] = samples[j] * w + samples[loop + j] * (1 - w)
        }
        let peak = samples.prefix(loop).reduce(Float(0)) { max($0, abs($1)) }
        let gain = peak > 0 ? 0.7 / peak : 1
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(loop)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(loop)
        let channel = buffer.floatChannelData![0]
        for i in 0..<loop { channel[i] = samples[i] * gain }
        return buffer
    }
}
