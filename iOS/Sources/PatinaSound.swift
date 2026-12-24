import AVFoundation
import UIKit

final class PatinaSound {
    var hapticsEnabled = true
    private static let sampleRate: Double = 44100
    private static let grindBaseVolume: Float = 0.04
    private static let burstGain: Float = 1.7
    private static let grindLowpassHz: Float = 900
    private static let grindSmooth = 0.05
    private static let knockGap = 0.040
    private static let tickGap = 0.025
    private static let woodenFishGap = 0.095
    private static let hapticGap = 0.080
    private static let minHitSpeed = 60.0

    private var engine = AVAudioEngine()
    private var grindNode = AVAudioPlayerNode()
    private var grindEQ = AVAudioUnitEQ(numberOfBands: 1)
    private var shotNodes = (0..<5).map { _ in AVAudioPlayerNode() }
    private let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    private var grindNoise: AVAudioPCMBuffer?
    private var burstNoise: [Float] = []
    private var sandalwoodSamples: [AVAudioPCMBuffer] = []
    private var sandalwoodRub: AVAudioPCMBuffer?
    private var sandalwoodRubPlaying = false
    private var sandalwoodSampleIndex = 0
    private var woodenFishPlayers: [String: [AVAudioPlayer]] = [:]
    private var woodenFishPlayerIndexes: [String: Int] = [:]
    private var started = false
    private var grindArmed = false
    private var suspended = false
    private var lastTheta: Double?
    private var lastItem: Item?
    private var lastKnockAt = Date.distantPast
    private var lastTickAt = Date.distantPast
    private var lastWoodenFishAt = Date.distantPast
    private var lastHapticAt = Date.distantPast
    private var lastSandalwoodTouchAt = Date.distantPast
    private var grindGain: Float = 0
    private var grindMul: Float = 1
    private var feelKey = ""
    private var shotIndex = 0
    private var observers: [NSObjectProtocol] = []
    private let haptic = UIImpactFeedbackGenerator(style: .light)
    private let solidHaptic = UIImpactFeedbackGenerator(style: .rigid)
    private let softHaptic = UIImpactFeedbackGenerator(style: .soft)
    private let beadHaptic = UIImpactFeedbackGenerator(style: .medium)

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func prewarm() {
        guard !suspended else { return }
        guard ensureReady() else { return }
        for tone in WoodenFishTone.allCases {
            _ = players(for: tone)
        }
    }

    func update(item: Item, theta: Double, speed: Double, muted: Bool, volume: Double, dt: TimeInterval) {
        if lastItem != item {
            lastTheta = nil
            lastItem = item
            if item.isWoodenFish {
                stopPanSounds()
            } else {
                stopShots()
            }
        }
        if item.isWoodenFish {
            lastTheta = theta
            return
        }
        if suspended {
            silence()
            lastTheta = theta
            return
        }

        let previousTheta = lastTheta
        if muted { silence() }
        let crossed = previousTheta.map { Self.crossings(from: $0, to: theta, period: item.soundPeriod) } ?? 0
        if crossed > 0, abs(speed) >= Self.minHitSpeed {
            vibrate(intensity: min(1, abs(speed) / 720), item: item)
        }
        if muted { lastTheta = theta; return }

        let intensity = min(1, abs(speed) / 720)
        if intensity < 0.02, !started {
            lastTheta = theta
            return
        }
        guard ensureReady() else { return }

        applyFeel(speed: speed, item: item)
        let grindIn = intensity * (item == .walnut ? 1.0 : (item == .sandalwood ? 0.16 : 0.6))
        updateGrind(grindIn: grindIn, volume: volume, dt: dt)

        if let previous = lastTheta, abs(speed) >= Self.minHitSpeed {
            let crossed = Self.crossings(from: previous, to: theta, period: item.soundPeriod)
            if crossed > 0 {
                if item == .walnut {
                    knock(intensity: intensity, volume: volume)
                } else {
                    tick(intensity: intensity, volume: volume)
                }
            }
        }
        lastTheta = theta
    }

    func silence() {
        stopPanSounds()
        woodenFishPlayers.values.flatMap { $0 }.forEach { $0.stop() }
    }

    private func stopPanSounds() {
        grindGain = 0
        grindNode.volume = 0
        lastTheta = nil
        grindArmed = false
        sandalwoodRubPlaying = false
        if grindNode.isPlaying { grindNode.pause() }
        stopShots()
    }

    func reset() {
        lastTheta = nil
        lastItem = nil
        lastSandalwoodTouchAt = .distantPast
        silence()
    }

    func suspend() {
        suspended = true
        silence()
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    func resume() {
        suspended = false
    }

    func prepareSandalwoodTouch() {
        guard hapticsEnabled, !suspended else { return }
        haptic.impactOccurred(intensity: 0.29)
        beadHaptic.prepare()
    }

    func sandalwoodTouch(intensity: Double, muted: Bool, volume: Double) {
        guard !suspended else { return }
        let now = Date()
        guard now.timeIntervalSince(lastSandalwoodTouchAt) >= 0.036 else { return }
        lastSandalwoodTouchAt = now

        let strength = max(0, min(1, intensity))
        if hapticsEnabled {
            beadHaptic.impactOccurred(intensity: CGFloat(0.42 + strength * 0.53))
            beadHaptic.prepare()
        }
        guard !muted, volume > 0.001, ensureReady(), !sandalwoodSamples.isEmpty else { return }
        let sample = sandalwoodSamples[sandalwoodSampleIndex % sandalwoodSamples.count]
        sandalwoodSampleIndex = (sandalwoodSampleIndex + 1) % sandalwoodSamples.count
        playShot(sample, volume: Float(min(1, volume) * (0.57 + strength * 0.48)))
    }

    func updateSandalwoodRub(speed: Double, muted: Bool, volume: Double, dt: TimeInterval) {
        let movement = abs(speed)
        guard !suspended, !muted, volume > 0.001, movement >= 6 else {
            endSandalwoodRub()
            return
        }
        guard ensureReady(), let sandalwoodRub else { return }
        if !sandalwoodRubPlaying || !grindNode.isPlaying {
            grindNode.stop()
            feelKey = ""
            configureEQ(1850)
            grindNode.volume = 0
            grindNode.scheduleBuffer(sandalwoodRub, at: nil, options: [.loops])
            grindNode.play()
            sandalwoodRubPlaying = true
        }
        let target = Float(min(1, volume) * (0.025 + 0.13 * sqrt(min(1, movement / 480))))
        grindGain += (target - grindGain) * Float(min(1, dt * 28))
        grindNode.volume = grindGain
    }

    func endSandalwoodRub() {
        guard sandalwoodRubPlaying else { return }
        grindGain = 0
        grindNode.volume = 0
        grindNode.stop()
        grindArmed = false
        sandalwoodRubPlaying = false
    }

    func cordSnap(item: Item, intensity: Double, muted: Bool, volume: Double) {
        guard !suspended, intensity > 0.15 else { return }
        vibrate(intensity: intensity * 0.7, item: item)
        guard !muted, ensureReady() else { return }
        tick(intensity: intensity * 0.6, volume: volume)
    }

    func malaBell(muted: Bool, volume: Double) {
        guard !suspended else { return }
        if hapticsEnabled { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        guard !muted, volume > 0.001, ensureReady() else { return }
        let players = players(for: .temple)
        guard let player = players.first(where: { !$0.isPlaying }) ?? players.first else { return }
        player.currentTime = 0
        player.volume = Float(min(1, max(0, volume) * 1.2))
        player.play()
    }

    func woodenFishHit(tone: WoodenFishTone, muted: Bool, volume: Double) {
        stopPanSounds()
        guard !suspended else { return }
        let now = Date()
        guard now.timeIntervalSince(lastWoodenFishAt) >= Self.woodenFishGap else { return }
        lastWoodenFishAt = now
        vibrate(intensity: 0.62, item: .woodenFish)
        guard !muted, volume > 0.001, ensureReady() else { return }
        let key = tone.rawValue
        let players = players(for: tone)
        guard !players.isEmpty else { return }
        let index = woodenFishPlayerIndexes[key] ?? 0
        let player = players[index % players.count]
        woodenFishPlayerIndexes[key] = index + 1
        player.currentTime = 0
        player.volume = Float(min(1, max(0, volume) * 1.4))
        player.play()
    }

    private func players(for tone: WoodenFishTone) -> [AVAudioPlayer] {
        let key = tone.rawValue
        if let players = woodenFishPlayers[key] { return players }
        guard let url = Bundle.main.url(forResource: tone.resourceName, withExtension: "wav") else { return [] }
        let players = (0..<tone.playerCount).compactMap { _ -> AVAudioPlayer? in
            guard let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
            player.prepareToPlay()
            return player
        }
        woodenFishPlayers[key] = players
        return players
    }

    private func ensureReady() -> Bool {
        if started, engine.isRunning { return true }
        do {
            let session = AVAudioSession.sharedInstance()
            try SoundSession.apply()
            try session.setActive(true)
            if !started {
                makeNoise()
                configureEQ(Self.grindLowpassHz)
                engine.attach(grindNode)
                engine.attach(grindEQ)
                engine.connect(grindNode, to: grindEQ, format: format)
                engine.connect(grindEQ, to: engine.mainMixerNode, format: format)
                grindNode.volume = 0
                for node in shotNodes {
                    engine.attach(node)
                    engine.connect(node, to: engine.mainMixerNode, format: format)
                    node.volume = 0
                }
                watchSession()
                started = true
            } else {
                grindArmed = false
            }
            grindNode.volume = 0
            try engine.start()
            for node in shotNodes where !node.isPlaying { node.play() }
            haptic.prepare()
            return true
        } catch {
            return false
        }
    }

    private func makeNoise() {
        grindNoise = Self.whiteNoiseBuffer(seconds: 1, format: format)
        burstNoise = Self.whiteNoise(frames: Int(Self.sampleRate * 0.08))
        sandalwoodSamples = [470.0, 565.0, 515.0, 620.0].compactMap { makeSandalwoodSample(frequency: $0) }
        sandalwoodRub = makeSandalwoodRub()
    }

    private func configureEQ(_ hz: Float) {
        let band = grindEQ.bands[0]
        band.filterType = .lowPass
        band.frequency = hz
        band.bandwidth = Self.octaves(fromQ: 0.8)
        band.bypass = false
    }

    private func applyFeel(speed: Double, item: Item) {
        let absSpeed = abs(speed)
        let key: String
        let mul: Float
        let hz: Float
        if absSpeed < 180 {
            key = "soft"
            mul = 0.9
            hz = 760
        } else if absSpeed <= 480 {
            key = "round"
            mul = 1.08
            hz = 1050
        } else {
            key = "bright"
            mul = 0.95
            hz = 1350
        }
        let materialKey = item.id + key
        guard materialKey != feelKey else { return }
        feelKey = materialKey
        grindMul = mul
        let material: Float = item == .sandalwood ? 0.65 : (item == .bodhi ? 1.35 : 1)
        configureEQ(hz * material)
    }

    private func updateGrind(grindIn: Double, volume: Double, dt: TimeInterval) {
        armGrindIfNeeded()
        let target = Float(max(0, min(1, grindIn))) * Self.grindBaseVolume * grindMul * Float(max(0, volume))
        let alpha = Float(1 - exp(-max(dt, 0) / Self.grindSmooth))
        grindGain += (target - grindGain) * min(1, alpha)
        if abs(grindGain - target) < 0.002 { grindGain = target }
        grindNode.volume = grindGain
    }

    private func armGrindIfNeeded() {
        guard !grindArmed || !grindNode.isPlaying, let buffer = grindNoise else { return }
        grindNode.stop()
        grindNode.volume = grindGain
        grindNode.scheduleBuffer(buffer, at: nil, options: [.loops])
        grindNode.play()
        grindArmed = true
    }

    private func knock(intensity: Double, volume: Double) {
        let now = Date()
        guard now.timeIntervalSince(lastKnockAt) >= Self.knockGap else { return }
        lastKnockAt = now
        playBurst(intensity: intensity, volume: volume, isTick: false)
    }

    private func tick(intensity: Double, volume: Double) {
        let now = Date()
        guard now.timeIntervalSince(lastTickAt) >= Self.tickGap else { return }
        lastTickAt = now
        playBurst(intensity: intensity, volume: volume, isTick: true)
    }

    private func playBurst(intensity: Double, volume: Double, isTick: Bool) {
        guard volume > 0.001, let buffer = renderBurst(intensity: intensity, isTick: isTick) else { return }
        playShot(buffer, volume: Float(max(0, volume)) * Self.burstGain)
    }

    private func playShot(_ buffer: AVAudioPCMBuffer, volume: Float) {
        let node = shotNodes[shotIndex % shotNodes.count]
        shotIndex += 1
        if !node.isPlaying { node.play() }
        node.volume = volume
        node.scheduleBuffer(buffer, at: nil, options: [.interrupts])
    }

    private func makeSandalwoodSample(frequency: Double) -> AVAudioPCMBuffer? {
        let duration = 0.037
        let frames = AVAudioFrameCount(duration * Self.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames), let dst = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let texture = Self.lowpass(Array(burstNoise.prefix(Int(frames))), cutoff: frequency * 3.2, q: 0.9, sampleRate: Self.sampleRate)
        for (index, noise) in texture.enumerated() {
            let time = Double(index) / Self.sampleRate
            let phase = 2 * Double.pi * frequency * time
            let wood = 0.44 * sin(phase) + 0.15 * sin(phase * 2.19)
            let edge = min(1, time / 0.0015, (duration - time) / 0.004)
            dst[index] = Float(edge * (wood * exp(-time / 0.007) + Double(noise) * 0.62 * exp(-time / 0.009)))
        }
        return buffer
    }

    private func makeSandalwoodRub() -> AVAudioPCMBuffer? {
        let duration = 0.48
        let frames = AVAudioFrameCount(duration * Self.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames), let dst = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let grain = Self.lowpass(Self.whiteNoise(frames: Int(frames)), cutoff: 1560, q: 1.1, sampleRate: Self.sampleRate)
        for (index, noise) in grain.enumerated() {
            let time = Double(index) / Self.sampleRate
            let uneven = 0.78 + 0.17 * sin(time * 2 * .pi * 13) + 0.05 * sin(time * 2 * .pi * 41)
            let edge = min(1, time / 0.008, (duration - time) / 0.008)
            dst[index] = noise * Float(uneven * edge)
        }
        return buffer
    }

    private func renderBurst(intensity: Double, isTick: Bool) -> AVAudioPCMBuffer? {
        let k = max(0, min(1, intensity))
        let material = lastItem == .sandalwood ? 0.65 : (lastItem == .bodhi ? 1.35 : 1.0)
        let cutoff = (isTick ? 2200 + 1000 * k : 600 + 1200 * k) * material
        let decay = isTick ? (lastItem == .bodhi ? 0.023 : (lastItem == .sandalwood ? 0.026 : 0.04)) : 0.08
        let peak = (0.15 + 0.55 * k) * (isTick ? 0.7 : 1)
        let samples = Self.lowpass(burstNoise, cutoff: cutoff, q: 1, sampleRate: Self.sampleRate)
        let frames = samples.count
        guard
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
            let dst = buffer.floatChannelData
        else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        let dest = dst[0]
        let logEnd = log(0.001 / max(peak, 0.0011))
        let attack = 0.003
        for i in 0..<frames {
            let t = Double(i) / Self.sampleRate
            var env = t >= decay ? 0.001 : peak * exp(logEnd * (t / decay))
            if t < attack { env *= t / attack }
            dest[i] = samples[i] * Float(env)
        }
        return buffer
    }

    private func vibrate(intensity: Double, item: Item) {
        guard hapticsEnabled else { return }
        let now = Date()
        guard now.timeIntervalSince(lastHapticAt) >= Self.hapticGap else { return }
        lastHapticAt = now
        let strength = CGFloat(0.25 + 0.65 * max(0, min(1, intensity)))
        switch item {
        case .walnut, .woodenFish: solidHaptic.impactOccurred(intensity: strength)
        case .sandalwood: softHaptic.impactOccurred(intensity: strength * 0.8)
        case .bodhi, .vajra: haptic.impactOccurred(intensity: strength * 0.45)
        case .olivePit, .hulu: haptic.impactOccurred(intensity: strength * 0.8)
        }
    }

    private func stopShots() {
        for node in shotNodes { node.stop() }
    }

    private func resetAudioGraph() {
        engine = AVAudioEngine()
        grindNode = AVAudioPlayerNode()
        grindEQ = AVAudioUnitEQ(numberOfBands: 1)
        shotNodes = (0..<5).map { _ in AVAudioPlayerNode() }
        woodenFishPlayers.values.flatMap { $0 }.forEach { $0.stop() }
        woodenFishPlayers = [:]
        woodenFishPlayerIndexes = [:]
        started = false
        grindArmed = false
        sandalwoodRubPlaying = false
        grindGain = 0
        feelKey = ""
    }

    private func watchSession() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard
                let value = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                let type = AVAudioSession.InterruptionType(rawValue: value)
            else { return }
            if type == .began {
                self?.suspend()
            } else {
                let shouldResume = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                    .map { AVAudioSession.InterruptionOptions(rawValue: $0).contains(.shouldResume) } ?? true
                if shouldResume {
                    self?.resume()
                    self?.grindArmed = false
                }
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            self?.resetAudioGraph()
        })
    }

    private static func crossings(from oldTheta: Double, to newTheta: Double, period: Double) -> Int {
        guard period > 0 else { return 0 }
        return abs(Int(floor(newTheta / period)) - Int(floor(oldTheta / period)))
    }

    private static func octaves(fromQ q: Double) -> Float {
        Float(2 * asinh(1 / (2 * q)) / log(2))
    }

    private static func whiteNoise(frames: Int) -> [Float] {
        (0..<frames).map { _ in Float.random(in: -1..<1) }
    }

    private static func whiteNoiseBuffer(seconds: Double, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(sampleRate * seconds)
        guard
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
            let channels = buffer.floatChannelData
        else { return nil }
        buffer.frameLength = frames
        let dst = channels[0]
        for i in 0..<Int(frames) {
            dst[i] = Float.random(in: -1..<1)
        }
        return buffer
    }

    private static func lowpass(_ input: [Float], cutoff: Double, q: Double, sampleRate: Double) -> [Float] {
        let w0 = 2 * Double.pi * cutoff / sampleRate
        let cosw = cos(w0)
        let alpha = sin(w0) / (2 * q)
        let b0 = (1 - cosw) / 2
        let b1 = 1 - cosw
        let b2 = (1 - cosw) / 2
        let a0 = 1 + alpha
        let a1 = -2 * cosw
        let a2 = 1 - alpha
        let c0 = Float(b0 / a0)
        let c1 = Float(b1 / a0)
        let c2 = Float(b2 / a0)
        let d1 = Float(a1 / a0)
        let d2 = Float(a2 / a0)
        var x1: Float = 0
        var x2: Float = 0
        var y1: Float = 0
        var y2: Float = 0
        var output = [Float](repeating: 0, count: input.count)
        for i in 0..<input.count {
            let x0 = input[i]
            let y0 = c0 * x0 + c1 * x1 + c2 * x2 - d1 * y1 - d2 * y2
            output[i] = y0
            x2 = x1
            x1 = x0
            y2 = y1
            y1 = y0
        }
        return output
    }
}
