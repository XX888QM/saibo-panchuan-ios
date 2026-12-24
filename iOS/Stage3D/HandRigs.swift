import Foundation

struct GourdRig {
    static let girth = 1.12
    private(set) var angle = 0.4
    private(set) var spin = 0.0
    private(set) var slide = 0.0
    private(set) var lean = 0.0
    private(set) var pushing = false
    private var slideSpeed = 0.0
    private var leanSpeed = 0.0
    private var pending = 0.0
    private var pendingLean = 0.0
    private var rubbed = 0.0
    private var rubStep = 0.08
    private var felt = 0.0

    var isStill: Bool { pending == 0 && pendingLean == 0 && spin == 0 && (pushing || (slide == 0 && lean == 0)) }

    mutating func begin() {
        pushing = true
        pending = 0
        pendingLean = 0
    }

    mutating func push(across: Double, along: Double) {
        guard pushing, across.isFinite, along.isFinite else { return }
        pending += max(-4, min(4, across))
        pendingLean += max(-4, min(4, along))
    }

    mutating func end() {
        pushing = false
        pending = 0
        pendingLean = 0
    }

    mutating func face(_ angle: Double) {
        if angle.isFinite { self.angle = angle }
    }

    mutating func halt() {
        end()
        spin = 0
        slide = 0
        lean = 0
        slideSpeed = 0
        leanSpeed = 0
    }

    mutating func step(_ dt: Double) -> [RigContact] {
        guard dt > 0, !isStill else { return [] }
        let before = angle
        if pushing {
            let share = 1 - exp(-34 * dt)
            let move = abs(pending) < 1e-5 ? pending : pending * share, tip = abs(pendingLean) < 1e-5 ? pendingLean : pendingLean * share
            pending -= move
            pendingLean -= tip
            angle += move / Self.girth
            spin += (move / Self.girth / dt - spin) * (1 - exp(-50 * dt))
            if pending == 0, abs(spin) < 0.01 { spin = 0 }
            slide = max(-0.42, min(0.42, slide + move * 0.22)) * exp(-2.4 * dt)
            lean = max(-0.16, min(0.16, lean + tip * 0.10)) * exp(-3 * dt)
        } else {
            spin = max(0, abs(spin) * exp(-3.4 * dt) - 0.9 * dt) * (spin < 0 ? -1 : 1)
            angle += spin * dt
            slideSpeed += (-70 * slide - 11 * slideSpeed) * dt
            slide += slideSpeed * dt
            leanSpeed += (-90 * lean - 11 * leanSpeed) * dt
            lean += leanSpeed * dt
            if abs(slide) < 0.002, abs(slideSpeed) < 0.02 { slide = 0; slideSpeed = 0 }
            if abs(lean) < 0.001, abs(leanSpeed) < 0.02 { lean = 0; leanSpeed = 0 }
        }
        let rolled = abs(angle - before)
        rubbed += rolled
        felt += rolled
        guard rubbed > rubStep, abs(spin) > 0.25 else { return [] }
        rubbed = 0
        rubStep = 0.05 + 0.16 * abs(sin(angle * 37.3))
        let touch = felt > 0.34
        if touch { felt = 0 }
        return [.init(kind: .roll, strength: min(1, abs(spin) / 7), walnut: 0, felt: touch)]
    }
}

struct FishRig {
    static let strikeTime = 0.09
    private(set) var mallet = 0.0
    private(set) var recoil = 0.0
    private var clock = 10.0
    private var from = 0.0
    private var recoilSpeed = 0.0

    var isStill: Bool { clock >= 0.6 && recoil == 0 }
    var landed: Bool { clock >= Self.strikeTime }

    mutating func strike() {
        from = mallet
        clock = 0
    }

    mutating func step(_ dt: Double) {
        guard dt > 0, !isStill else { return }
        let was = clock
        clock += dt
        if clock < Self.strikeTime {
            let t = clock / Self.strikeTime
            let lift = max(from, 0.18) * (1 - t) + 0.10 * sin(t * .pi)
            mallet = lift * (1 - t * t)
        } else {
            if was < Self.strikeTime { recoilSpeed = 1.5 }
            let t = clock - Self.strikeTime
            mallet = 0.34 * exp(-t * 7) * abs(sin(t * 15))
            if clock >= 0.6 { mallet = 0 }
        }
        recoilSpeed += (-520 * recoil - 26 * recoilSpeed) * dt
        recoil += recoilSpeed * dt
        if clock >= 0.45, abs(recoil) < 0.0006 { recoil = 0; recoilSpeed = 0 }
    }
}
