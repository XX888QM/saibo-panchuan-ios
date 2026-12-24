import Foundation
import simd

@main
enum HandRigTests {
    static func main() {
        let dt = 1.0 / 240
        for count in [10, 12, 16, 17] {
            var strand = StrandRig(count: count, pitch: 1.4)
            strand.begin()
            var clicks = 0
            for _ in 0..<Int(20 / dt) {
                strand.push(travel: 1.4 * 1.5 * dt, across: 0)
                clicks += strand.step(dt).filter { $0.kind == .knock }.count
            }
            let passed = strand.takePassed()
            assert(abs(Double(passed) - strand.offset) <= 1, "\(count): \(passed) beads for \(strand.offset)")
            assert(clicks == passed, "One bead, one click: \(clicks) for \(passed)")
            assert(strand.takePassed() == 0)
            strand.end()
            var time = 0.0, tail = 0
            while !strand.isStill { tail += strand.step(dt).filter { $0.kind == .knock }.count; time += dt; assert(time < 2.5, "Cord must settle") }
            assert(strand.offset == strand.offset.rounded() && strand.lag == 0)
            assert(tail <= 2 && time > 0.12)
        }

        var jitter = StrandRig(count: 12, pitch: 1.4)
        jitter.begin()
        var noise = 0
        for i in 0..<2400 { jitter.push(travel: (i / 20) % 2 == 0 ? 0.004 : -0.004, across: 0); noise += jitter.step(dt).filter { $0.kind == .knock }.count }
        assert(noise == 0 && jitter.takePassed() == 0, "A trembling thumb must not count")

        var tapped = StrandRig(count: 12, pitch: 1.4)
        tapped.begin()
        for _ in 0..<60 { assert(tapped.step(dt).isEmpty) }
        tapped.end()
        for _ in 0..<240 { assert(tapped.step(dt).isEmpty) }
        assert(tapped.isStill)

        var pulled = StrandRig(count: 12, pitch: 1.4)
        pulled.begin()
        for _ in 0..<40 { pulled.push(travel: 0.018, across: 0); _ = pulled.step(dt) }
        let stretched = pulled.lag
        pulled.end()
        var rebound = 0.0
        for _ in 0..<240 { _ = pulled.step(dt); rebound = min(rebound, pulled.lag) }
        assert(stretched > 0.12 && rebound < -0.02, "The cord must spring back: \(stretched) to \(rebound)")
        for bead in 0..<11 { assert(pulled.arc(bead: bead, under: 5) < pulled.arc(bead: bead + 1, under: 5)) }

        var reverse = StrandRig(count: 12, pitch: 1.4)
        reverse.begin()
        for _ in 0..<480 { reverse.push(travel: 0.01, across: 0); _ = reverse.step(dt) }
        for _ in 0..<480 { reverse.push(travel: -0.01, across: 0.004); _ = reverse.step(dt) }
        assert(reverse.takePassed() > 0 && abs(reverse.offset) < 0.1)
        reverse.push(travel: .nan, across: .infinity)
        assert(reverse.offset.isFinite)
        reverse.halt()
        assert(reverse.isStill)

        let path = StrandPath(length: StrandHand.perimeter)
        for arc in stride(from: 0.0, to: path.length, by: 0.37) {
            let spot = path.place(arc), back = path.nearest(spot.point)
            assert(min(abs(back - arc), path.length - abs(back - arc)) < 0.03 && abs(simd_length(spot.along) - 1) < 1e-9)
        }
        for (count, half) in [(12, 0.97), (10, 1.5), (16, 0.97), (17, 0.95)] {
            var hand = StrandHand(.init(name: "bead", hulls: [], half: half), count: count)
            hand.begin(at: [1.7, 1.2])
            var at = 0.3
            for _ in 0..<960 {
                let from = path.place(at).point
                at += 0.008
                hand.push(from: from, to: path.place(at).point, dt: dt)
                _ = hand.step(dt)
                let poses = hand.poses()
                assert(poses.count == count * 2)
                for i in 0..<count {
                    let gap = simd_length(poses[i].position - poses[(i + 1) % count].position) / (2 * half * hand.scale)
                    assert(gap > 0.94 && gap < 1.3, "\(count): beads overlap or part \(gap)")
                }
            }
            assert(abs(hand.turned - 0.008 * 960 / path.length * 360 * StrandHand.pace) < 6, "\(hand.turned)")
            assert(abs(hand.takePassed() - Int(0.008 * 960 / path.length * Double(count))) <= 1)
        }

        var gourd = GourdRig()
        gourd.begin()
        for _ in 0..<480 { gourd.push(across: 0.012, along: 0.004); _ = gourd.step(dt) }
        let moving = gourd.spin
        assert(moving > 1)
        gourd.end()
        var rest = 0.0
        while !gourd.isStill { _ = gourd.step(dt); rest += dt; assert(rest < 3) }
        assert(rest > 0.3 && gourd.slide == 0 && gourd.lean == 0)

        var fish = FishRig()
        fish.strike()
        var landing = 0.0
        while !fish.landed { fish.step(dt); landing += dt }
        assert(abs(landing - FishRig.strikeTime) < 0.006 && fish.mallet < 0.05)
        for _ in 0..<8 {
            fish.strike()
            var high = 0.0, low = 1.0
            for _ in 0..<Int(0.15 / dt) { fish.step(dt); high = max(high, fish.mallet); low = min(low, fish.mallet) }
            assert(high > 0.08 && low < 0.03, "Every quick tap must move the mallet: \(high) \(low)")
        }
        var settle = 0.0
        while !fish.isStill { fish.step(dt); settle += dt; assert(settle < 2) }
        let ball = (0..<4000).map { index -> SIMD3<Double> in
            let y = 1 - 2 * (Double(index) + 0.5) / 4000, turn = Double(index) * 2.39996, ring = (1 - y * y).squareRoot()
            return SIMD3(ring * cos(turn), y, ring * sin(turn)) * 1.3
        }
        var knocker = FishHand(.init(name: "fish", hulls: [ball, []], half: 1.3))
        func gapToBody() -> Double {
            let poses = knocker.poses(), head = poses[1].position + poses[1].attitude.act([0, FishHand.headRadius, 0]) * knocker.scale
            return simd_length(head - poses[0].position) - (1.3 + FishHand.headRadius) * knocker.scale
        }
        func tail() -> SIMD3<Double> { let pose = knocker.poses()[1]; return pose.position + pose.attitude.act([FishHand.handle.x, FishHand.handle.y, 0]) * knocker.scale }
        let atRest = tail()
        assert(abs(gapToBody()) < 0.12 && atRest.y > 0 && atRest.y < 0.2, "The mallet must lean on the fish and the cloth: \(gapToBody()) \(atRest.y)")
        knocker.strike()
        var widest = 0.0
        while !knocker.isStill {
            _ = knocker.step(dt)
            widest = max(widest, gapToBody())
            assert(gapToBody() > -0.12 && simd_length(tail() - atRest) < 1e-6, "The mallet swings about its tail and stays outside")
        }
        assert(widest > 0.3)

        let pear = ball.map { SIMD3($0.x * 0.72, $0.y * 0.72 - 0.75, $0.z * 0.72) } + ball.map { SIMD3($0.x * 0.45, $0.y * 0.45 + 0.75, $0.z * 0.45) }
        let lying = GourdHand(.init(name: "gourd", hulls: [pear], half: 1.7)), pose = lying.poses()[0]
        let lowest = pear.map { (pose.position + pose.attitude.act($0) * lying.scale).y }.min()!
        assert(abs(lowest) < 0.12, "The gourd must rest on the cloth: \(lowest)")
        print("HandRigTests passed: beads, cord rebound \(rebound), gourd rest \(rest), mallet")
    }
}
