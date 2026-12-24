import AVFoundation
import CoreHaptics

@available(iOS 18, *)
@MainActor final class StageFeel {
    enum Age: String, CaseIterable {
        case new, mid, old
        init(patina: Double) { self = patina < 0.3 ? .new : (patina < 0.72 ? .mid : .old) }
        var sharpness: Float { switch self { case .new: 0.42; case .mid: 0.62; case .old: 0.88 } }
    }

    private struct Bank: @unchecked Sendable {
        static let layout: [(count: Int, frames: AVAudioFrameCount)] = [(24, 4320), (24, 2640), (24, 2640)]
        let knocks, scrapes, rolls: [AVAudioPCMBuffer]
    }

    var volume = 0.8
    var hapticsOn = true
    var age = Age.new

    private var engine = AVAudioEngine()
    private var shots: [AVAudioPlayerNode] = []
    private var brushes: [AVAudioPlayerNode] = []
    private let queue = DispatchQueue(label: "stage.audio", qos: .userInteractive)
    private var banks: [String: [Age: Bank]] = [:]
    private var name = ""
    private var nextShot = 0
    private var nextBrush = 0
    private var lastPick = -1
    private var lastBrush = -1
    private var awake = false
    private var waking = false
    private var watchers: [NSObjectProtocol] = []
    private var haptics: CHHapticEngine?
    private var hapticsRunning = false
    private var hapticsStarting = false
    private var continuous = 0.0

    func prepare() {
        guard shots.isEmpty else { return }
        wire()
        watch()
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics, let device = try? CHHapticEngine() else { return }
        device.playsHapticsOnly = true
        device.stoppedHandler = { [weak self] _ in Task { @MainActor in self?.hapticsLost() } }
        device.resetHandler = { [weak self] in Task { @MainActor in self?.hapticsLost() } }
        haptics = device
    }

    func use(_ name: String) async {
        self.name = name
        guard name != "fish", banks[name] == nil else { return }
        banks[name] = try? await Task.detached(priority: .userInitiated) {
            try Dictionary(uniqueKeysWithValues: Age.allCases.map { ($0, try Self.bank("bank-\(name)-\($0.rawValue)")) })
        }.value
    }

    func wake() {
        awake = true
        startHaptics()
        guard !shots.isEmpty, !waking, !engine.isRunning else { return }
        waking = true
        let engine = engine
        queue.async { [weak self] in
            try? SoundSession.apply()
            try? AVAudioSession.sharedInstance().setActive(true)
            try? AVAudioSession.sharedInstance().setPreferredIOBufferDuration(0.005)
            let started = (try? engine.start()) != nil
            Task { @MainActor in self?.audioStarted(started) }
        }
    }

    func sleep() {
        awake = false
        continuous = 0
        haptics?.stop()
        hapticsRunning = false
        guard !waking else { return }
        let engine = engine
        queue.async {
            engine.pause()
            try? AVAudioSession.sharedInstance().setPreferredIOBufferDuration(0.023)
        }
    }

    private func audioStarted(_ started: Bool) {
        waking = false
        guard started else { return }
        guard awake else { sleep(); return }
        (shots + brushes).forEach { $0.play() }
    }

    private func startHaptics() {
        guard let haptics, !hapticsRunning, !hapticsStarting else { return }
        hapticsStarting = true
        haptics.start { [weak self] error in
            let started = error == nil
            Task { @MainActor in self?.hapticsStarted(started) }
        }
    }

    private func hapticsStarted(_ started: Bool) {
        hapticsStarting = false
        hapticsRunning = started && awake
        if started, !awake { haptics?.stop() }
    }

    private func hapticsLost() {
        hapticsRunning = false
        if awake { startHaptics() }
    }

    private func wire() {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false) else { return }
        engine = AVAudioEngine()
        shots = (0..<4).map { _ in AVAudioPlayerNode() }
        brushes = (0..<6).map { _ in AVAudioPlayerNode() }
        for node in shots + brushes {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
        }
    }

    private func watch() {
        let center = NotificationCenter.default
        watchers = [
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resumeIfAwake() }
            },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let ended = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.ended.rawValue
                MainActor.assumeIsolated { if ended { self?.resumeIfAwake() } }
            },
            center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.wire()
                    self?.resumeIfAwake()
                }
            },
        ]
    }

    private func resumeIfAwake() {
        if awake { wake() }
    }

    func touch() {
        pulse(0.30, 0.25)
    }

    func play(_ contact: RigContact) {
        let bank = banks[name]?[age]
        switch contact.kind {
        case .knock:
            pulse(Float(0.30 + 0.70 * contact.strength), age.sharpness)
            guard let bank else { return }
            let layer = contact.strength < 0.3 ? 0 : (contact.strength < 0.65 ? 1 : 2)
            var pick = layer * 8 + contact.walnut + 2 * Int.random(in: 0..<4)
            if pick == lastPick { pick = layer * 8 + (pick + 2) % 8 }
            lastPick = pick
            sound(bank.knocks[pick], on: shots[nextShot], volume: 0.14 + 0.86 * pow(contact.strength, 1.3))
            nextShot = (nextShot + 1) % shots.count
        case .scrape, .roll:
            if contact.felt { pulse(Float((0.07 + 0.16 * contact.strength) * (continuous > 75 ? 0.6 : 1)), 0.34) }
            guard let bank else { return }
            let touching = contact.kind == .scrape, source = touching ? bank.scrapes : bank.rolls
            var pick = Int.random(in: 0..<source.count)
            if pick == lastBrush { pick = (pick + 1) % source.count }
            lastBrush = pick
            let level = (touching ? 0.34 : 0.20) * contact.strength.squareRoot() * pow(10, .random(in: -7...3) / 20) * (Int.random(in: 0..<14) == 0 ? 2 : 1)
            sound(source[pick], on: brushes[nextBrush], volume: min(0.7, level))
            nextBrush = (nextBrush + 1) % brushes.count
        }
    }

    func track(spin: Double, dt: Double) {
        continuous = abs(spin) > 0.3 ? continuous + dt : 0
    }

    private func sound(_ buffer: AVAudioPCMBuffer, on node: AVAudioPlayerNode, volume: Double) {
        guard self.volume > 0, engine.isRunning else { return }
        node.volume = Float(volume * self.volume)
        node.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !node.isPlaying { node.play() }
    }

    private func pulse(_ intensity: Float, _ sharpness: Float) {
        guard hapticsOn, hapticsRunning, let haptics else { return }
        let event = CHHapticEvent(eventType: .hapticTransient,
                                  parameters: [.init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness)],
                                  relativeTime: 0)
        guard let pattern = try? CHHapticPattern(events: [event], parameters: []), let player = try? haptics.makePlayer(with: pattern) else { return }
        do { try player.start(atTime: CHHapticTimeImmediate) } catch { hapticsLost() }
    }

    nonisolated private static func bank(_ name: String) throws -> Bank {
        let file = try AVAudioFile(forReading: StageAsset.url(name, "wav"))
        let groups = try Bank.layout.map { slot in
            try (0..<slot.count).map { _ in
                guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: slot.frames) else { throw StageAssetError.unreadable(name) }
                try file.read(into: buffer, frameCount: slot.frames)
                guard buffer.frameLength == slot.frames else { throw StageAssetError.unreadable(name) }
                return buffer
            }
        }
        return Bank(knocks: groups[0], scrapes: groups[1], rolls: groups[2])
    }
}
