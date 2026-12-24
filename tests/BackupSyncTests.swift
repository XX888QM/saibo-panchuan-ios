import Foundation

@main
enum BackupSyncTests {
    private static let today = "2026-11-29"
    private static let yesterday = "2026-11-28"
    private static let legacyKey = "panArchive.v1"

    static func main() throws {
        try cloudArchives()
        try journalRollover()
        try watchTransfers()
        try watchReceipts()
        print("BackupSyncTests passed: old iCloud archives, restore branches, Watch retry and durable deduplication")
    }

    private static func journalRollover() throws {
        let store = TestCloudStore()
        let slot = TestSlot()
        let backup = slot.backup(using: store)
        let cal = Calendar(identifier: .gregorian)
        let start = Date(timeIntervalSince1970: 1_300_000_000)
        let limit = PlayJournal.maximumDays
        func window(startingAt offset: Int) -> [String: DayRecord] {
            Dictionary(uniqueKeysWithValues: (offset..<(offset + limit)).map { index in
                let date = cal.date(byAdding: .day, value: index, to: start)!
                return (DayKey.string(date, calendar: cal), DayRecord(circles: 1))
            })
        }
        backup.save(archive(circles: 3700, days: window(startingAt: 0)))
        let originalKey = slot.key
        assert(store.values[originalKey] != nil)
        backup.save(archive(circles: 3701, days: window(startingAt: 1)))
        assert(slot.key == originalKey)
        let rollingBytes = store.values[originalKey] as? Data
        backup.save(archive(circles: 8000, days: window(startingAt: limit + 2)))
        assert(slot.key != originalKey && store.values[originalKey] as? Data == rollingBytes)
    }

    private static func cloudArchives() throws {
        let store = TestCloudStore()
        let first = TestSlot()
        let second = TestSlot()
        let firstBackup = first.backup(using: store)
        let secondBackup = second.backup(using: store)
        let old = archive(circles: 1200, days: [yesterday: DayRecord(circles: 600), today: DayRecord(circles: 600)])
        let originalBytes = try old.encoded()
        store.values[legacyKey] = originalBytes

        store.hidden = Set([legacyKey])
        let new = archive(circles: 1, days: [today: DayRecord(circles: 1)])
        secondBackup.save(new)
        store.hidden = []
        assert(store.values[legacyKey] as? Data == originalBytes)
        assert(secondBackup.entries().map { $0.archive.totals["walnut"]! }.sorted() == [1, 1200])

        firstBackup.save(old)
        let firstKey = first.key
        let firstBytes = store.values[firstKey] as? Data
        assert(firstBytes != nil && firstKey != second.key)

        let restored = archive(circles: 1300, days: [today: DayRecord(circles: 1)])
        firstBackup.save(restored)
        assert(first.key != firstKey && store.values[firstKey] as? Data == firstBytes)
        let restoredKey = first.key
        let staleSelection = try require(firstBackup.entries().first { $0.id == restoredKey })
        let later = archive(circles: 1301, days: [today: DayRecord(circles: 2)])
        assert(firstBackup.save(later) == .saved)
        assert(first.key == restoredKey)
        assert(firstBackup.remove(staleSelection) == .changed)
        assert(firstBackup.entries().first { $0.id == restoredKey }?.archive.totals["walnut"] == 1301)

        let grown = TestSlot()
        let grownBackup = grown.backup(using: store)
        var worn = later
        worn.strandCircles = ["sandalwood": 0, "amber": 40, "agarwood": 0, "turquoise": 0]
        worn.lifted = ["walnut"]
        assert(grownBackup.save(worn) == .saved)
        let grownKey = grown.key
        worn.strandCircles?["amber"] = 41
        assert(grownBackup.save(worn) == .saved && grown.key == grownKey)
        worn.strandCircles?["amber"] = 3
        assert(grownBackup.save(worn) == .saved && grown.key != grownKey)
        let regrownKey = grown.key
        worn.lifted = []
        assert(grownBackup.save(worn) == .saved && grown.key != regrownKey)
        assert(store.values[grownKey] != nil && store.values[regrownKey] != nil)

        var beads = archive(circles: 0, days: [today: DayRecord(beads: 12)])
        beads.keepsakes["walnut"] = Keepsake(name: "随身", startedAt: Date(), photos: [
            KeepsakePhoto(date: Date(), count: 0, level: 1, caption: "测试", png: Data())
        ])
        let watch = TestSlot()
        watch.backup(using: store).save(beads)
        let decoded = firstBackup.entries().first { $0.id == watch.key }?.archive
        assert(decoded?.journal?[today].beads == 12)
        assert(decoded?.keepsakes["walnut"]?.name == "随身" && decoded?.keepsakes["walnut"]?.photos.isEmpty == true)

        store.values["other"] = Data(repeating: 0, count: 900_000)
        let count = store.values.count
        assert(firstBackup.save(new) == .full)
        assert(first.key == restoredKey && store.values.count == count)
        assert(store.values[legacyKey] as? Data == originalBytes && store.values[firstKey] as? Data == firstBytes)
        store.values.removeValue(forKey: "other")
        let selected = try require(firstBackup.entries().first { $0.id == second.key })
        assert(firstBackup.remove(selected) == .removed)
        assert(firstBackup.remove(selected) == .unavailable)
        assert(store.values[legacyKey] as? Data == originalBytes)
        assert(secondBackup.save(new) == .saved)
    }

    private static func archive(circles: Double, days: [String: DayRecord]) -> PanArchive {
        var totals = Dictionary(uniqueKeysWithValues: PanArchive.itemIDs.map { ($0, 0.0) })
        totals["walnut"] = circles
        let current = Dictionary(uniqueKeysWithValues: totals.keys.map { ($0, 0.0) })
        return PanArchive(totals: totals, today: current, todayDate: today, careDate: "", careStreak: 0,
                          soundVolume: 0.7, woodenFishTone: "clear", haptics: true, feedback: true,
                          progress: true, keepsakes: [:], journal: PlayJournal(days: days))
    }

    private static func watchTransfers() throws {
        let batchID = UUID().uuidString
        let oldPayload = Data("""
        [{"id":"\(batchID)","day":"\(yesterday)","merit":2,"beads":7}]
        """.utf8)
        let saved = try JSONDecoder().decode([WatchTransferQueue.Batch].self, from: oldPayload)
        var queue = WatchTransferQueue(batches: saved)
        let time = try require(ISO8601DateFormatter().date(from: "2026-11-29T12:00:00Z"))
        let batch = try require(queue.prepare(outstanding: [], now: time).first)
        assert(batch.id == batchID && batch.merit == 2 && batch.beads == 7)
        assert(queue.prepare(outstanding: [batchID], now: time.addingTimeInterval(60)).isEmpty)

        queue.finish(batch, succeeded: false, now: time)
        queue.record(day: today, merit: 1, beads: 0, now: time)
        let disk = try JSONEncoder().encode(queue.batches)
        let read = try JSONDecoder().decode([WatchTransferQueue.Batch].self, from: disk)
        var relaunched = WatchTransferQueue(batches: read)
        let early = relaunched.prepare(outstanding: [], now: time.addingTimeInterval(1))
        assert(early.count == 1 && early[0].id != batch.id && early[0].merit == 1)
        let retry = relaunched.prepare(outstanding: [early[0].id], now: time.addingTimeInterval(10))
        assert(retry.count == 1 && retry[0].id == batchID && retry[0].day == yesterday)
        assert(retry[0].merit == 2 && retry[0].beads == 7 && retry[0].attempts == 2)
        relaunched.finish(retry[0], succeeded: true, now: time)
        assert(relaunched.batches.map(\.id) == [early[0].id])

        var upgraded = WatchTransferQueue()
        let reported = try require(WatchTransferQueue.Batch(userInfo: batch.userInfo))
        upgraded.finish(reported, succeeded: false, now: time)
        assert(upgraded.nextRetry(outstanding: []) == time.addingTimeInterval(10))
        assert(upgraded.prepare(outstanding: [], now: time.addingTimeInterval(15)).first?.id == batchID)
    }

    private static func watchReceipts() throws {
        let uuid = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(uuid)
        let suite = "saibo.watch-receipts-tests.\(uuid)"
        let defaults = try require(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let now = try require(ISO8601DateFormatter().date(from: "2026-11-29T12:00:00Z"))
        let store = WatchReceipts(directory: directory, defaults: defaults)
        let first = UUID()
        let receipt = WatchReceipts.Pending(id: first, day: today, totalMerit: 22, todayHits: 3,
                                            dayRecord: DayRecord(seconds: 10, circles: 2, merit: 3, beads: 8))
        try store.stage(receipt)
        let pending = try require(store.pending())
        let receivedBeforeCommit = try store.contains(first, day: today)
        assert(pending.id == first && !receivedBeforeCommit)
        let expected = DayRecord(seconds: 10, circles: 4, merit: 3, beads: 8, practiceDone: true)
        let restored = pending.merging(into: DayRecord(seconds: 2, circles: 4, merit: 1, practiceDone: true))
        assert(restored == expected && pending.merging(into: restored) == restored)
        try store.finish(pending)
        let finished = try store.pending() == nil && store.contains(first, day: today)
        assert(finished)
        for _ in 0..<205 {
            let next = try store.insert(UUID(), day: today)
            assert(next)
        }
        let duplicate = try store.insert(first, day: today)
        let invalid = try store.insert(UUID(), day: "../wrong")
        assert(!duplicate && !invalid)

        try store.stage(receipt)
        try store.preservePendingBeforeRestore()
        let pendingAfterManualRestore = try store.pending()
        let retained = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        assert(pendingAfterManualRestore == nil && retained.contains { $0.hasPrefix("unrecovered-") })

        let migrated = UUID()
        defaults.set(migrated.uuidString.lowercased(), forKey: "appliedWatchIDs")
        store.maintain(now: now)
        let fromLegacy = try WatchReceipts(directory: directory, defaults: defaults).contains(migrated, day: yesterday, now: now)
        assert(fromLegacy && defaults.string(forKey: "appliedWatchIDs") == nil)

        let fallback = UUID()
        store.rememberFallback(fallback, day: today, now: now)
        let fromFallback = try store.contains(fallback, day: today, now: now)
        assert(fromFallback)
        store.maintain(now: now)
        let merged = try store.insert(fallback, day: today)
        assert(!merged, "Fallback receipts must become canonical when storage works again")

        let receiptFile = directory.appendingPathComponent(today)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: receiptFile.path)
        let deadline = now.addingTimeInterval(WatchDeliveryWindow.receiptLifetime)
        store.maintain(now: deadline.addingTimeInterval(-1))
        assert(FileManager.default.fileExists(atPath: receiptFile.path))
        store.maintain(now: deadline)
        assert(!FileManager.default.fileExists(atPath: receiptFile.path))
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw ArchiveError.invalid }
        return value
    }
}

private final class TestCloudStore: CloudArchiveStore {
    var values: [String: Any] = [:]
    var hidden: Set<String> = []
    var dictionaryRepresentation: [String: Any] { values.filter { !hidden.contains($0.key) } }
    func set(_ data: Data?, forKey key: String) { values[key] = data }
    func removeObject(forKey key: String) { values.removeValue(forKey: key) }
    func synchronize() -> Bool { true }
}

private final class TestSlot {
    private var id = UUID()
    var key: String { "panArchive.v2." + id.uuidString }

    func backup(using store: TestCloudStore) -> CloudBackup {
        CloudBackup(store: store, currentSlot: { self.id }, selectSlot: { self.id = $0 })
    }
}
