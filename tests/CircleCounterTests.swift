import Foundation

@main
struct CircleCounterTests {
    static func main() {
        var counter = CircleCounter()
        assert(counter.add(359) == 0)
        assert(counter.add(1) == 1)
        assert(counter.remainder == 0)

        counter.reset()
        assert(counter.add(180) == 0)
        assert(counter.add(-180) == 1)
        assert(counter.remainder == 0)

        assert(counter.add(-720) == 2)
        assert(counter.remainder == 0)
        let start = Date(timeIntervalSince1970: 100)
        assert(activePlayInterval(since: nil, at: start, degrees: 1) == 0)
        assert(activePlayInterval(since: start, at: start.addingTimeInterval(0.1), degrees: 0) == 0)
        assert(activePlayInterval(since: start, at: start.addingTimeInterval(0.1), degrees: .nan) == 0)
        assert(activePlayInterval(since: start, at: start.addingTimeInterval(0.6), degrees: 1) == 0)
        assert(activePlayInterval(since: start, at: start.addingTimeInterval(-1), degrees: 1) == 0)
        assert(activePlayInterval(since: start, at: start.addingTimeInterval(0.3), degrees: 1) == 0.15)
        assert(abs(activePlayInterval(since: start, at: start.addingTimeInterval(0.1), degrees: -1) - 0.1) < 0.0001)
        print("CircleCounterTests passed: circle accumulation and active-touch timing bounds")
    }
}
