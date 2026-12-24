import CoreGraphics
import Foundation
import simd

struct StagePose {
    var position: SIMD3<Double>
    var attitude = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    var shadow = 0.0
}

struct StageForm {
    let name: String
    let hulls: [[SIMD3<Double>]]
    let half: Double
}

protocol StageHand {
    var isStill: Bool { get }
    var spin: Double { get }
    var turned: Double { get }
    var plane: Double { get }
    var scale: Double { get }
    var closeness: Double { get }
    var gathered: Bool { get }
    mutating func begin(at point: SIMD2<Double>?)
    mutating func push(from: SIMD2<Double>, to: SIMD2<Double>, dt: Double)
    mutating func drive(_ speed: Double, dt: Double)
    mutating func end()
    mutating func halt()
    mutating func step(_ dt: Double) -> [RigContact]
    mutating func takePassed() -> Int
    mutating func settle(_ attitude: simd_quatd, part: Int)
    mutating func roll(_ angle: Double)
    mutating func strike()
    func poses() -> [StagePose]
    func reach(_ part: Int) -> Double
}

extension StageHand {
    var gathered: Bool { false }
    mutating func takePassed() -> Int { 0 }
    mutating func settle(_ attitude: simd_quatd, part: Int) {}
    mutating func roll(_ angle: Double) {}
    mutating func strike() {}
}

struct PalmHand: StageHand {
    private var rig: PalmRig
    var isStill: Bool { rig.isStill }
    var spin: Double { rig.spin }
    var turned: Double { rig.circles * 360 }
    let plane = 0.95
    let scale = 1.0
    let closeness = 6.6

    init(_ form: StageForm) {
        rig = PalmRig(hulls: form.hulls,
                      attitudes: [simd_quatd(angle: 0.45, axis: simd_normalize([1, 0.3, 0.5])) * simd_quatd(angle: 0.9, axis: [0, 1, 0]),
                                  simd_quatd(angle: 1.15, axis: simd_normalize([1, 0.1, -0.4])) * simd_quatd(angle: -0.5, axis: [0, 1, 0])],
                      theta: 0.16)
    }

    mutating func begin(at point: SIMD2<Double>?) { rig.begin() }
    mutating func push(from: SIMD2<Double>, to: SIMD2<Double>, dt: Double) { rig.push(PalmRig.turn(from: from, to: to), dt: dt) }
    mutating func drive(_ speed: Double, dt: Double) { rig.push(speed * dt, dt: dt) }
    mutating func end() { rig.end() }
    mutating func halt() { rig.halt() }
    mutating func step(_ dt: Double) -> [RigContact] { rig.step(dt) }
    mutating func settle(_ attitude: simd_quatd, part: Int) { rig.place(attitude, walnut: part) }
    func reach(_ part: Int) -> Double { 1.25 }
    func poses() -> [StagePose] {
        (0..<2).map { index in
            let pose = rig.pose(index)
            return StagePose(position: pose.position, attitude: pose.attitude, shadow: 2.5)
        }
    }
}

struct StrandPath {
    static let samples = 720
    let length: Double
    private let points: [SIMD2<Double>]
    private let arcs: [Double]

    init(length: Double, narrow: Double = 0.60, center: SIMD2<Double> = [0, -1.15]) {
        let raw = (0...Self.samples).map { index -> SIMD2<Double> in
            let t = Double(index) / Double(Self.samples) * 2 * .pi
            let wobble = 1 + 0.022 * sin(t * 2 + 0.7) + 0.014 * cos(t * 3 - 0.4)
            return [narrow * sin(t) * wobble, cos(t) * wobble]
        }
        var total = 0.0
        for index in 1...Self.samples { total += simd_length(raw[index] - raw[index - 1]) }
        let scale = length / total
        self.length = length
        points = raw.map { $0 * scale + center }
        var run = [0.0]
        for index in 1...Self.samples { run.append(run[index - 1] + simd_length(points[index] - points[index - 1])) }
        arcs = run
    }

    func place(_ arc: Double) -> (point: SIMD2<Double>, along: SIMD2<Double>) {
        var wanted = arc.truncatingRemainder(dividingBy: length)
        if wanted < 0 { wanted += length }
        var low = 0, high = Self.samples
        while high - low > 1 {
            let middle = (low + high) / 2
            if arcs[middle] <= wanted { low = middle } else { high = middle }
        }
        let span = max(1e-9, arcs[high] - arcs[low]), t = min(1, max(0, (wanted - arcs[low]) / span))
        let before = heading(low), after = heading(high)
        return (points[low] + (points[high] - points[low]) * t, simd_normalize(before + (after - before) * t))
    }

    func nearest(_ point: SIMD2<Double>) -> Double {
        let index = (0..<Self.samples).min { simd_length_squared(points[$0] - point) < simd_length_squared(points[$1] - point) } ?? 0
        return arcs[index]
    }

    private func heading(_ index: Int) -> SIMD2<Double> {
        let before = index == 0 ? points[Self.samples - 1] : points[index - 1]
        let after = index == Self.samples ? points[1] : points[index + 1]
        return simd_normalize(after - before)
    }
}

struct StrandHand: StageHand {
    static let perimeter = 15.9
    static let pace = 1.4
    let count: Int
    let scale: Double
    private var rig: StrandRig
    private let path: StrandPath
    private let pitch: Double
    private let half: Double
    private var grab: Double
    private var travelled = 0.0

    var isStill: Bool { rig.isStill }
    var spin: Double { rig.speed * 2 * .pi / Double(count) * 2 }
    var turned: Double { travelled / path.length * 360 }
    var plane: Double { scale }
    var closeness: Double { scale * 8.4 }
    let gathered = true

    init(_ form: StageForm, count: Int) {
        self.count = count
        half = form.half
        pitch = Self.perimeter / Double(count)
        scale = pitch / (2 * form.half * StrandRig.slack)
        path = StrandPath(length: Self.perimeter)
        rig = StrandRig(count: count, pitch: pitch)
        grab = path.nearest([1.7, 0.6])
    }

    mutating func begin(at point: SIMD2<Double>?) {
        if let point { grab = path.nearest(point) }
        rig.begin()
    }

    mutating func push(from: SIMD2<Double>, to: SIMD2<Double>, dt: Double) {
        let along = path.place(path.nearest((from + to) / 2)).along, shift = to - from
        let travel = simd_dot(shift, along)
        travelled += abs(travel) * Self.pace
        rig.push(travel: travel, across: (shift.x * along.y - shift.y * along.x) / scale)
        grab = path.nearest(to)
    }

    mutating func drive(_ speed: Double, dt: Double) {
        let travel = speed / (2 * .pi) * path.length * dt
        travelled += abs(travel)
        rig.push(travel: travel, across: 0)
    }

    mutating func end() { rig.end() }
    mutating func halt() { rig.halt() }

    mutating func step(_ dt: Double) -> [RigContact] {
        rig.step(dt, under: grab / pitch)
    }

    mutating func takePassed() -> Int { rig.takePassed() }
    mutating func roll(_ angle: Double) { rig.turn(angle) }
    func reach(_ part: Int) -> Double { part < count ? scale * 1.3 : 0 }

    func poses() -> [StagePose] {
        let arcs = (0..<count).map { rig.arc(bead: $0, under: grab / pitch) }
        var out = (0..<count).map { index -> StagePose in
            let spot = path.place(arcs[index])
            return pose(spot, lift: scale, roll: rig.rolls[index], shadow: 2.3 * scale)
        }
        for index in 0..<count {
            let one = out[index], two = out[(index + 1) % count]
            let first = one.attitude.act([0, 1, 0]), second = two.attitude.act([0, 1, 0])
            let leaving = one.position + first * half * scale, arriving = two.position - second * half * scale
            out.append(StagePose(position: (leaving + arriving) / 2, attitude: simd_quatd(from: [0, 1, 0], to: simd_normalize(first + second + (arriving - leaving) / scale))))
        }
        return out
    }

    private func pose(_ spot: (point: SIMD2<Double>, along: SIMD2<Double>), lift: Double, roll: Double, shadow: Double) -> StagePose {
        let along = SIMD3<Double>(spot.along.x, 0, spot.along.y)
        let side = simd_normalize(simd_cross(along, [0, 1, 0]))
        let basis = simd_double3x3(side, along, simd_cross(side, along))
        return StagePose(position: [spot.point.x, lift - 0.03, spot.point.y], attitude: simd_normalize(simd_quatd(basis)) * simd_quatd(angle: roll, axis: [0, 1, 0]), shadow: shadow)
    }
}

struct GourdHand: StageHand {
    static let rub = 2.5
    let scale = 1.24
    private var rig = GourdRig()
    private let seat: simd_quatd
    private let axis: SIMD3<Double>
    private let height: Double
    private let across: SIMD2<Double>
    private var travelled = 0.0

    var isStill: Bool { rig.isStill }
    var spin: Double { rig.spin }
    var turned: Double { travelled * 180 / .pi }
    let plane = 1.1
    let closeness = 8.6

    init(_ form: StageForm) {
        let points = form.hulls.first ?? []
        func belly(_ range: (Double) -> Bool) -> (height: Double, radius: Double) {
            var bands: [Int: Double] = [:]
            for point in points where range(point.y) { bands[Int((point.y * 12).rounded()), default: 0] = max(bands[Int((point.y * 12).rounded()), default: 0], simd_length(SIMD2(point.x, point.z))) }
            let widest = bands.max { $0.value < $1.value }
            return (Double(widest?.key ?? 0) / 12, widest?.value ?? 1)
        }
        let big = belly { $0 < 0.1 }, small = belly { $0 > 0.3 && $0 < 1.35 }
        let distance = max(0.4, small.height - big.height), dip = asin(min(0.6, max(0, (big.radius - small.radius) / distance)))
        let heading = 1.02
        let flat = SIMD3<Double>(sin(heading), 0, -cos(heading))
        axis = simd_normalize(flat * cos(dip) - SIMD3(0, sin(dip), 0))
        seat = simd_quatd(from: [0, 1, 0], to: axis)
        height = big.radius * scale * cos(dip) - (axis * big.height * scale).y + big.radius * scale * (1 - cos(dip)) * 0.5
        across = [cos(heading), sin(heading)]
    }

    mutating func begin(at point: SIMD2<Double>?) { rig.begin() }

    mutating func push(from: SIMD2<Double>, to: SIMD2<Double>, dt: Double) {
        let shift = to - from, side = simd_dot(shift, across), along = simd_dot(shift, SIMD2(-across.y, across.x))
        travelled += simd_length(shift) / Self.rub * 2 * .pi
        rig.push(across: side / scale, along: along / scale)
    }

    mutating func drive(_ speed: Double, dt: Double) {
        travelled += abs(speed) * dt
        rig.push(across: speed * dt * GourdRig.girth, along: 0)
    }

    mutating func end() { rig.end() }
    mutating func halt() { rig.halt() }
    mutating func step(_ dt: Double) -> [RigContact] { rig.step(dt) }
    mutating func settle(_ attitude: simd_quatd, part: Int) { rig.face(Self.twist(of: seat.inverse * attitude)) }
    func reach(_ part: Int) -> Double { 2.0 }

    func poses() -> [StagePose] {
        let turn = simd_quatd(angle: rig.lean, axis: [0, 1, 0]) * seat * simd_quatd(angle: -rig.angle, axis: [0, 1, 0])
        return [StagePose(position: [rig.slide * across.x * scale, height, -0.2 + rig.slide * across.y * scale], attitude: turn, shadow: 4.4)]
    }

    private static func twist(of turn: simd_quatd) -> Double { -2 * atan2(turn.imag.y, turn.real) }
}

struct FishHand: StageHand {
    static let headRadius = 0.28
    static let handle = SIMD2<Double>(2.21, 0.91)
    static let sweetSpot = SIMD3<Double>(0.16, 0.44, 0.60)
    static let size = 1.18
    let scale = FishHand.size
    private var rig = FishRig()
    private let place: SIMD3<Double>
    private let head: SIMD3<Double>
    private let pivot: SIMD3<Double>
    private let rest: simd_quatd
    private let hinge: SIMD3<Double>
    private let facing: simd_quatd

    var isStill: Bool { rig.isStill }
    let spin = 0.0
    let turned = 0.0
    let plane = 1.4
    let closeness = 8.6

    init(_ form: StageForm) {
        let size = Self.size, body = form.hulls.first ?? [], low = body.map(\.y).min() ?? -1.35
        let turn = simd_quatd(angle: 0.22, axis: [0, 1, 0]), spot = SIMD3<Double>(-0.35, -low * size - 0.02, -0.75)
        let out = simd_normalize(SIMD3<Double>(0.74, 0, 0.67)), up = SIMD3<Double>(0, 1, 0)
        var contact = SIMD3<Double>(0.7, 0.35, 0.7) * size, normal = simd_normalize(SIMD3<Double>(0.6, 0.5, 0.6)), nearest = Double.infinity
        for point in body {
            let miss = simd_length(point - Self.sweetSpot)
            if miss < nearest {
                nearest = miss
                contact = turn.act(point) * size
                normal = turn.act(simd_normalize(SIMD3(point.x, point.y + 0.45, point.z)))
            }
        }
        let center = spot + contact + normal * Self.headRadius * size
        func attitude(_ lean: Double) -> (across: SIMD3<Double>, away: SIMD3<Double>) { (out * sin(lean) - up * cos(lean), out * cos(lean) + up * sin(lean)) }
        func tail(_ lean: Double) -> SIMD3<Double> {
            let axes = attitude(lean)
            return center + (axes.across * Self.handle.x + axes.away * (Self.handle.y - Self.headRadius)) * size
        }
        var near = 0.0, far = 1.35
        for _ in 0..<40 {
            let middle = (near + far) / 2
            if tail(middle).y < 0.09 * size { near = middle } else { far = middle }
        }
        let axes = attitude(near)
        facing = turn
        place = spot
        rest = simd_quatd(simd_double3x3(axes.across, axes.away, simd_cross(axes.across, axes.away)))
        head = center - axes.away * Self.headRadius * size
        pivot = tail(near)
        hinge = simd_cross(up, out)
    }

    mutating func begin(at point: SIMD2<Double>?) {}
    mutating func push(from: SIMD2<Double>, to: SIMD2<Double>, dt: Double) {}
    mutating func drive(_ speed: Double, dt: Double) {}
    mutating func end() {}
    mutating func halt() { rig = FishRig() }
    mutating func step(_ dt: Double) -> [RigContact] {
        rig.step(dt)
        return []
    }
    mutating func strike() { rig.strike() }
    func reach(_ part: Int) -> Double { part == 0 ? 1.45 * scale : 0.4 }

    func poses() -> [StagePose] {
        let raise = simd_quatd(angle: rig.mallet, axis: hinge)
        return [StagePose(position: place - SIMD3(0, rig.recoil * 0.05, 0), attitude: simd_quatd(angle: rig.recoil * 0.03, axis: [1, 0, 0]) * facing, shadow: 4.6),
                StagePose(position: pivot + raise.act(head - pivot), attitude: raise * rest)]
    }
}
