import CoreGraphics
import Foundation

@main
struct BeadMotionTests {
    static func main() {
        let bounds = CGRect(x: 0, y: 0, width: 120, height: 300)
        let start = BeadMotion.poses(theta: 0, in: bounds)
        let stepped = BeadMotion.poses(theta: 30, in: bounds)
        precondition(start.count == 12)
        precondition(start.allSatisfy { bounds.contains($0.center) })
        precondition(stepped[0].center != start[0].center)
        let beforeWrap = BeadMotion.poses(theta: 359.9, in: bounds)
        let afterWrap = BeadMotion.poses(theta: 360.1, in: bounds)
        precondition(zip(beforeWrap, afterWrap).allSatisfy {
            hypot($0.center.x - $1.center.x, $0.center.y - $1.center.y) < 1 && abs($0.diameter - $1.diameter) < 0.2
        })
        let stretched = BeadMotion.poses(theta: 0, stretch: 15, in: bounds)
        precondition(stretched.allSatisfy { bounds.contains($0.center) })
        precondition(stretched[3].center != start[3].center, "拉开时靠前的珠子要多走")

        var cord = CordSpring()
        cord.pull(degrees: 200)
        precondition(cord.stretch == CordSpring.maxStretch, "拉伸要有上限")
        var snaps: [Double] = []
        var sawOvershoot = false
        for _ in 0..<240 {
            if let snap = cord.update(dt: 1.0 / 60, holding: false) { snaps.append(snap) }
            if cord.stretch < -1 { sawOvershoot = true }
        }
        precondition(sawOvershoot, "松手要回弹过头再晃回")
        precondition(snaps.count == 1 && snaps[0] > 0.5, "松手只响一下收拢声")
        precondition(!cord.isMoving, "4 秒内要停稳")
        testSandalwoodRoll()
        testGrip()
        testCountingAndInterruptedDrag()
        print("BeadMotionTests passed")
    }

    static func testCountingAndInterruptedDrag() {
        let size = CGSize(width: 390, height: 760)
        let t = Date(timeIntervalSince1970: 1_790_000_000)
        let start = CGPoint(x: 210, y: 320)
        var drag = SandalwoodDragInput()
        guard case .began = drag.track(start: start, point: start, eventTime: t, handledAt: t) else {
            preconditionFailure("Initial sample must establish the stroke origin")
        }
        let end = CGPoint(x: 211, y: 280)
        guard case .moved(let move) = drag.track(start: start, point: end, eventTime: t.addingTimeInterval(0.1),
                                               handledAt: t.addingTimeInterval(0.1)) else {
            preconditionFailure("Continuous sample must report travel")
        }
        let original = 40.0 / (390 * 0.30) * (360 / (2 * Double.pi))
        precondition(abs(move.countedDegrees(in: size) - original) < 0.000001)
        let fast = SandalwoodDragInput.Movement(travel: -100, displayInterval: 1 / 240, countInterval: 1 / 120)
        precondition(fast.countedDegrees(in: size) == 6, "Use the original 120 Hz minimum interval for scoring")

        let late = drag.track(start: start, point: CGPoint(x: 211, y: 306), eventTime: t.addingTimeInterval(0.05),
                              handledAt: t.addingTimeInterval(0.11))
        guard case .ignored = late,
              case .moved(let continued) = drag.track(start: start, point: CGPoint(x: 211, y: 270),
                                                      eventTime: t.addingTimeInterval(0.2), handledAt: t.addingTimeInterval(0.2)),
              continued.travel == -10 else { preconditionFailure("Late coordinates must not undo the last counted sample") }

        let newStart = CGPoint(x: 180, y: 440)
        let resumedAt = t.addingTimeInterval(1)
        guard case .began = drag.track(start: newStart, point: newStart, eventTime: resumedAt, handledAt: resumedAt) else {
            preconditionFailure("A changed origin must start a new stroke")
        }
        drag.reset(cancelledAt: resumedAt)
        let nearEnd = CGPoint(x: 180, y: 395)
        guard case .ignored = drag.track(start: newStart, point: nearEnd, eventTime: resumedAt, handledAt: resumedAt),
              case .began = drag.track(start: newStart, point: nearEnd, eventTime: resumedAt.addingTimeInterval(0.1),
                                       handledAt: resumedAt.addingTimeInterval(0.1)) else {
            preconditionFailure("The first sample after a system cancellation must not count, even at the same start location")
        }
    }

    static func testSandalwoodRoll() {
        var roll = SandalwoodRoll()
        roll.begin()
        for _ in 0..<16 {
            let before = roll.angle
            precondition(roll.drag(degrees: 1, dt: 0.06) == nil)
            precondition(roll.angle > before, "缓慢捻动依然要直接带动珠子")
        }
        precondition(roll.drag(degrees: 0.4, dt: 0.06) != nil, "低速过接点也要有触感")
        for movement in [-0.6, 0.6, -0.8, 0.8] {
            precondition(roll.drag(degrees: movement, dt: 0.025) == nil, "接点附近的回抖不应出声")
        }
        let beforeReverse = roll.angle
        let beforeBend = roll.bend
        precondition(roll.drag(degrees: -3, dt: 0.02) != nil, "明确反向越过才给下一次反馈")
        precondition(roll.angle < beforeReverse && roll.velocity < 0)
        precondition(abs(roll.bend - beforeBend) < 1, "反向时绳子的形变要连贯")

        let held = roll.angle
        roll.advance(dt: 0.09, holding: true, idle: 0.09)
        precondition(roll.angle == held && roll.velocity == 0, "按住不动时珠串不应继续转")
        roll.release(idle: 0.09)
        for _ in 0..<14 { roll.advance(dt: 1.0 / 60, holding: false, idle: 0) }
        precondition(roll.angle == held && roll.bend == 0 && !roll.isSettling)

        roll.begin()
        _ = roll.drag(degrees: 7, dt: 0.01)
        let flick = roll.angle
        roll.release(idle: 0.01)
        var rebounded = false
        for _ in 0..<14 {
            roll.advance(dt: 1.0 / 60, holding: false, idle: 0)
            rebounded = rebounded || roll.bend < 0
        }
        precondition(roll.angle > flick && roll.angle - flick < BeadMotion.degreesPerBead / 2)
        precondition(rebounded && !roll.isSettling && roll.bend == 0, "快拨后应短暂回弹并停稳")
        roll.stop()
        precondition(roll.velocity == 0 && roll.bend == 0 && !roll.isSettling)
    }

    static func testGrip() {
        let size = CGSize(width: 390, height: 760)
        let window = BeadMotion.beadWindow(in: BeadMotion.strandBounds(in: size))
        let right = BeadMotion.grip(at: CGPoint(x: window.maxX, y: window.midY), sceneSize: size)
        let left = BeadMotion.grip(at: CGPoint(x: window.minX, y: window.midY), sceneSize: size)
        precondition(right.angle == 90 && left.angle == -90)
        let rightTurn = BeadMotion.turningDegrees(forVerticalTravel: -20, sceneHeight: size.height, grip: right)
        let leftTurn = BeadMotion.turningDegrees(forVerticalTravel: -20, sceneHeight: size.height, grip: left)
        precondition(rightTurn > 0 && rightTurn == -leftTurn)
        let resting = BeadMotion.poses(theta: 0, in: window)
        let pressed = BeadMotion.poses(theta: 0, grip: right, pressure: 0.85, in: window)
        precondition(resting[3].center.x - pressed[3].center.x > 7)
        precondition(resting[9] == pressed[9], "拇指没有接触的另一侧不应被压缩")
        let rolled = BeadMotion.poses(theta: 8, in: window)
        precondition(rolled[3].grainAngle - resting[3].grainAngle == 24)
        precondition(resting[3].grainAngle != resting[9].grainAngle, "珠纹应固定在各自珠子上")
        var roll = SandalwoodRoll()
        roll.begin(grip: right)
        roll.advance(dt: 1.0 / 30, holding: true, idle: 0)
        precondition(roll.pressure > 0.31 && roll.grip == right)
        roll.release(idle: 0.09)
        for _ in 0..<16 { roll.advance(dt: 1.0 / 60, holding: false, idle: 0) }
        precondition(roll.pressure == 0 && roll.grip == nil && !roll.isSettling)
    }
}
