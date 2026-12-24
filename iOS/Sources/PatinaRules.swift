import Foundation
#if os(iOS)
import AVFoundation
#endif

func activePlayInterval(since previous: Date?, at now: Date, degrees: Double) -> TimeInterval {
    guard degrees.isFinite, abs(degrees) >= 0.08, let previous else { return 0 }
    let elapsed = now.timeIntervalSince(previous)
    guard elapsed.isFinite, elapsed > 0, elapsed <= 0.5 else { return 0 }
    return min(elapsed, 0.15)
}

struct CircleCounter {
    private(set) var remainder = 0.0

    mutating func add(_ degrees: Double) -> Int {
        guard degrees.isFinite, abs(degrees) > 0 else { return 0 }
        remainder += abs(degrees)
        let circles = Int(abs(remainder) / 360)
        guard circles > 0 else { return 0 }
        remainder -= (remainder < 0 ? -1 : 1) * Double(circles * 360)
        return circles
    }

    mutating func reset() {
        remainder = 0
    }
}

enum PatinaRules {
    static let thresholds: [Double] = [0, 80, 240, 600, 1200, 2500, 6000, 16000, 36000, 68000]
    static let liftCount = 240.0

    static func stage(at count: Double) -> Int {
        (thresholds.lastIndex { count >= $0 } ?? 0) + 1
    }

    static func progress(at count: Double) -> Double {
        let stage = stage(at: count)
        guard stage < thresholds.count else { return 1 }
        let start = thresholds[stage - 1]
        return min(1, max(0, (count - start) / (thresholds[stage] - start)))
    }

    static func blend(at count: Double) -> Double {
        let stage = stage(at: count)
        guard stage < thresholds.count else { return 1 }
        return (Double(stage - 1) + progress(at: count)) / Double(thresholds.count - 1)
    }

    static func patina(at count: Double, lifted: Bool) -> Double {
        lifted ? 0.42 + 0.58 * blend(at: count) : blend(at: count)
    }

    static func lifted(_ saved: [String]?, totals: [String: Double]) -> Set<String> {
        Set(saved ?? totals.filter { $0.value >= liftCount }.map(\.key))
    }
}

#if os(iOS)
enum SoundSession {
    private(set) static var playsThrough = false

    static func apply() throws {
        try AVAudioSession.sharedInstance().setCategory(playsThrough ? .playback : .ambient, options: .mixWithOthers)
    }

    static func update(soundscape: Bool, autoKnock: Bool) {
        let next = soundscape || autoKnock
        guard next != playsThrough else { return }
        playsThrough = next
        try? apply()
    }
}
#endif
