import SwiftUI
import UIKit

@main
struct PhotoRestoreTests: App {
    var body: some Scene {
        WindowGroup {
            Color.clear.task {
                do {
                    #if targetEnvironment(simulator)
                    let phase = CommandLine.arguments.last ?? ""
                    try await Self.run(phase: phase)
                    print("PhotoRestoreTests passed: \(phase)")
                    exit(EXIT_SUCCESS)
                    #else
                    throw Failure(message: "PhotoRestoreTests require an iOS simulator")
                    #endif
                } catch {
                    print("PhotoRestoreTests failed: \(error)")
                    exit(EXIT_FAILURE)
                }
            }
        }
    }

    @MainActor
    private static func run(phase: String) async throws {
        let bundleID = "com.yunxin.saibopanchuan.restoretests"
        try check(Bundle.main.bundleIdentifier == bundleID, "Use the dedicated test bundle")

        let files = FileManager.default
        let documents = try files.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let source = try KeepsakeStore.url()
        let pending = try KeepsakeStore.pendingURL()
        let fullRecovery = documents.appendingPathComponent("恢复前备份.json")
        let progressRecovery = documents.appendingPathComponent("iCloud 恢复前进度.json")
        let expectedSource = documents.appendingPathComponent("expected-keepsakes.json")
        let expectedFullRecovery = documents.appendingPathComponent("expected-full-recovery.json")

        @MainActor
        func verify(_ state: GameState, total: Double) throws {
            try check(state.storageError == nil, "Photo storage should remain readable")
            let full = try PanArchive.decode(KeepsakeStore.readLimited(expectedFullRecovery))
            let expectedPhoto = full.keepsakes["walnut"]?.photos.first
            let restored = try state.archive()
            let restoredPhoto = restored.keepsakes["walnut"]?.photos.first
            try check(restored.totals["walnut"] == total, "Expected walnut total \(total)")
            try check(restored.journal?.days.values.map(\.circles) == [total], "The selected journal was not restored")
            try check(restored.keepsakes["walnut"]?.name == "本机纪念册", "The local keepsake name changed")
            try check(restored.keepsakes["walnut"]?.photos.count == 1, "The local photo count changed")
            try check(restoredPhoto?.id == expectedPhoto?.id && restoredPhoto?.png == expectedPhoto?.png,
                      "The in-memory photo changed")
            try check(restoredPhoto?.count == 900 && restoredPhoto?.level == 4, "The original photo milestone changed")
            _ = try PanArchive.decode(restored.encoded())
            try check(KeepsakeStore.readLimited(source) == KeepsakeStore.readLimited(expectedSource),
                      "The on-disk keepsake file was rewritten")
            try check(KeepsakeStore.readLimited(fullRecovery) == KeepsakeStore.readLimited(expectedFullRecovery),
                      "The prior full recovery file was rewritten")
            try check(!files.fileExists(atPath: pending.path), "The completed transaction marker still exists")
        }

        switch phase {
        case "two-restores":
            try check(!files.fileExists(atPath: source.path), "Expected a fresh test app container")
            let fixture = try originalArchive()
            try KeepsakeStore.save(fixture.keepsakes)
            try files.copyItem(at: source, to: expectedSource)
            try KeepsakeStore.write(fixture.encoded(), to: fullRecovery)
            try files.copyItem(at: fullRecovery, to: expectedFullRecovery)

            UserDefaults.standard.set(900.0, forKey: "walnutTotalCircles")
            let state = GameState()
            for (incoming, previous) in [(150.0, 900.0), (20.0, 150.0)] {
                try state.restoreCloudBackup(cloudArchive(total: incoming))
                try verify(state, total: incoming)

                let snapshot = try ArchiveRestore.decode(KeepsakeStore.readLimited(progressRecovery))
                try check(snapshot.scope == .progressOnly && snapshot.archive.keepsakes.values.allSatisfy(\.photos.isEmpty),
                          "The exported recovery file should not contain photos")
                try check(snapshot.archive.totals["walnut"] == previous, "The wrong pre-restore progress was exported")
            }
            let snapshot = try ArchiveRestore.decode(KeepsakeStore.readLimited(progressRecovery))
            try state.restore(snapshot)
            try verify(state, total: 150)

            let interrupted = ArchiveRestore(cloudArchive(total: 10), scope: .progressOnly)
            try KeepsakeStore.write(interrupted.encoded(), to: pending)
        case "resume-tagged":
            try check(files.fileExists(atPath: pending.path), "The tagged transaction fixture is missing")
            try verify(GameState(), total: 10)

            try KeepsakeStore.write(cloudArchive(total: 5).encoded(), to: pending)
        case "resume-legacy":
            try check(files.fileExists(atPath: pending.path), "The legacy transaction fixture is missing")
            try verify(GameState(), total: 5)
        case "new-phone":
            let state = GameState()
            var cloud = cloudArchive(total: 700)
            cloud.totals["bodhi"] = 900
            cloud.keepsakes["bodhi"] = Keepsake(name: "云端星月", startedAt: Date().addingTimeInterval(-40 * 86_400))
            try state.restoreCloudBackup(cloud)
            state.select(.bodhi)
            try check(state.displayName == "云端星月" && state.days(with: .bodhi) >= 40, "The start day or name was not restored")

            state.select(.hulu)
            try await Task.sleep(for: .seconds(1))
            state.portraitMaker = { _, _, _ in try? await Task.sleep(for: .seconds(60)); return nil }
            for _ in 0..<80 { state.performPrimaryAction() }
            try check(state.keepsakes["hulu"]?.photos.map(\.level) == [1], "The second photo should still be pending")
            state.select(.woodenFish)
            state.stageTurned(degrees: 1080)

            let reopened = GameState()
            try check(reopened.storageError == nil, "The saved progress no longer validates")
            try check(reopened.archive().today["woodenFish"] == 0, "Turning the wooden fish was counted")
            reopened.select(.hulu)
            try await Task.sleep(for: .seconds(1))
            try check(reopened.keepsakes["hulu"]?.photos.map(\.level) == [1, 2], "The interrupted photo was not retaken")
        default:
            throw Failure(message: "Unknown phase \(phase)")
        }
    }

    @MainActor
    private static func originalArchive() throws -> PanArchive {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        }
        guard let png = image.pngData() else { throw Failure(message: "Could not create the original photo") }
        let date = Date().addingTimeInterval(-60)
        let photo = KeepsakePhoto(date: date, count: 900, level: 4, caption: "已盘玩 900 圈", png: png)
        var archive = cloudArchive(total: 900)
        archive.keepsakes["walnut"] = Keepsake(name: "本机纪念册", startedAt: date, photos: [photo])
        return archive
    }

    private static func cloudArchive(total: Double) -> PanArchive {
        let day = DayKey.string(Date())
        let zeros = Dictionary(uniqueKeysWithValues: PanArchive.itemIDs.map { ($0, 0.0) })
        var totals = zeros
        totals["walnut"] = total
        return PanArchive(totals: totals, today: totals, todayDate: day, careDate: "", careStreak: 0,
                          soundVolume: 0, woodenFishTone: "clear", haptics: false, feedback: false,
                          progress: true, keepsakes: ["walnut": Keepsake(name: "云端纪念册", startedAt: Date())],
                          journal: PlayJournal(days: [day: DayRecord(circles: total)]))
    }

    private static func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try condition() else { throw Failure(message: message) }
    }

    private struct Failure: Error, CustomStringConvertible {
        let message: String
        var description: String { message }
    }
}
