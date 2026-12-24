import Foundation

struct KeepsakePhoto: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var count: Int
    var level: Int
    var caption: String
    var png: Data
}

struct Keepsake: Codable, Equatable {
    var name = ""
    var startedAt: Date
    var photos: [KeepsakePhoto] = []

    func needsPhoto(at level: Int) -> Bool {
        photos.count < 11 && !photos.contains { $0.level == level }
    }

    func joined(with saved: Keepsake) -> Keepsake {
        Keepsake(name: name.isEmpty ? saved.name : name, startedAt: min(startedAt, saved.startedAt), photos: photos)
    }
}

struct PanArchive: Codable {
    var version = 1
    var exportedAt = Date()
    var totals: [String: Double]
    var today: [String: Double]
    var todayDate: String
    var careDate: String
    var careStreak: Int
    var soundVolume: Double
    var woodenFishTone: String
    var haptics: Bool
    var feedback: Bool
    var progress: Bool
    var keepsakes: [String: Keepsake]
    var playSeconds: [String: Double]
    var journal: PlayJournal?
    var practiceGoal: Int?
    var strandMaterial: String?
    var strandCircles: [String: Double]?
    var lifted: [String]?

    static let materialIDs: Set<String> = ["sandalwood", "amber", "agarwood", "turquoise"]

    static let legacyItemIDs: Set<String> = ["walnut", "sandalwood", "olivePit", "bodhi", "woodenFish"]
    static let itemIDs: Set<String> = legacyItemIDs.union(["vajra", "hulu"])
    static let maximumBytes = 40 * 1024 * 1024
    static let maximumPhotoBytes = 320_000

    init(version: Int = 1, exportedAt: Date = Date(), totals: [String: Double], today: [String: Double], todayDate: String, careDate: String, careStreak: Int, soundVolume: Double, woodenFishTone: String, haptics: Bool, feedback: Bool, progress: Bool, keepsakes: [String: Keepsake], playSeconds: [String: Double] = [:],
         journal: PlayJournal? = nil, practiceGoal: Int? = nil, strandMaterial: String? = nil,
         strandCircles: [String: Double]? = nil, lifted: [String]? = nil) {
        self.journal = journal
        self.practiceGoal = practiceGoal
        self.strandMaterial = strandMaterial
        self.strandCircles = strandCircles
        self.lifted = lifted
        self.version = version
        self.exportedAt = exportedAt
        self.totals = totals
        self.today = today
        self.todayDate = todayDate
        self.careDate = careDate
        self.careStreak = careStreak
        self.soundVolume = soundVolume
        self.woodenFishTone = woodenFishTone
        self.haptics = haptics
        self.feedback = feedback
        self.progress = progress
        self.keepsakes = keepsakes
        self.playSeconds = playSeconds
    }

    enum CodingKeys: String, CodingKey { case version, exportedAt, totals, today, todayDate, careDate, careStreak, soundVolume, woodenFishTone, haptics, feedback, progress, keepsakes, playSeconds, journal, practiceGoal, strandMaterial, strandCircles, lifted }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        exportedAt = try values.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date()
        totals = try values.decode([String: Double].self, forKey: .totals)
        today = try values.decode([String: Double].self, forKey: .today)
        todayDate = try values.decode(String.self, forKey: .todayDate)
        careDate = try values.decode(String.self, forKey: .careDate)
        careStreak = try values.decode(Int.self, forKey: .careStreak)
        soundVolume = try values.decode(Double.self, forKey: .soundVolume)
        woodenFishTone = try values.decode(String.self, forKey: .woodenFishTone)
        haptics = try values.decode(Bool.self, forKey: .haptics)
        feedback = try values.decode(Bool.self, forKey: .feedback)
        progress = try values.decode(Bool.self, forKey: .progress)
        keepsakes = try values.decode([String: Keepsake].self, forKey: .keepsakes)
        playSeconds = try values.decodeIfPresent([String: Double].self, forKey: .playSeconds) ?? [:]
        journal = try values.decodeIfPresent(PlayJournal.self, forKey: .journal)
        practiceGoal = try values.decodeIfPresent(Int.self, forKey: .practiceGoal)
        strandMaterial = try values.decodeIfPresent(String.self, forKey: .strandMaterial)
        strandCircles = try values.decodeIfPresent([String: Double].self, forKey: .strandCircles)
        lifted = try values.decodeIfPresent([String].self, forKey: .lifted)
        normalizeLegacyItems()
    }

    func validate(now: Date = Date()) throws {
        let validCount: (Double) -> Bool = { $0.isFinite && $0 >= 0 && $0 <= 1_000_000_000 }
        guard version == 1,
              Set(totals.keys) == Set(today.keys), Self.validItemKeys(totals.keys),
              totals.values.allSatisfy(validCount), today.values.allSatisfy(validCount),
              Set(totals.keys).allSatisfy({ today[$0]! <= totals[$0]! }),
              (playSeconds.isEmpty || Self.validPlayTimeKeys(playSeconds.keys)), playSeconds.values.allSatisfy(validCount),
              careStreak >= 0, careStreak <= 1_000_000,
              soundVolume.isFinite, (0...1).contains(soundVolume),
              ["clear", "deep", "temple"].contains(woodenFishTone),
              Self.validDay(todayDate), careDate.isEmpty || Self.validDay(careDate),
              Set(keepsakes.keys).isSubset(of: Set(totals.keys)),
              exportedAt.timeIntervalSince1970.isFinite,
              journal?.validate() ?? true,
              practiceGoal.map { (1...21).contains($0) } ?? true,
              strandMaterial.map { Self.materialIDs.contains($0) } ?? true,
              strandCircles.map({ Set($0.keys).isSubset(of: Self.materialIDs) && $0.values.allSatisfy(validCount) }) ?? true,
              lifted.map({ Set($0).isSubset(of: Self.itemIDs) }) ?? true,
              exportedAt <= now.addingTimeInterval(86400) else { throw ArchiveError.invalid }
        for book in keepsakes.values {
            guard book.name.count <= 20, !book.name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
                  book.startedAt.timeIntervalSince1970.isFinite,
                  book.startedAt.timeIntervalSince1970 >= 0, book.startedAt <= now.addingTimeInterval(86400),
                  book.photos.count <= 11,
                  Set(book.photos.map(\.id)).count == book.photos.count else { throw ArchiveError.invalid }
            for photo in book.photos {
                guard validCount(Double(photo.count)),
                      (1...10).contains(photo.level), photo.caption.count <= 40,
                      photo.date >= book.startedAt, photo.date <= now.addingTimeInterval(86400),
                      Self.accepts(photo: photo.png) else { throw ArchiveError.invalid }
            }
        }
    }

    static func decode(_ data: Data) throws -> PanArchive {
        guard data.count <= maximumBytes else { throw ArchiveError.tooLarge }
        let archive = try JSONDecoder().decode(Self.self, from: data)
        try archive.validate()
        return archive
    }

    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let data = try encoder.encode(self)
        guard data.count <= Self.maximumBytes else { throw ArchiveError.tooLarge }
        return data
    }

    static func accepts(photo png: Data) -> Bool {
        png.count <= maximumPhotoBytes && validPNGHeader(png)
    }

    private static func validPNGHeader(_ data: Data) -> Bool {
        guard data.count >= 24, data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
              Array(data[12..<16]) == [73, 72, 68, 82] else { return false }
        let width = data[16..<20].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let height = data[20..<24].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        return (1...1024).contains(width) && (1...1024).contains(height)
    }

    private static func validItemKeys(_ keys: Dictionary<String, Double>.Keys) -> Bool {
        let set = Set(keys)
        return set == legacyItemIDs || set == itemIDs
    }

    private static func validPlayTimeKeys(_ keys: Dictionary<String, Double>.Keys) -> Bool {
        Set(keys).isSubset(of: itemIDs.subtracting(["woodenFish"]))
    }

    private mutating func normalizeLegacyItems() {
        guard Set(totals.keys) == Self.legacyItemIDs, Set(today.keys) == Self.legacyItemIDs else { return }
        totals["vajra"] = 0
        totals["hulu"] = 0
        today["vajra"] = 0
        today["hulu"] = 0
    }

    private static func validDay(_ value: String) -> Bool {
        let fields = value.split(separator: "-", omittingEmptySubsequences: false)
        guard fields.count == 3 else { return false }
        let parts = fields.compactMap { Int($0) }
        guard parts.count == 3, (1970...9999).contains(parts[0]), (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return false }
        let calendar = Calendar(identifier: .gregorian)
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard let date = calendar.date(from: components) else { return false }
        return calendar.dateComponents([.year, .month, .day], from: date) == components
    }
}

struct ArchiveRestore: Codable {
    enum Scope: String, Codable {
        case full, progressOnly

        var recoveryFilename: String {
            self == .full ? "恢复前备份.json" : "iCloud 恢复前进度.json"
        }
    }

    let scope: Scope
    let archive: PanArchive

    init(_ archive: PanArchive, scope: Scope) {
        var archive = archive
        if scope == .progressOnly { archive.keepsakes = archive.keepsakes.mapValues { Keepsake(name: $0.name, startedAt: $0.startedAt) } }
        self.archive = archive
        self.scope = scope
    }

    static func decode(_ data: Data, resuming: Bool = false) throws -> Self {
        guard data.count <= PanArchive.maximumBytes else { throw ArchiveError.tooLarge }
        if let restore = try? JSONDecoder().decode(Self.self, from: data) {
            try restore.archive.validate()
            return Self(restore.archive, scope: restore.scope)
        }

        let archive = try PanArchive.decode(data)
        let scope: Scope = resuming && archive.keepsakes.values.allSatisfy(\.photos.isEmpty) ? .progressOnly : .full
        return Self(archive, scope: scope)
    }

    func encoded() throws -> Data {
        try archive.validate()
        let data = try JSONEncoder().encode(self)
        guard data.count <= PanArchive.maximumBytes else { throw ArchiveError.tooLarge }
        return data
    }
}

enum ArchiveError: LocalizedError {
    case invalid, tooLarge, image, unreadable
    var errorDescription: String? {
        switch self {
        case .invalid: "存档格式或数据不正确，当前进度未被替换。"
        case .tooLarge: "存档超过 40 MB，请选择本应用导出的存档。"
        case .image: "纪念照无法读取，当前进度未被替换。"
        case .unreadable: "纪念册读取失败，原文件已保留。请重试或从存档恢复。"
        }
    }
}

enum KeepsakeStore {
    static func url() throws -> URL {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return directory.appendingPathComponent("keepsakes.json")
    }

    static func load() throws -> [String: Keepsake] {
        let file = try url()
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        return try JSONDecoder().decode([String: Keepsake].self, from: readLimited(file))
    }

    static func save(_ books: [String: Keepsake]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        try write(encoder.encode(books), to: url())
    }

    static func unreadableJournalURL() throws -> URL {
        try url().deletingLastPathComponent().appendingPathComponent("unreadable-journal-\(Int(Date().timeIntervalSince1970)).json")
    }

    static func readJournal(_ data: Data, preservingTo file: @autoclosure () throws -> URL) throws -> PlayJournal? {
        guard !data.isEmpty else { return PlayJournal() }
        if let journal = try? JSONDecoder().decode(PlayJournal.self, from: data) { return journal }
        try write(data, to: file())
        return nil
    }

    static func pendingURL() throws -> URL { try url().deletingLastPathComponent().appendingPathComponent("pending-restore.json") }

    static func readLimited(_ file: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: PanArchive.maximumBytes + 1) ?? Data()
        guard data.count <= PanArchive.maximumBytes else { throw ArchiveError.tooLarge }
        return data
    }

    static func write(_ data: Data, to url: URL) throws {
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    static func preserveFile(_ source: URL, as destination: URL) throws {
        let temporary = destination.appendingPathExtension("recovery")
        if FileManager.default.fileExists(atPath: temporary.path) {
            try FileManager.default.removeItem(at: temporary)
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            let original = try FileManager.default.attributesOfItem(atPath: source.path)
            let saved = try FileManager.default.attributesOfItem(atPath: destination.path)
            if let inode = original[.systemFileNumber] as? NSNumber,
               let volume = original[.systemNumber] as? NSNumber,
               inode == saved[.systemFileNumber] as? NSNumber,
               volume == saved[.systemNumber] as? NSNumber { return }
        }
        try FileManager.default.linkItem(at: source, to: temporary)
        defer { try? FileManager.default.removeItem(at: temporary) }
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: destination)
        }
    }

    static func clearInterruptedPreservation(in directory: URL) throws {
        for name in ["原纪念册.json", "未完成的恢复.json"] {
            let staging = directory.appendingPathComponent(name).appendingPathExtension("recovery")
            if FileManager.default.fileExists(atPath: staging.path) {
                try FileManager.default.removeItem(at: staging)
            }
        }
    }
}

struct QuietSession {
    private(set) var remaining: TimeInterval = 180
    private(set) var running = false
    private var lastTick: TimeInterval?

    mutating func start(at time: TimeInterval) { remaining = 180; running = true; lastTick = time }
    mutating func pause() { lastTick = nil }
    mutating func tick(at time: TimeInterval) {
        guard running else { return }
        if let previous = lastTick { remaining = max(0, remaining - max(0, time - previous)) }
        lastTick = time
        if remaining == 0 { running = false }
    }
    mutating func stop() { running = false; lastTick = nil }
}
