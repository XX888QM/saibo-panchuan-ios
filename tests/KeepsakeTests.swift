import Foundation

@main
struct KeepsakeTests {
    static func main() throws {
        let zeros = Dictionary(uniqueKeysWithValues: PanArchive.itemIDs.map { ($0, 0.0) })
        let archive = PanArchive(totals: zeros, today: zeros, todayDate: "2026-10-1", careDate: "", careStreak: 0,
                                 soundVolume: 0.7, woodenFishTone: "clear", haptics: true, feedback: true, progress: true, keepsakes: [:])
        let decoded = try PanArchive.decode(JSONEncoder().encode(archive))
        assert(decoded.totals == zeros)
        let legacyZeros = Dictionary(uniqueKeysWithValues: PanArchive.legacyItemIDs.map { ($0, 0.0) })
        let legacy = PanArchive(totals: legacyZeros, today: legacyZeros, todayDate: "2026-10-1", careDate: "", careStreak: 0,
                                soundVolume: 0.7, woodenFishTone: "clear", haptics: true, feedback: true, progress: true, keepsakes: [:])
        let migrated = try PanArchive.decode(JSONEncoder().encode(legacy))
        assert(migrated.totals["vajra"] == 0 && migrated.today["hulu"] == 0 && migrated.playSeconds.isEmpty)
        var bad = archive
        bad.totals["walnut"] = -1
        rejects(bad)
        bad = archive; bad.today["walnut"] = 1; rejects(bad)
        bad = archive; bad.version = 2; rejects(bad)
        bad = archive; bad.todayDate = "2026-2-30"; rejects(bad)
        bad = archive; bad.todayDate = "2026-x-10-1"; rejects(bad)
        bad = archive; bad.totals["unknown"] = 0; rejects(bad)
        bad = archive; bad.today.removeValue(forKey: "vajra"); rejects(bad)
        bad = archive; bad.soundVolume = .infinity; rejects(bad)
        bad = archive; bad.playSeconds = ["unknown": 1]; rejects(bad)
        bad = archive; bad.playSeconds = ["walnut": -1]; rejects(bad)
        bad = archive; bad.keepsakes["walnut"] = Keepsake(name: String(repeating: "字", count: 21), startedAt: Date()); rejects(bad)
        bad = archive; bad.keepsakes["walnut"] = Keepsake(name: "名字\n", startedAt: Date()); rejects(bad)
        var legacyWithNewKeepsake = legacy
        legacyWithNewKeepsake.keepsakes["vajra"] = Keepsake(startedAt: Date())
        rejects(legacyWithNewKeepsake)
        var header = Data([137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82,0,0,1,164,0,0,1,164])
        let start = Date().addingTimeInterval(-10)
        bad = archive
        bad.keepsakes["walnut"] = Keepsake(startedAt: start, photos: [KeepsakePhoto(date: start, count: 0, level: 1, caption: "初见", png: header)])
        try bad.validate()
        var rewound = bad
        rewound.keepsakes["walnut"]!.photos[0].count = 1200
        let afterRewind = try PanArchive.decode(rewound.encoded())
        assert(afterRewind.keepsakes["walnut"]?.photos[0].count == 1200)
        rewound.keepsakes["walnut"]!.photos[0].count = -1
        rejects(rewound)
        let legacyProgress = try ArchiveRestore.decode(archive.encoded(), resuming: true)
        assert(legacyProgress.scope == .progressOnly)
        let explicitFile = try ArchiveRestore.decode(ArchiveRestore(archive, scope: .full).encoded(), resuming: true)
        assert(explicitFile.scope == .full)
        let progress = try ArchiveRestore.decode(ArchiveRestore(afterRewind, scope: .progressOnly).encoded(), resuming: true)
        assert(progress.scope == .progressOnly && progress.archive.keepsakes["walnut"] == Keepsake(startedAt: start))
        let own = Keepsake(startedAt: start.addingTimeInterval(-60), photos: afterRewind.keepsakes["walnut"]!.photos)
        let saved = Keepsake(name: "老物件", startedAt: start.addingTimeInterval(-3600))
        assert(own.joined(with: saved) == Keepsake(name: "老物件", startedAt: saved.startedAt, photos: own.photos))
        assert(saved.joined(with: Keepsake(name: "别的", startedAt: start)) == saved)
        header[16] = 127
        bad.keepsakes["walnut"]!.photos[0].png = header
        rejects(bad)
        var largest = archive
        var fullPhoto = Data([137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82,0,0,1,44,0,0,1,44])
        fullPhoto.append(Data(repeating: 255, count: PanArchive.maximumPhotoBytes - fullPhoto.count))
        for key in PanArchive.itemIDs {
            largest.keepsakes[key] = Keepsake(startedAt: start, photos: (0..<11).map { _ in
                KeepsakePhoto(date: start, count: 0, level: 1, caption: "初见", png: fullPhoto)
            })
        }
        let largestData = try largest.encoded()
        assert(largestData.count <= PanArchive.maximumBytes)
        _ = try PanArchive.decode(largestData)
        do { _ = try PanArchive.decode(Data(repeating: 0, count: PanArchive.maximumBytes + 1)); assertionFailure("Oversize accepted") }
        catch { assert(error is ArchiveError) }

        var quiet = QuietSession()
        quiet.start(at: 0); quiet.tick(at: 60)
        assert(quiet.remaining == 120)
        quiet.pause(); quiet.tick(at: 1000)
        assert(quiet.remaining == 120)
        quiet.tick(at: 1119); assert(quiet.remaining == 1 && quiet.running)
        quiet.tick(at: 1120); assert(quiet.remaining == 0 && !quiet.running)
        quiet.start(at: 1200); quiet.stop(); quiet.tick(at: 2000)
        assert(quiet.remaining == 180 && !quiet.running)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("saibo-recovery-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = directory.appendingPathComponent("damaged.json")
        let preserved = directory.appendingPathComponent("preserved.json")
        FileManager.default.createFile(atPath: original.path, contents: Data())
        let handle = try FileHandle(forWritingTo: original)
        try handle.truncate(atOffset: UInt64(PanArchive.maximumBytes + 1))
        try handle.close()
        try KeepsakeStore.preserveFile(original, as: preserved)
        try KeepsakeStore.preserveFile(original, as: preserved)
        let beforeSize = try FileManager.default.attributesOfItem(atPath: preserved.path)[.size] as? Int
        assert(beforeSize == PanArchive.maximumBytes + 1)
        try KeepsakeStore.write(Data("new".utf8), to: original)
        let afterSize = try FileManager.default.attributesOfItem(atPath: preserved.path)[.size] as? Int
        assert(afterSize == PanArchive.maximumBytes + 1)
        try KeepsakeStore.preserveFile(original, as: preserved)
        let replacement = try Data(contentsOf: preserved)
        assert(replacement == Data("new".utf8))
        #if os(macOS)
        let staged = preserved.appendingPathExtension("recovery")
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sh")
        child.arguments = ["-c", "ln \"$1\" \"$2\" && kill -9 $$", "saibo-recovery-check", original.path, staged.path]
        try child.run(); child.waitUntilExit()
        assert(child.terminationReason == .uncaughtSignal)
        assert(FileManager.default.fileExists(atPath: staged.path))
        try KeepsakeStore.preserveFile(original, as: preserved)
        assert(!FileManager.default.fileExists(atPath: staged.path))
        let startupStaging = directory.appendingPathComponent("原纪念册.json.recovery")
        try FileManager.default.linkItem(at: original, to: startupStaging)
        try KeepsakeStore.clearInterruptedPreservation(in: directory)
        assert(!FileManager.default.fileExists(atPath: startupStaging.path))
        assert(FileManager.default.fileExists(atPath: original.path))
        #endif
        print("KeepsakeTests passed: archive bounds, dates, image dimensions, round-trip, quiet pause/finish/cancel")
    }

    static func rejects(_ archive: PanArchive) {
        do { try archive.validate(); assertionFailure("Invalid archive accepted") }
        catch {}
    }
}
