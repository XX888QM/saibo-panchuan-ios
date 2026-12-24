import Foundation

enum WatchMessage {
    static let meritDelta = "meritDelta"
    static let beadDelta = "beadDelta"
    static let day = "day"
    static let id = "id"
    static let createdAt = "createdAt"

    static let snapshot = "snapshot"
}

enum WatchDeliveryWindow {
    static let lifetime: TimeInterval = 7 * 24 * 60 * 60
    static let receiptLifetime = lifetime + 2 * 86_400

    static func legacyDeadline(for day: String, calendar: Calendar = .current) -> Date? {
        let parts = day.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count <= 4, parts[1].count <= 2, parts[2].count <= 2,
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let year = Int(parts[0]), (1...9999).contains(year),
              let month = Int(parts[1]), (1...13).contains(month),
              let dayOfMonth = Int(parts[2]), (1...31).contains(dayOfMonth) else { return nil }
        var utc = calendar
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = DateComponents(year: year, month: month, day: dayOfMonth)
        guard let midnight = utc.date(from: components),
              utc.dateComponents([.year, .month, .day], from: midnight) == components else { return nil }
        return midnight.addingTimeInterval(36 * 60 * 60 + lifetime)
    }
}

struct WatchTransferQueue {
    struct Batch: Codable, Sendable {
        let id: String
        let day: String
        var merit: Int
        var beads: Int
        let createdAt: Date?
        var attempts: Int?
        var retryAt: Date?

        init(id: String = UUID().uuidString, day: String, merit: Int, beads: Int, createdAt: Date? = Date()) {
            self.id = id
            self.day = day
            self.merit = merit
            self.beads = beads
            self.createdAt = createdAt
        }

        init?(userInfo: [String: Any]) {
            guard let id = userInfo[WatchMessage.id] as? String, UUID(uuidString: id) != nil,
                  let day = userInfo[WatchMessage.day] as? String, !day.isEmpty,
                  let merit = userInfo[WatchMessage.meritDelta] as? Int, merit >= 0,
                  let beads = userInfo[WatchMessage.beadDelta] as? Int, beads >= 0,
                  merit > 0 || beads > 0 else { return nil }
            let createdAt = userInfo[WatchMessage.createdAt] as? Date
            if userInfo[WatchMessage.createdAt] != nil, createdAt?.timeIntervalSinceReferenceDate.isFinite != true {
                return nil
            }
            self.init(id: id, day: day, merit: merit, beads: beads, createdAt: createdAt)
        }

        var userInfo: [String: Any] {
            var info: [String: Any] = [
                WatchMessage.id: id, WatchMessage.day: day, WatchMessage.meritDelta: merit, WatchMessage.beadDelta: beads
            ]
            info[WatchMessage.createdAt] = createdAt
            return info
        }

        var deliveryDeadline: Date? {
            guard let createdAt else { return WatchDeliveryWindow.legacyDeadline(for: day) }
            return createdAt.timeIntervalSinceReferenceDate.isFinite
                ? createdAt.addingTimeInterval(WatchDeliveryWindow.lifetime) : nil
        }

        func isExpired(at date: Date) -> Bool {
            guard let deadline = deliveryDeadline else { return true }
            return date >= deadline || deadline.timeIntervalSince(date) > WatchDeliveryWindow.receiptLifetime
        }

        mutating func markAttempt(at date: Date) {
            attempts = min(max(attempts ?? 0, 0), 5) + 1
            scheduleRetry(from: date)
        }

        mutating func scheduleRetry(from date: Date) {
            let attempt = min(6, max(1, attempts ?? 1))
            attempts = attempt
            retryAt = date.addingTimeInterval(min(300, 10 * Double(1 << (attempt - 1))))
        }
    }

    private(set) var batches: [Batch]

    init(batches: [Batch] = []) {
        self.batches = batches.map { batch in
            var batch = batch
            if batch.attempts == nil { batch.attempts = 0 }
            return batch
        }
    }

    func unsent(on day: String) -> [Batch] { batches.filter { $0.day == day && ($0.attempts ?? 0) == 0 } }

    mutating func record(day: String, merit: Int, beads: Int, now: Date = Date()) {
        pruneExpired(at: now)
        if let last = batches.indices.last, batches[last].day == day, batches[last].attempts == nil {
            batches[last].merit += merit
            batches[last].beads += beads
        } else {
            batches.append(Batch(day: day, merit: merit, beads: beads, createdAt: now))
        }
    }

    @discardableResult
    mutating func pruneExpired(at now: Date) -> Bool {
        let count = batches.count
        batches.removeAll { $0.isExpired(at: now) }
        return count != batches.count
    }

    mutating func prepare(outstanding: Set<String>, now: Date) -> [Batch] {
        pruneExpired(at: now)
        var ready: [Batch] = []
        for index in batches.indices where !outstanding.contains(batches[index].id) {
            guard (batches[index].retryAt ?? .distantPast) <= now else { continue }
            batches[index].markAttempt(at: now)
            ready.append(batches[index])
        }
        return ready
    }

    mutating func finish(_ completed: Batch, succeeded: Bool, now: Date) {
        if succeeded || completed.isExpired(at: now) {
            batches.removeAll { $0.id == completed.id }
        } else if let index = batches.firstIndex(where: { $0.id == completed.id }) {
            if batches[index].isExpired(at: now) {
                batches.remove(at: index)
            } else {
                batches[index].scheduleRetry(from: now)
            }
        } else {
            var recovered = completed
            recovered.scheduleRetry(from: now)
            batches.append(recovered)
        }
    }

    func nextRetry(outstanding: Set<String>) -> Date? {
        batches.lazy.filter { !outstanding.contains($0.id) }.compactMap(\.retryAt).min()
    }

    func nextExpiry() -> Date? {
        batches.lazy.compactMap(\.deliveryDeadline).min()
    }
}
