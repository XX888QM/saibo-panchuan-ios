import Foundation

struct StrandRig {
    static let slack = 1.055
    static let stiffness = 150.0
    static let damping = 9.5
    static let lagLimit = 0.24
    static let edge = 0.54

    let count: Int
    let pitch: Double
    private(set) var offset = 0.0
    private(set) var speed = 0.0
    private(set) var lag = 0.0
    private(set) var pushing = false
    private(set) var passed = 0
    private(set) var rolls: [Double]
    private var lagSpeed = 0.0
    private var pending = 0.0
    private var pendingRoll = 0.0
    private var rollSpeed = 0.0
    private var detent = 0
    private var goal = 0.0
    private var armed = false
    private var rubbed = 0.0
    private var rubStep = 0.05
    private var felt = 0.0

    init(count: Int, pitch: Double) {
        self.count = max(1, count)
        self.pitch = pitch
        rolls = (0..<max(1, count)).map { ((Double($0) * 0.381966).truncatingRemainder(dividingBy: 1) + Double(($0 * $0 * 7 + $0 * 3) % 5)) * 2 * .pi / 5 }
    }

    var isStill: Bool { pending == 0 && pendingRoll == 0 && speed == 0 && lag == 0 && rollSpeed == 0 && (pushing || offset == goal) }

    mutating func begin() {
        pushing = true
        pending = 0
        speed = 0
        lagSpeed = 0
        armed = false
    }

    mutating func push(travel: Double, across: Double) {
        guard pushing, travel.isFinite, across.isFinite else { return }
        pending += max(-6 * pitch, min(6 * pitch, travel))
        pendingRoll += across
    }

    mutating func end() {
        guard pushing else { return }
        pushing = false
        pending = 0
        pendingRoll = 0
        goal = (offset + max(-0.55, min(0.55, speed * 0.06))).rounded()
        armed = abs(lag) > 0.02 || abs(offset - goal) > 0.08
    }

    mutating func halt() {
        pushing = false
        pending = 0
        pendingRoll = 0
        speed = 0
        lag = 0
        lagSpeed = 0
        rollSpeed = 0
        offset = offset.rounded()
        goal = offset
        settleDetent()
    }

    mutating func takePassed() -> Int {
        defer { passed = 0 }
        return passed
    }

    mutating func step(_ dt: Double, under grab: Double = 0) -> [RigContact] {
        guard dt > 0, !isStill else { return [] }
        var contacts: [RigContact] = []
        let before = offset
        if pushing {
            let share = 1 - exp(-48 * dt)
            let move = abs(pending) < 1e-5 ? pending : pending * share
            pending -= move
            offset += move / pitch
            speed += (move / pitch / dt - speed) * (1 - exp(-40 * dt))
            if pending == 0, abs(speed) < 0.01 { speed = 0 }
            lag = max(-Self.lagLimit, min(Self.lagLimit, lag + move * 0.30)) * exp(-5 * dt)
            if abs(lag) < 1e-4 { lag = 0 }
            let turn = abs(pendingRoll) < 1e-5 ? pendingRoll : pendingRoll * share
            pendingRoll -= turn
            rollSpeed += (turn / dt - rollSpeed) * (1 - exp(-30 * dt))
            if pendingRoll == 0, abs(rollSpeed) < 0.01 { rollSpeed = 0 }
            rollNear(turn, grab)
        } else {
            speed += (Self.stiffness * (goal - offset) - Self.damping * speed) * dt
            offset += speed * dt
            let was = lag
            lagSpeed += (-Self.stiffness * lag - Self.damping * 0.8 * lagSpeed) * dt
            lag += lagSpeed * dt
            if armed, (before - goal) * (offset - goal) <= 0 || was * lag < 0 {
                armed = false
                contacts.append(.init(kind: .knock, strength: min(0.42, 0.12 + abs(speed) * 0.05 + abs(lagSpeed) * 0.05), walnut: 0))
            }
            if abs(goal - offset) < 0.002, abs(speed) < 0.03 { offset = goal; speed = 0 }
            if abs(lag) < 0.002, abs(lagSpeed) < 0.03 { lag = 0; lagSpeed = 0 }
            rollSpeed *= exp(-6 * dt)
            if abs(rollSpeed) < 0.02 { rollSpeed = 0 }
            rollNear(rollSpeed * dt, grab)
        }
        let moved = offset - before
        for index in rolls.indices { rolls[index] += moved * 0.42 }
        while abs(offset - Double(detent)) > Self.edge {
            detent += offset > Double(detent) ? 1 : -1
            guard pushing || abs(speed) > 1.5 else { continue }
            passed += 1
            let marker = Self.wrap(Int(grab.rounded()) - detent, count) == 0
            contacts.append(.init(kind: .knock, strength: min(1, 0.26 + min(1, abs(speed) / 9) * 0.6 + (marker ? 0.25 : 0)), walnut: detent & 1))
        }
        rubbed += abs(moved) + abs(rollSpeed) * dt * 0.3
        felt += abs(moved)
        if rubbed > rubStep {
            rubbed = 0
            let chance = abs(sin(offset * 91.7 + Double(detent) * 3.1))
            rubStep = 0.035 + 0.11 * chance
            contacts.append(.init(kind: .roll, strength: min(1, 0.1 + abs(speed) / 9), walnut: 0, felt: felt > 0.3))
            if felt > 0.3 { felt = 0 }
        }
        return contacts
    }

    func arc(bead index: Int, under grab: Double) -> Double {
        let slot = Double(index) + offset, turns = Double(count)
        var near = (slot - grab).truncatingRemainder(dividingBy: turns)
        if near > turns / 2 { near -= turns } else if near < -turns / 2 { near += turns }
        return slot * pitch + lag * (exp(-(near / 2.3) * (near / 2.3)) - 1)
    }

    mutating func turn(_ angle: Double) {
        for index in rolls.indices { rolls[index] += angle }
    }

    static func wrap(_ value: Int, _ count: Int) -> Int { ((value % count) + count) % count }

    private mutating func rollNear(_ turn: Double, _ grab: Double) {
        guard turn != 0 else { return }
        let center = Int((grab - offset).rounded())
        for step in -2...2 {
            let weight = exp(-Double(step * step) * 0.9)
            rolls[Self.wrap(center + step, count)] += turn * weight
        }
    }

    private mutating func settleDetent() { detent = Int(offset.rounded()) }
}
