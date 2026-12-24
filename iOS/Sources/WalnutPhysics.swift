import Foundation

struct WalnutPose {
    var x: Double
    var y: Double
    var rotation: Double
}

struct WalnutPhysics: Equatable {
    static let maxSpeed = 720.0
    static let friction = 0.85
    static let driveFollow = 12.0
    static let stopEpsilon = 0.5
    static let collisionStep = 180.0
    static let minCollisionSpeed = 60.0
    static let spinRatio = 2.2
    static let sepRatio = 0.18
    static let jitterRatio = 0.015
    static let impactBase = 1.0
    static let impactScale = 1.0
    static let impactTau = 0.033
    static let impactEpsilon = 1e-3
    static let impactTangentRatio = 0.6
    static let impactShakeFreq = 250.0
    static let thetaFold = 1800.0
    static let thetaLimit = 1e6

    var cx = 0.0
    var cy = 0.0
    var orbitRadius = 100.0
    var walnutRadius = 60.0

    private(set) var speed = 0.0
    private(set) var theta = 0.0
    private var impact = 0.0
    private var impactAge = 0.0

    mutating func reset() {
        speed = 0
        theta = 0
        impact = 0
        impactAge = 0
    }

    mutating func stop() {
        speed = 0
    }

    mutating func drive(angularSpeed: Double, dt: Double) {
        guard dt > 0, angularSpeed.isFinite else { return }
        let target = min(Self.maxSpeed, max(-Self.maxSpeed, angularSpeed))
        let follow = 1 - exp(-Self.driveFollow * dt)
        speed += (target - speed) * follow
    }

    @discardableResult
    mutating func update(dt: Double) -> (collided: Bool, intensity: Double) {
        guard dt > 0 else { return (false, 0) }

        speed *= exp(-Self.friction * dt)
        if abs(speed) < Self.stopEpsilon { speed = 0 }

        let before = theta
        theta = before + speed * dt

        if impact > 0 {
            impact *= exp(-dt / Self.impactTau)
            impactAge += dt
            if impact < Self.impactEpsilon {
                impact = 0
                impactAge = 0
            }
        }

        var collided = false
        var intensity = 0.0
        let crossed = floor(theta / Self.collisionStep) != floor(before / Self.collisionStep)
        if crossed, abs(speed) > Self.minCollisionSpeed {
            collided = true
            intensity = min(1, abs(speed) / Self.maxSpeed)
            impact = Self.impactBase + Self.impactScale * intensity
            impactAge = 0
        }

        if abs(theta) > Self.thetaLimit {
            theta -= floor(theta / Self.thetaFold) * Self.thetaFold
        }
        return (collided, intensity)
    }

    var walnuts: [WalnutPose] {
        let thetaRad = theta * .pi / 180
        let amp = min(1, abs(speed) / Self.maxSpeed)
        let maxSep = Self.sepRatio * walnutRadius
        let sep = amp * maxSep * (1 - cos(2 * thetaRad)) / 2
        let half = orbitRadius + (sep - impact) / 2

        let ux = cos(thetaRad)
        let uy = sin(thetaRad)
        let tx = -uy
        let ty = ux

        let shake = impact * Self.impactTangentRatio * sin(impactAge * Self.impactShakeFreq)
        let jitterAmp = Self.jitterRatio * walnutRadius * amp
        let jitter = jitterAmp * (0.6 * sin(3 * thetaRad) + 0.4 * sin(7.2 * thetaRad + 1.3))
        let tan = shake + jitter

        let ox = ux * half + tx * tan
        let oy = uy * half + ty * tan
        return [
            WalnutPose(x: cx + ox, y: cy + oy, rotation: Self.normDeg(Self.spinRatio * theta)),
            WalnutPose(x: cx - ox, y: cy - oy, rotation: Self.normDeg(-Self.spinRatio * theta)),
        ]
    }

    private static func normDeg(_ value: Double) -> Double {
        var degrees = value.truncatingRemainder(dividingBy: 360)
        if degrees < 0 { degrees += 360 }
        return degrees
    }
}
