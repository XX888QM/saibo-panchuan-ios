import CoreGraphics
import Foundation

struct BeadPose: Equatable {
    let center: CGPoint
    let diameter: CGFloat
    let opacity: Double
    let depth: Double
    let grainAngle: Double
}

struct SandalwoodGrip: Equatable {
    let angle: Double
    var side: Double { angle < 0 ? -1 : 1 }
}

struct SandalwoodDragInput {
    enum Tracking {
        case began, moved(Movement), ignored
    }

    struct Movement {
        let travel: CGFloat
        let displayInterval: TimeInterval
        let countInterval: TimeInterval

        func countedDegrees(in size: CGSize) -> Double {
            let span = max(1, Double(min(size.width, size.height) * 0.30))
            let delta = -Double(travel) / span * (360 / (2 * .pi))
            return max(-720, min(720, delta / countInterval)) * countInterval
        }
    }

    private struct Sample {
        let start: CGPoint
        let point: CGPoint
        let eventTime: Date
        let handledAt: Date
    }

    private var previous: Sample?
    private var cancelledAt: Date?
    private(set) var revision = 0

    mutating func track(start: CGPoint, point: CGPoint, eventTime: Date, handledAt: Date) -> Tracking {
        let preceding = previous
        if let cancelledAt, eventTime <= cancelledAt { return .ignored }
        if let preceding, eventTime < preceding.eventTime { return .ignored }
        previous = Sample(start: start, point: point, eventTime: eventTime, handledAt: handledAt)
        revision &+= 1
        guard let preceding, preceding.start == start else { return .began }
        return .moved(Movement(travel: point.y - preceding.point.y,
                               displayInterval: max(eventTime.timeIntervalSince(preceding.eventTime), 1 / 240),
                               countInterval: max(handledAt.timeIntervalSince(preceding.handledAt), 1 / 120)))
    }

    mutating func reset(cancelledAt: Date? = nil) {
        previous = nil
        self.cancelledAt = cancelledAt
        revision &+= 1
    }
}

enum BeadMotion {
    static let count = 12
    static let degreesPerBead = 360 / Double(count)
    static let windowFraction: CGFloat = 0.625
    static let loopFraction: CGFloat = 0.153
    private static let verticalRadius: CGFloat = 0.43

    static func strandHeight(in sceneHeight: CGFloat) -> CGFloat { min(sceneHeight * 0.52, 410) }

    static func strandBounds(in size: CGSize) -> CGRect {
        let width = size.width * 0.31
        let height = strandHeight(in: size.height)
        return CGRect(x: (size.width - width) / 2, y: size.height * 0.55 - height / 2, width: width, height: height)
    }

    static func beadWindow(in bounds: CGRect) -> CGRect {
        CGRect(x: bounds.minX, y: bounds.minY + bounds.height * loopFraction, width: bounds.width, height: bounds.height * windowFraction)
    }

    static func grip(at point: CGPoint, sceneSize: CGSize) -> SandalwoodGrip {
        let window = beadWindow(in: strandBounds(in: sceneSize))
        let normalizedHeight = Double((point.y - window.midY) / max(1, window.height * verticalRadius))
        let angle = acos(min(0.78, max(-0.78, normalizedHeight))) * 180 / .pi
        return SandalwoodGrip(angle: point.x < window.midX ? -angle : angle)
    }

    static func turningDegrees(forVerticalTravel travel: CGFloat, sceneHeight: CGFloat, grip: SandalwoodGrip?) -> Double {
        let radius = max(1, strandHeight(in: sceneHeight) * windowFraction * verticalRadius)
        let tangent = grip.map { max(0.62, abs(sin($0.angle * .pi / 180))) } ?? 1
        return -(grip?.side ?? 1) * Double(travel / radius) * 180 / (.pi * tangent)
    }

    static func poses(theta: Double, stretch: Double = 0, grip: SandalwoodGrip? = nil, pressure: Double = 0,
                      count: Int = BeadMotion.count, in bounds: CGRect) -> [BeadPose] {
        guard count > 0 else { return [] }
        return (0..<count).map { index in
            let base = (Double(index) / Double(count) + theta / 360) * 2 * .pi
            let baseDepth = (sin(base) + 1) / 2
            let reach: Double
            if let grip {
                let near = max(0, (cos(base - grip.angle * .pi / 180) - 0.62) / 0.38)
                reach = near * near
            } else {
                reach = 0
            }
            let angle = base + stretch * (grip == nil ? baseDepth : reach) * .pi / 180
            let depth = (sin(angle) + 1) / 2
            let localPress = (grip?.side ?? 0) * reach * pressure
            let x = bounds.midX + (sin(angle) * 0.32 - localPress * 0.095) * bounds.width
            let y = bounds.midY + cos(angle) * bounds.height * verticalRadius
            return BeadPose(
                center: CGPoint(x: x, y: y),
                diameter: bounds.width * (0.22 + 0.08 * depth),
                opacity: 0.90 + 0.10 * depth,
                depth: depth,
                grainAngle: theta * 3 + Double(index) * 137.5
            )
        }
    }
}

struct SandalwoodRoll {
    private static let settleDuration = 0.23
    private static let step = BeadMotion.degreesPerBead
    private static let contactMargin = 1.2

    private var phase: Double
    private var contact: Double = 0
    private(set) var bend = 0.0
    private(set) var velocity = 0.0
    private(set) var grip: SandalwoodGrip?
    private(set) var pressure = 0.0
    private var settleElapsed = SandalwoodRoll.settleDuration
    private var settleStart = 0.0
    private var settleTravel = 0.0
    private var settleBend = 0.0
    private var settlePressure = 0.0

    init(angle: Double = 0) { phase = angle }

    var angle: Double { phase + 3.15 * sin(phase / Self.step * 2 * .pi) }
    var isSettling: Bool { settleElapsed < Self.settleDuration }

    mutating func begin(grip: SandalwoodGrip? = nil) {
        phase = phase.truncatingRemainder(dividingBy: 360)
        self.grip = grip
        let reference = grip?.angle ?? 0
        contact = reference + ((phase - reference) / Self.step).rounded() * Self.step
        velocity = 0
        bend = 0
        pressure = grip == nil ? 0 : 0.31
        settleElapsed = Self.settleDuration
    }

    mutating func drag(degrees: Double, dt: TimeInterval) -> Double? {
        guard degrees.isFinite, dt.isFinite, dt > 0 else { return nil }
        let sample = degrees / dt
        guard sample.isFinite else { return nil }
        if sample == 0 || sample.sign != velocity.sign {
            velocity = sample
        } else {
            velocity += (sample - velocity) * 0.6
        }
        if degrees == 0 { return nil }

        phase += degrees
        bend = min(9, max(-9, bend + degrees * 0.28))

        let distance = phase - contact
        let boundary = Self.step / 2 + Self.contactMargin
        guard abs(distance) > boundary else { return nil }
        let crossed = ceil((abs(distance) - boundary) / Self.step)
        contact += (distance > 0 ? 1 : -1) * crossed * Self.step
        return min(1, 0.34 + abs(sample) / 780)
    }

    mutating func release(idle: TimeInterval) {
        let speed = idle < 0.075 ? velocity * exp(-17 * max(0, idle)) : 0
        settleStart = phase
        settleBend = bend
        settlePressure = pressure
        settleTravel = abs(speed) >= 100 ? min(10, max(-10, speed * 0.017)) : 0
        settleElapsed = settleBend == 0 && settleTravel == 0 && settlePressure == 0 ? Self.settleDuration : 0
        velocity = 0
    }

    mutating func advance(dt: TimeInterval, holding: Bool, idle: TimeInterval) {
        guard dt.isFinite, dt > 0 else { return }
        if holding {
            if idle > 0.075 { velocity = 0 }
            if grip != nil {
                let target = min(0.94, 0.63 + abs(velocity) / 1800)
                pressure += (target - pressure) * min(1, dt * 21)
            }
            bend *= exp(-8 * dt)
            if abs(bend) < 0.015 { bend = 0 }
        } else if isSettling {
            settleElapsed = min(Self.settleDuration, settleElapsed + dt)
            let progress = settleElapsed / Self.settleDuration
            let remaining = 1 - progress
            phase = settleStart + settleTravel * (1 - remaining * remaining * remaining)
            bend = settleBend * remaining * remaining * (1 - 2.2 * progress)
            pressure = settlePressure * remaining * remaining
            if !isSettling { grip = nil }
        }
    }

    mutating func stop() {
        velocity = 0
        bend = 0
        pressure = 0
        grip = nil
        settleElapsed = Self.settleDuration
    }
}

struct CordSpring: Equatable {
    static let maxStretch = 34.0
    static let pullRatio = 0.40
    static let holdRelax = 1.2
    static let stiffness = 150.0
    static let damping = 4.2

    private(set) var stretch = 0.0
    private(set) var velocity = 0.0
    private var armed = false

    var isMoving: Bool { stretch != 0 || velocity != 0 }

    mutating func pull(degrees: Double) {
        guard degrees.isFinite else { return }
        stretch = max(-Self.maxStretch, min(Self.maxStretch, stretch + degrees * Self.pullRatio))
        velocity = 0
        armed = abs(stretch) > 2
    }

    mutating func update(dt: Double, holding: Bool) -> Double? {
        guard dt > 0 else { return nil }
        if holding {
            stretch *= exp(-Self.holdRelax * dt)
            if abs(stretch) < 0.02 { stretch = 0 }
            return nil
        }
        let before = stretch
        velocity += (-Self.stiffness * stretch - Self.damping * velocity) * dt
        stretch += velocity * dt
        if abs(stretch) < 0.02, abs(velocity) < 0.5 {
            stretch = 0
            velocity = 0
        }
        guard armed, before != 0, stretch == 0 || (before > 0) != (stretch > 0) else { return nil }
        armed = false
        return min(1, abs(velocity) / 180)
    }

    mutating func reset() { self = CordSpring() }
}
