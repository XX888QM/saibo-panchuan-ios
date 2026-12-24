import Foundation

protocol CloudArchiveStore {
    var dictionaryRepresentation: [String: Any] { get }
    func set(_ data: Data?, forKey key: String)
    func removeObject(forKey key: String)
    func synchronize() -> Bool
}

extension NSUbiquitousKeyValueStore: CloudArchiveStore {}

struct CloudBackup {
    struct Entry: Identifiable {
        let id: String
        let archive: PanArchive
        fileprivate let storedData: Data
    }

    enum SaveResult: Equatable {
        case saved
        case skipped
        case full
    }

    enum RemovalResult: Equatable {
        case removed
        case changed
        case unavailable
    }

    private static let legacyKey = "panArchive.v1"
    private static let slotPrefix = "panArchive.v2."
    private static let byteBudget = 900_000
    private let store: CloudArchiveStore
    private let currentSlot: () throws -> UUID
    private let selectSlot: (UUID) throws -> Void

    init(store: CloudArchiveStore = NSUbiquitousKeyValueStore.default,
         currentSlot: @escaping () throws -> UUID = CloudBackup.localSlotID,
         selectSlot: @escaping (UUID) throws -> Void = CloudBackup.writeLocalSlotID) {
        self.store = store
        self.currentSlot = currentSlot
        self.selectSlot = selectSlot
    }

    func entries() -> [Entry] {
        _ = store.synchronize()
        return store.dictionaryRepresentation.compactMap { key, value -> Entry? in
            guard let data = value as? Data, let archive = Self.decode(data, key: key),
                  archive.hasCloudProgress else { return nil }
            return Entry(id: key, archive: archive, storedData: data)
        }.sorted { lhs, rhs in
            if lhs.archive.exportedAt != rhs.archive.exportedAt { return lhs.archive.exportedAt > rhs.archive.exportedAt }
            return lhs.id < rhs.id
        }
    }

    func remove(_ entry: Entry) -> RemovalResult {
        guard store.synchronize(), let currentValue = store.dictionaryRepresentation[entry.id] else {
            return .unavailable
        }
        guard let currentData = currentValue as? Data, currentData == entry.storedData else { return .changed }
        store.removeObject(forKey: entry.id)
        return .removed
    }

    @discardableResult
    func save(_ archive: PanArchive) -> SaveResult {
        guard archive.hasCloudProgress, store.synchronize(), let slot = try? currentSlot() else { return .skipped }
        var key = Self.slotPrefix + slot.uuidString
        let values = store.dictionaryRepresentation
        var newSlot: UUID?
        if let value = values[key] {
            let previous = Self.decode(value, key: key)
            if previous.map({ archive.preservesCloudProgress(of: $0) }) != true {
                let replacement = UUID()
                key = Self.slotPrefix + replacement.uuidString
                newSlot = replacement
            }
        }

        var backup = archive
        backup.keepsakes = archive.keepsakes.mapValues { book in
            var book = book
            book.photos = []
            return book
        }
        guard let encoded = try? backup.encoded(),
              let compressed = try? (encoded as NSData).compressed(using: .lzfse) else { return .skipped }
        let occupied = values.reduce(0) { size, entry in
            entry.key == key ? size : size + ((entry.value as? Data)?.count ?? 0)
        }
        guard occupied + compressed.length <= Self.byteBudget,
              values[key] != nil || values.count < 1024 else { return .full }
        if let newSlot {
            do { try selectSlot(newSlot) }
            catch { return .skipped }
        }
        store.set(compressed as Data, forKey: key)
        return .saved
    }

    private static func decode(_ value: Any, key: String) -> PanArchive? {
        guard let data = value as? Data else { return nil }
        if key == legacyKey { return try? PanArchive.decode(data) }
        guard key.hasPrefix(slotPrefix), let raw = try? (data as NSData).decompressed(using: .lzfse) else { return nil }
        return try? PanArchive.decode(raw as Data)
    }

    private static func localSlotFile() throws -> URL {
        let files = FileManager.default
        var directory = try files.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        directory.appendPathComponent("CloudBackup", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        var properties = URLResourceValues()
        properties.isExcludedFromBackup = true
        try directory.setResourceValues(properties)
        return directory.appendingPathComponent("slot-id")
    }

    private static func localSlotID() throws -> UUID {
        let file = try localSlotFile()
        if FileManager.default.fileExists(atPath: file.path) {
            guard let id = UUID(uuidString: try String(contentsOf: file, encoding: .utf8)) else { throw ArchiveError.invalid }
            return id
        }
        let id = UUID()
        try id.uuidString.write(to: file, atomically: true, encoding: .utf8)
        return id
    }

    private static func writeLocalSlotID(_ id: UUID) throws {
        try id.uuidString.write(to: localSlotFile(), atomically: true, encoding: .utf8)
    }
}

private extension PanArchive {
    var hasCloudProgress: Bool {
        totals.values.contains { $0 > 0 } || journal?.days.values.contains(where: \.isActive) == true
    }

    func preservesCloudProgress(of previous: Self) -> Bool {
        guard previous.totals.allSatisfy({ (totals[$0.key] ?? 0) >= $0.value }),
              previous.playSeconds.allSatisfy({ (playSeconds[$0.key] ?? 0) >= $0.value }),
              previous.keepsakes.keys.allSatisfy({ keepsakes[$0] != nil }),
              (previous.strandCircles ?? [:]).allSatisfy({ (strandCircles?[$0.key] ?? 0) >= $0.value }),
              Set(previous.lifted ?? []).isSubset(of: lifted ?? []),
              todayDate != previous.todayDate || previous.today.allSatisfy({ (today[$0.key] ?? 0) >= $0.value })
        else { return false }
        guard let oldDays = previous.journal?.days, !oldDays.isEmpty else { return true }
        guard let currentDays = journal?.days else { return false }
        let firstRetainedDay = currentDays.count == PlayJournal.maximumDays && oldDays.keys.contains(where: { currentDays[$0] != nil })
            ? currentDays.keys.compactMap { DayKey.date($0) }.min() : nil
        return oldDays.allSatisfy { key, old in
            guard let current = currentDays[key] else {
                guard let firstRetainedDay, let date = DayKey.date(key) else { return false }
                return date < firstRetainedDay
            }
            return current.seconds >= old.seconds && current.circles >= old.circles
                && current.merit >= old.merit && current.beads >= old.beads
                && (!old.practiceDone || current.practiceDone)
        }
    }
}
