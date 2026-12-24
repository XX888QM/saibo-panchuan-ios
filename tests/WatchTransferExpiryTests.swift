import Foundation

@main
enum WatchTransferExpiryTests {
    static func main() throws {
        try timestampedBatchesExpireAfterSevenDays()
        try legacyBatchesUseTheSameDeadlineAfterRelaunch()
        try expirationDoesNotAssumeGregorianDisplayDates()
        print("WatchTransferExpiryTests passed")
    }

    private static func timestampedBatchesExpireAfterSevenDays() throws {
        let start = Date(timeIntervalSince1970: 1_799_885_123.625)
        let deadline = start.addingTimeInterval(604_800)
        let day = "2027-1-14"
        var queue = WatchTransferQueue()
        queue.record(day: day, merit: 1, beads: 0, now: start)
        queue.record(day: day, merit: 0, beads: 3, now: start.addingTimeInterval(2))
        let batch = queue.prepare(outstanding: [], now: start.addingTimeInterval(3))[0]
        assert(batch.createdAt == start && batch.merit == 1 && batch.beads == 3)
        assert(batch.deliveryDeadline == deadline)
        assert(!batch.isExpired(at: deadline.addingTimeInterval(-0.001)))
        assert(batch.isExpired(at: deadline))

        let persisted = try JSONEncoder().encode(queue.batches)
        let restored = try JSONDecoder().decode([WatchTransferQueue.Batch].self, from: persisted)
        queue = WatchTransferQueue(batches: restored)
        assert(queue.nextExpiry() == deadline)
        let encodedInfo = try PropertyListSerialization.data(fromPropertyList: batch.userInfo, format: .binary, options: 0)
        let decodedInfo = try PropertyListSerialization.propertyList(from: encodedInfo, options: [], format: nil)
        let info = decodedInfo as! [String: Any]
        let completion = WatchTransferQueue.Batch(userInfo: info)!
        assert(completion.id == batch.id && completion.createdAt == start)

        let before = deadline.addingTimeInterval(-1)
        assert(queue.prepare(outstanding: [batch.id], now: before).isEmpty)
        queue.finish(completion, succeeded: false, now: before)
        assert(queue.batches.count == 1 && queue.nextExpiry() == deadline)
        assert(queue.prepare(outstanding: [batch.id], now: deadline).isEmpty)
        assert(queue.batches.isEmpty)
        queue.finish(completion, succeeded: false, now: deadline.addingTimeInterval(1))
        assert(queue.batches.isEmpty)

        queue.record(day: day, merit: 1, beads: 0, now: deadline)
        assert(queue.batches[0].id != batch.id && queue.batches[0].createdAt == deadline)
        var malformed = info
        malformed[WatchMessage.createdAt] = "invalid"
        assert(WatchTransferQueue.Batch(userInfo: malformed) == nil)
    }

    private static func legacyBatchesUseTheSameDeadlineAfterRelaunch() throws {
        let id = UUID().uuidString
        let persisted = Data("""
        [{"id":"\(id)","day":"2024-2-29","merit":1,"beads":0}]
        """.utf8)
        let decoded = try JSONDecoder().decode([WatchTransferQueue.Batch].self, from: persisted)
        let batch = decoded[0]
        let deadline = ISO8601DateFormatter().date(from: "2024-03-08T12:00:00Z")!
        assert(batch.createdAt == nil && batch.userInfo[WatchMessage.createdAt] == nil)
        assert(batch.deliveryDeadline == deadline)
        let gregorian = Calendar(identifier: .gregorian)
        assert(WatchDeliveryWindow.legacyDeadline(for: "2024-02-29", calendar: gregorian) == deadline)
        assert(WatchDeliveryWindow.legacyDeadline(for: "2023-2-29", calendar: gregorian) == nil)
        assert(WatchDeliveryWindow.legacyDeadline(for: "2024-2--29", calendar: gregorian) == nil)

        let callback = WatchTransferQueue.Batch(userInfo: batch.userInfo)!
        var queue = WatchTransferQueue()
        queue.finish(callback, succeeded: false, now: deadline.addingTimeInterval(-60))
        assert(queue.nextExpiry() == deadline)
        let disk = try JSONEncoder().encode(queue.batches)
        queue = WatchTransferQueue(batches: try JSONDecoder().decode([WatchTransferQueue.Batch].self, from: disk))
        assert(queue.nextExpiry() == deadline)
        assert(queue.pruneExpired(at: deadline))
        queue.finish(callback, succeeded: false, now: deadline)
        assert(queue.batches.isEmpty)
    }

    private static func expirationDoesNotAssumeGregorianDisplayDates() throws {
        let now = ISO8601DateFormatter().date(from: "2026-11-29T12:00:00Z")!
        let batch = WatchTransferQueue.Batch(day: "8-11-29", merit: 1, beads: 0, createdAt: now)
        assert(!batch.isExpired(at: now) && batch.isExpired(at: now.addingTimeInterval(604_800)))
        let buddhist = Calendar(identifier: .buddhist)
        let gregorian = Calendar(identifier: .gregorian)
        assert(WatchDeliveryWindow.legacyDeadline(for: "2569-11-29", calendar: buddhist)
               == WatchDeliveryWindow.legacyDeadline(for: "2026-11-29", calendar: gregorian))
        let impossible = WatchTransferQueue.Batch(day: "9999-11-29", merit: 1, beads: 0, createdAt: nil)
        assert(impossible.isExpired(at: now))
    }
}
