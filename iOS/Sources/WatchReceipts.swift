import Foundation

struct WatchReceipts {
    private static let recentKey = "watchReceiptRecoveryIndex.v1"
    private static let legacyKey = "appliedWatchIDs"

    private struct RecoveryIndex: Codable {
        struct Day: Codable {
            var ids: Set<UUID>
            var updatedAt: Date
        }
        var legacyIDs: Set<UUID> = []
        var legacyDeadline: Date?
        var byDay: [String: Day] = [:]
    }

    struct Pending: Codable {
        let id: UUID
        let day: String
        let totalMerit: Double
        let todayHits: Double?
        let dayRecord: DayRecord

        func merging(into current: DayRecord) -> DayRecord {
            DayRecord(seconds: max(dayRecord.seconds, current.seconds), circles: max(dayRecord.circles, current.circles),
                      merit: max(dayRecord.merit, current.merit), beads: max(dayRecord.beads, current.beads),
                      practiceDone: dayRecord.practiceDone || current.practiceDone)
        }
    }

    let directory: URL
    private let defaults: UserDefaults
    private var pendingFile: URL { directory.appendingPathComponent("pending.json") }

    init(directory: URL, defaults: UserDefaults = .standard) {
        self.directory = directory
        self.defaults = defaults
    }

    static func local() throws -> Self {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return Self(directory: support.appendingPathComponent("WatchReceipts", isDirectory: true))
    }

    func pending() throws -> Pending? {
        do { return try JSONDecoder().decode(Pending.self, from: Data(contentsOf: pendingFile)) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }

    func stage(_ change: Pending) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try KeepsakeStore.write(JSONEncoder().encode(change), to: pendingFile)
    }

    func finish(_ change: Pending) throws {
        _ = try insert(change.id, day: change.day)
        try FileManager.default.removeItem(at: pendingFile)
    }

    func preservePendingBeforeRestore() throws {
        guard FileManager.default.fileExists(atPath: pendingFile.path) else { return }
        let retained = directory.appendingPathComponent("unrecovered-\(UUID().uuidString).json")
        try FileManager.default.moveItem(at: pendingFile, to: retained)
    }

    func contains(_ id: UUID, day: String, now: Date = Date()) throws -> Bool {
        guard DayKey.date(day) != nil else { return false }
        let index = recoveryIndex(now: now)
        if index.legacyIDs.contains(id) || index.byDay[day]?.ids.contains(id) == true { return true }
        return try contains(withUnsafeBytes(of: id.uuid) { Data($0) }, in: storedIDs(for: day))
    }

    func rememberFallback(_ id: UUID, day: String, now: Date) {
        var index = recoveryIndex(now: now)
        var recoveryDay = index.byDay[day] ?? RecoveryIndex.Day(ids: [], updatedAt: now)
        recoveryDay.ids.insert(id)
        recoveryDay.updatedAt = max(recoveryDay.updatedAt, now)
        index.byDay[day] = recoveryDay
        saveRecoveryIndex(index)
    }

    func maintain(now: Date) {
        var index = recoveryIndex(now: now)
        let canMerge = index.byDay.isEmpty || defaults.synchronize()
        let cutoff = now.addingTimeInterval(-WatchDeliveryWindow.receiptLifetime)
        for (day, receipt) in index.byDay {
            guard receipt.updatedAt > cutoff else {
                index.byDay.removeValue(forKey: day)
                continue
            }
            guard canMerge else { continue }
            do {
                for id in receipt.ids { try insert(id, day: day) }
                index.byDay.removeValue(forKey: day)
            } catch { continue }
        }
        saveRecoveryIndex(index)

        let fileKeys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(fileKeys)) else { return }
        for file in files {
            let name = file.lastPathComponent.split(separator: "-", omittingEmptySubsequences: false)
            guard name.count == 3, name.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }),
                  let attributes = try? file.resourceValues(forKeys: fileKeys), attributes.isRegularFile == true,
                  let edited = attributes.contentModificationDate, edited <= cutoff else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    @discardableResult
    func insert(_ id: UUID, day: String) throws -> Bool {
        guard DayKey.date(day) != nil else { return false }
        var stored = try storedIDs(for: day)
        let bytes = withUnsafeBytes(of: id.uuid) { Data($0) }
        guard try !contains(bytes, in: stored) else { return false }
        stored.append(bytes)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try KeepsakeStore.write(stored, to: directory.appendingPathComponent(day))
        return true
    }

    private func storedIDs(for day: String) throws -> Data {
        do { return try Data(contentsOf: directory.appendingPathComponent(day)) }
        catch CocoaError.fileReadNoSuchFile { return Data() }
    }

    private func recoveryIndex(now: Date) -> RecoveryIndex {
        var index = defaults.data(forKey: Self.recentKey)
            .flatMap { try? JSONDecoder().decode(RecoveryIndex.self, from: $0) } ?? RecoveryIndex()
        if let legacy = defaults.string(forKey: Self.legacyKey), !legacy.isEmpty {
            index.legacyIDs.formUnion(legacy.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
            if index.legacyDeadline == nil {
                index.legacyDeadline = now.addingTimeInterval(WatchDeliveryWindow.receiptLifetime)
            }
            saveRecoveryIndex(index)
            if defaults.synchronize() { defaults.removeObject(forKey: Self.legacyKey) }
        }
        if let deadline = index.legacyDeadline, deadline <= now { index.legacyIDs.removeAll() }
        return index
    }

    private func saveRecoveryIndex(_ index: RecoveryIndex) {
        guard let data = try? JSONEncoder().encode(index) else { return }
        defaults.set(data, forKey: Self.recentKey)
    }

    private func contains(_ bytes: Data, in stored: Data) throws -> Bool {
        guard stored.count.isMultiple(of: bytes.count) else { throw ArchiveError.unreadable }
        for offset in stride(from: 0, to: stored.count, by: bytes.count) {
            if stored[offset..<(offset + bytes.count)].elementsEqual(bytes) { return true }
        }
        return false
    }
}
