import Foundation

@main
enum WalnutPhysicsTests {
    static func main() {
        var live = WalnutPhysics()
        live.drive(angularSpeed: 360, dt: 0.1)
        live.update(dt: 1.0 / 60)
        var displayed = live
        let displayedAngle = displayed.theta
        let displayedSpeed = displayed.speed

        live.update(dt: 1.0 / 60)
        assert(live.theta > displayedAngle, "The next physics frame must advance")
        assert(displayed.theta == displayedAngle && displayed.speed == displayedSpeed,
               "A captured rendering frame must not change when live physics advances")

        displayed.cx = 300
        displayed.walnutRadius = 111
        assert(live.cx == 0 && live.walnutRadius == 60,
               "Rendering at another size must not change live physics geometry")

        live.drive(angularSpeed: -720, dt: 1)
        let beforeReverse = live.theta
        live.update(dt: 1.0 / 60)
        assert(live.theta < beforeReverse, "Reverse input must reverse motion")
        live.stop()
        let stoppedAngle = live.theta
        live.update(dt: 1.0 / 60)
        assert(live.theta == stoppedAngle && live.speed == 0)
        live.reset()
        assert(live.theta == 0 && live.speed == 0)
        print("WalnutPhysicsTests passed: immutable render frames, geometry isolation, reverse and stop")
    }
}
