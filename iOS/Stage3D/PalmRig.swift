import Foundation
import simd

struct RigContact: Equatable {
    enum Kind { case knock, scrape, roll }
    var kind: Kind
    var strength: Double
    var walnut: Int
    var felt = true
}

struct PalmRig {
    static let orbit = 1.06
    static let maxSpin = 4 * Double.pi
    static let rollRatio = 0.80
    static let follow = 26.0
    static let drag = 3.2
    static let dryFriction = 0.9
    static let gapStiffness = 1600.0
    static let gapDamping = 76.0
    static let foresight = 0.065
    static let quietGap = 0.036
    static let restitution = 0.15
    static let knockFloor = 0.50
    static let settleFloor = 0.12
    static let partedGap = 0.012
    static let knockSpacing = 0.14
    static let nestDepth = 0.16
    static let nestWidth = 1.9
    static let clothSink = 0.035

    let hulls: [[SIMD3<Double>]]
    private let relief: [[SIMD3<Float>]]
    private(set) var theta = 0.0
    private(set) var spin = 0.0
    private(set) var turned = 0.0
    private(set) var pushing = false
    private(set) var knocks = 0
    private(set) var attitudes: [simd_quatd]
    private var travel = 0.0
    private var pending = 0.0
    private var surge = 0.0
    private var roughness = 0.0
    private var distance: Double
    private var opening = 0.0
    private var contactDistance: Double
    private var sinceKnock = 1.0
    private var sinceLook = 1.0
    private var expected = 0.0
    private var parted = 0.0
    private var grainTravel = 0.0
    private var grainStep = 0.1
    private var feltTravel = 0.0
    private var sinceGrain = 1.0
    private var ringing = false
    private var wobble = 0.0
    private var wobbleAge = 0.0

    init(hulls: [[SIMD3<Double>]], attitudes: [simd_quatd], theta: Double = 0) {
        self.hulls = hulls.map { points in stride(from: 0, to: points.count, by: 3).map { points[$0] } }
        relief = hulls.map { $0.map { SIMD3<Float>($0) } }
        self.attitudes = attitudes
        self.theta = theta
        contactDistance = 0
        distance = 0
        contactDistance = separation(along: axis)
        distance = contactDistance
    }

    var isStill: Bool { pending == 0 && spin == 0 && wobble == 0 && abs(opening) < 1e-3 && (pushing || abs(gap) < 1e-3) }
    var circles: Double { turned / (2 * .pi) }
    var gap: Double { distance - contactDistance }
    private var axis: SIMD3<Double> { [cos(theta), 0, sin(theta)] }

    static func turn(from a: SIMD2<Double>, to b: SIMD2<Double>) -> Double {
        let angle = atan2(a.x * b.y - a.y * b.x, simd_dot(a, b))
        return angle * min(1, (simd_length(a) + simd_length(b)) / 2 / orbit)
    }

    static func clothHeight(_ x: Double, _ z: Double) -> Double {
        -nestDepth * exp(-(x * x + z * z) / (nestWidth * nestWidth))
    }

    mutating func begin() {
        pushing = true
        pending = 0
        wobble = 0
        ringing = false
    }

    mutating func push(_ angle: Double, dt: Double) {
        guard pushing, angle.isFinite, dt > 0 else { return }
        let limit = Self.maxSpin * dt
        let accepted = min(limit, max(-limit, angle))
        pending += accepted
        turned += abs(accepted)
    }

    mutating func end() {
        if pushing { ringing = abs(spin) > 4 || roughness > 0.3 }
        pushing = false
        pending = 0
    }

    mutating func place(_ attitude: simd_quatd, walnut: Int) {
        guard (0..<2).contains(walnut) else { return }
        attitudes[walnut] = simd_normalize(attitude)
        contactDistance = separation(along: axis)
        distance = contactDistance
        opening = 0
    }

    mutating func halt() {
        end()
        spin = 0
        surge = 0
        roughness = 0
        wobble = 0
        opening = 0
        distance = contactDistance
    }

    mutating func step(_ dt: Double) -> [RigContact] {
        guard dt > 0, !isStill else { return [] }
        var contacts: [RigContact] = []
        let before = spin
        if pushing {
            let move = abs(pending) < 1e-5 ? pending : pending * (1 - exp(-Self.follow * dt))
            pending -= move
            spin += (move / dt - spin) * (1 - exp(-60 * dt))
            if pending == 0, abs(spin) < 1e-3 { spin = 0 }
            advance(move)
        } else if spin != 0 {
            let slowed = max(0, abs(spin) * exp(-Self.drag * dt) - Self.dryFriction * dt)
            spin = slowed * (spin < 0 ? -1 : 1)
            advance(spin * dt)
            if spin == 0 { wobble = min(0.045, 0.012 + abs(before) * 0.2); wobbleAge = 0 }
        }
        surge += ((spin - before) / dt - surge) * (1 - exp(-dt / 0.035))
        if wobble != 0 {
            wobbleAge += dt
            if wobbleAge > 0.55 { wobble = 0 }
        }

        let needed = separation(along: axis)
        let growth = (needed - contactDistance) / dt
        contactDistance = needed
        let resting = abs(spin) < (pushing ? 0.05 : 1.3)
        roughness = max(roughness * exp(-dt / 0.22), Self.ramp(25, 80, abs(surge)), Self.ramp(8, 11, abs(spin)))
        var target = needed - 0.05
        sinceLook += dt
        if !resting {
            if sinceLook >= 1.0 / 90 {
                sinceLook = 0
                expected = max(foreseen(spin * Self.foresight / 2), foreseen(spin * Self.foresight), foreseen(spin * Self.foresight * 1.5))
            }
            let ahead = max(needed, expected)
            let margin = Self.quietGap + 0.014 * max(0, abs(spin) - 3.6)
            target = (ahead + margin) * (1 - roughness) + (needed - 0.12) * roughness
        }
        opening += (Self.gapStiffness * (target - distance) - Self.gapDamping * opening) * dt
        distance += opening * dt
        sinceKnock += dt
        parted = max(parted, distance - needed)
        if distance <= needed {
            let approach = growth - opening
            distance = needed
            if approach > (resting ? Self.settleFloor : Self.knockFloor), sinceKnock > Self.knockSpacing, parted > Self.partedGap, !resting || ringing {
                contacts.append(.init(kind: .knock, strength: min(1, pow(approach / 6.2, 0.8)), walnut: knocks % 2))
                knocks += 1
                sinceKnock = 0
                opening = max(growth, 0) + approach * Self.restitution
            } else {
                opening = max(growth, 0)
            }
            parted = 0
            if resting, spin == 0 { opening = 0 }
        }

        let rolled = abs(spin) * dt * Self.rollRatio
        grainTravel += rolled
        feltTravel += rolled
        sinceGrain += dt
        if grainTravel > grainStep, sinceGrain > 0.013, abs(spin) > 0.3 {
            let hash = sin(travel * 12.9898) * 43758.5453, chance = hash - hash.rounded(.down)
            contacts.append(.init(kind: gap < 0.045 || roughness > 0.35 ? .scrape : .roll, strength: min(1, abs(spin) / 7 * (1 + 0.3 * sin(theta + 0.6))), walnut: chance < 0.5 ? 0 : 1, felt: feltTravel > 0.28))
            grainTravel = 0
            sinceGrain = 0
            grainStep = min(0.5, 0.044 - 0.082 * log(max(1e-3, 1 - chance))) / (1 + 0.45 * sin(theta) + 0.2 * sin(2.3 * theta + 1))
            if feltTravel > 0.28 { feltTravel = 0 }
        }
        return contacts
    }

    func pose(_ index: Int) -> (position: SIMD3<Double>, attitude: simd_quatd) {
        let side = index == 0 ? -1.0 : 1.0
        let place = axis * (side * distance / 2)
        var attitude = attitudes[index]
        if wobble != 0 {
            let sway = wobble * (index == 0 ? 1 : -0.6) * exp(-wobbleAge / 0.14) * sin(wobbleAge * 21)
            attitude = simd_quatd(angle: sway, axis: axis) * attitude
        }
        let lift = support(index, attitude, [0, -1, 0]) - Self.clothSink
        return ([place.x, Self.clothHeight(place.x, place.z) + lift, place.z], attitude)
    }

    private mutating func advance(_ step: Double) {
        theta += step
        travel += step
        if abs(theta) > 1000 * .pi { theta = theta.truncatingRemainder(dividingBy: 2 * .pi) }
        let radial = axis
        let tangent = SIMD3<Double>(-radial.z, 0, radial.x)
        for index in 0..<2 {
            let side = index == 0 ? -1.0 : 1.0
            let phase = index == 0 ? 0 : 2.1
            let drift = 0.6 * sin(0.61 * travel + phase)
            let axle = (radial * cos(drift) + tangent * sin(drift)) * side
            let roll = simd_quatd(angle: Self.rollRatio * step, axis: simd_normalize(axle))
            let yaw = simd_quatd(angle: -(0.2 + 0.35 * sin(0.41 * travel + phase)) * step, axis: [0, 1, 0])
            attitudes[index] = simd_normalize(yaw * roll * attitudes[index])
        }
    }

    private func foreseen(_ step: Double) -> Double {
        var ghost = self
        ghost.advance(step)
        return ghost.separation(along: ghost.axis)
    }

    private static func ramp(_ low: Double, _ high: Double, _ value: Double) -> Double {
        let t = min(1, max(0, (value - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }

    private func separation(along direction: SIMD3<Double>) -> Double {
        let cells = 30, span: Float = 1.44, scale = Float(cells) / (2 * span)
        let side = SIMD3<Double>(-direction.z, 0, direction.x)
        return withUnsafeTemporaryAllocation(of: Float.self, capacity: 2 * cells * cells) { reach in
            reach.initialize(repeating: -9)
            var lowest = SIMD2<Float>(0, 0)
            for index in 0..<2 {
                let turn = attitudes[index].inverse, base = index * cells * cells
                let across = SIMD3<Float>(turn.act(side)), upward = SIMD3<Float>(turn.act([0, 1, 0])), facing = SIMD3<Float>(turn.act(index == 0 ? direction : -direction))
                let view = simd_float3x3(rows: [across, upward, facing])
                var low: Float = 0
                relief[index].withUnsafeBufferPointer { points in
                    for point in points {
                        let seen = view * point
                        low = min(low, seen.y)
                        guard seen.z > 0.2 else { continue }
                        let column = Int((seen.x + span) * scale), row = Int((seen.y + span) * scale)
                        guard column >= 0, column < cells, row >= 0, row < cells else { continue }
                        let cell = base + row * cells + column
                        if seen.z > reach[cell] { reach[cell] = seen.z }
                    }
                }
                lowest[index] = low
            }
            let shift = Int(((lowest[1] - lowest[0]) * scale).rounded())
            var touching: Float = 0
            for row in max(0, -shift)..<min(cells, cells - shift) {
                for column in 0..<cells { touching = max(touching, reach[row * cells + column] + reach[cells * cells + (row + shift) * cells + column]) }
            }
            return Double(touching)
        }
    }

    private func support(_ index: Int, _ attitude: simd_quatd, _ direction: SIMD3<Double>) -> Double {
        let local = attitude.inverse.act(direction)
        var best = -Double.infinity
        for point in hulls[index] { best = max(best, simd_dot(point, local)) }
        return best
    }
}
