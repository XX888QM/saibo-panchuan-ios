import Foundation
import simd

@main
enum PalmRigTests {
    static func mesh(_ name: String) -> [SIMD3<Double>] {
        let data = try! Data(contentsOf: URL(fileURLWithPath: "iOS/Stage3D/Assets/\(name).smsh"))
        let count = Int(data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        let values = data[8..<(8 + count * 12)].withUnsafeBytes { Array($0.bindMemory(to: Float32.self)) }
        return stride(from: 0, to: values.count, by: 3).map { [Double(values[$0]), Double(values[$0 + 1]), Double(values[$0 + 2])] }
    }

    static func pseudo(_ seed: Int) -> simd_quatd {
        let s = Double(seed)
        return simd_normalize(simd_quatd(ix: sin(s * 12.9), iy: cos(s * 7.3), iz: sin(s * 3.7 + 1), r: cos(s * 5.1)))
    }

    static func surfaceGap(_ rig: PalmRig, _ meshes: [[SIMD3<Double>]]) -> Double {
        let near = rig.pose(0), far = rig.pose(1), offset = far.position - near.position
        let axis = simd_normalize(SIMD3<Double>(offset.x, 0, offset.z)), side = SIMD3<Double>(-axis.z, 0, axis.x), cells = 72, span = 1.35
        var reach = [[Double]](repeating: [Double](repeating: -9, count: cells * cells), count: 2)
        for (index, pose) in [near, far].enumerated() {
            for point in meshes[index] {
                let place = pose.attitude.act(point) + pose.position - near.position
                let column = Int((simd_dot(place, side) + span) / (2 * span) * Double(cells)), row = Int((place.y + span) / (2 * span) * Double(cells))
                guard column >= 0, row >= 0, column < cells, row < cells else { continue }
                reach[index][row * cells + column] = max(reach[index][row * cells + column], (index == 0 ? 1 : -1) * simd_dot(place, axis))
            }
        }
        return -(0..<(cells * cells)).filter { reach[0][$0] > -5 && reach[1][$0] > -5 }.map { reach[0][$0] + reach[1][$0] }.max()!
    }

    static func main() {
        let full = [mesh("walnut-a"), mesh("walnut-b")]
        let hulls = full.map { points in stride(from: 0, to: points.count, by: 7).map { points[$0] } }
        let dt = 1.0 / 240
        let camera = simd_normalize(SIMD3<Double>(0, 9.8, 8.5))

        var worst = 1.0
        for seed in 0..<8 {
            var rig = PalmRig(hulls: hulls, attitudes: [pseudo(seed), pseudo(seed + 40)])
            let probes = (0..<600).map { i -> SIMD3<Double> in
                let y = 1 - 2 * (Double(i) + 0.5) / 600, r = (1 - y * y).squareRoot(), a = Double(i) * .pi * (1 + 5.0.squareRoot())
                return [r * cos(a), y, r * sin(a)]
            }
            var seen = [[Bool]](repeating: [Bool](repeating: false, count: 600), count: 2)
            rig.begin()
            while rig.circles < 20 {
                rig.push(2 * .pi * 0.9 * dt, dt: dt)
                _ = rig.step(dt)
                for w in 0..<2 {
                    let view = rig.attitudes[w].inverse.act(camera)
                    for i in 0..<600 where !seen[w][i] && simd_dot(probes[i], view) > 0.35 { seen[w][i] = true }
                }
            }
            for w in 0..<2 { worst = min(worst, Double(seen[w].filter { $0 }.count) / 600) }
        }
        assert(worst > 0.985, "20 turns must reveal every side, got \(worst)")

        var still = PalmRig(hulls: hulls, attitudes: [pseudo(1), pseudo(2)])
        let parked = still.pose(0).position
        for _ in 0..<240 { assert(still.step(dt).isEmpty) }
        assert(still.pose(0).position == parked && still.isStill)

        var steady = PalmRig(hulls: hulls, attitudes: [pseudo(3), pseudo(9)])
        steady.begin()
        var minGap = 1.0, spaces: [Double] = [], steps = 0
        for _ in 0..<Int(30 / dt) {
            steady.push(2 * .pi * 0.4 * dt, dt: dt)
            _ = steady.step(dt)
            minGap = min(minGap, steady.gap)
            if steps % 60 == 0 { spaces.append(surfaceGap(steady, full)) }
            steps += 1
        }
        assert(steady.knocks <= 2, "Even pushing must stay quiet, got \(steady.knocks)")
        spaces.sort()
        assert(spaces[spaces.count / 2] < 0.075, "Even pushing must stay close, got \(spaces[spaces.count / 2])")
        assert(minGap >= -1e-9, "Walnuts must never overlap, got \(minGap)")
        assert(abs(steady.circles - 12) < 0.05)

        for hold in [0.05, 0.3] {
            var tapped = PalmRig(hulls: hulls, attitudes: [pseudo(3), pseudo(9)])
            tapped.begin()
            for _ in 0..<Int(hold / dt) { assert(tapped.step(dt).isEmpty) }
            tapped.end()
            for _ in 0..<480 { assert(tapped.step(dt).isEmpty, "A touch without a push must stay silent") }
        }
        for (seed, speed) in [(2, 0.2), (4, 0.4), (6, 0.55)] {
            var calm = PalmRig(hulls: hulls, attitudes: [pseudo(seed), pseudo(seed + 9)])
            for _ in 0..<3 {
                calm.begin()
                for i in 0..<480 { calm.push(2 * .pi * speed * min(1, Double(i) / 48) * dt, dt: dt); _ = calm.step(dt) }
                calm.end()
                while !calm.isStill { _ = calm.step(dt) }
            }
            assert(calm.knocks == 0, "Lifting after an even push must stay silent, got \(calm.knocks)")
        }
        var resting = PalmRig(hulls: hulls, attitudes: [pseudo(3), pseudo(9)])
        resting.begin()
        for _ in 0..<240 { resting.push(2 * .pi * 0.4 * dt, dt: dt); _ = resting.step(dt) }
        for _ in 0..<720 { _ = resting.step(dt) }
        assert(resting.pushing && resting.isStill, "A thumb resting on the glass must let the scene sleep")

        var rough = PalmRig(hulls: hulls, attitudes: [pseudo(3), pseudo(9)])
        rough.begin()
        var touches: [Double] = []
        for i in 0..<Int(30 / dt) {
            let t = Double(i) * dt
            rough.push(2 * .pi * (t.truncatingRemainder(dividingBy: 0.7) < 0.28 ? 1.7 : 0.1) * dt, dt: dt)
            for contact in rough.step(dt) {
                assert(contact.strength > 0 && contact.strength <= 1)
                if contact.kind == .knock { touches.append(surfaceGap(rough, full)) }
            }
            assert(rough.gap >= -1e-9)
        }
        assert(rough.knocks >= 20, "Flicking must knock, got \(rough.knocks)")
        touches.sort()
        assert(touches[touches.count * 9 / 10] < 0.03 && touches[0] > -0.06, "A knock must be seen touching, got \(touches[0]) to \(touches.last!)")

        var stops: [Double] = [], settles: [Int] = []
        for speed in [0.5, 1.0, 1.8] {
            var rig = PalmRig(hulls: hulls, attitudes: [pseudo(5), pseudo(6)])
            rig.begin()
            for _ in 0..<480 { rig.push(2 * .pi * speed * dt, dt: dt); _ = rig.step(dt) }
            let counted = rig.turned
            rig.end()
            var time = 0.0, taps = 0
            while rig.spin != 0 { taps += rig.step(dt).filter { $0.kind == .knock }.count; time += dt; assert(time < 3) }
            var settle = time
            while !rig.isStill { taps += rig.step(dt).filter { $0.kind == .knock }.count; settle += dt; assert(settle < 4, "Must come to rest") }
            assert(rig.turned == counted, "Coasting must not count")
            stops.append(time)
            settles.append(taps)
        }
        assert(stops.allSatisfy { (0.5...1.5).contains($0) }, "\(stops)")

        for (rx, ry) in [(1.4, 1.4), (1.9, 1.2), (1.2, 2.0)] {
            var rig = PalmRig(hulls: hulls, attitudes: [pseudo(7), pseudo(8)])
            rig.begin()
            var last = SIMD2<Double>(rx, 0), old = 0.0
            for i in 1...(12 * 180) {
                let a = Double(i) / 180 * 2 * .pi, next = SIMD2<Double>(rx * cos(a), ry * sin(a))
                rig.push(PalmRig.turn(from: last, to: next), dt: 1.0 / 90)
                old += abs(atan2(last.x * next.y - last.y * next.x, simd_dot(last, next)))
                last = next
            }
            assert(abs(rig.turned / old - 1) < 0.02, "Circle count drifted: \(rig.turned / old)")
        }

        var fast = PalmRig(hulls: hulls, attitudes: [pseudo(7), pseudo(8)])
        fast.begin()
        fast.push(.pi, dt: 1.0 / 120)
        assert(fast.turned <= PalmRig.maxSpin / 120 + 1e-9)
        fast.push(.nan, dt: 1.0 / 120)
        assert(fast.turned.isFinite)
        fast.end()
        fast.push(1, dt: 1.0 / 120)
        assert(fast.turned <= PalmRig.maxSpin / 120 + 1e-9)
        print("PalmRigTests passed: coverage \(worst), quiet \(steady.knocks), rough \(rough.knocks), stops \(stops), taps \(settles), even gap \(spaces[spaces.count / 2]), touching \(touches[touches.count / 2])")
    }
}
