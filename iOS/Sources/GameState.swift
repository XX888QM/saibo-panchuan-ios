import SwiftUI
#if os(iOS)
import UIKit
import ImageIO
import WidgetKit
import AVFoundation
#endif

enum Item: String, CaseIterable, Identifiable {
    case walnut
    case sandalwood
    case woodenFish
    case olivePit
    case bodhi
    case vajra
    case hulu

    var id: String { rawValue }

    var title: String {
        switch self {
        case .walnut: "狮子头"
        case .sandalwood: "小叶紫檀"
        case .olivePit: "橄榄核"
        case .bodhi: "星月菩提"
        case .vajra: "金刚菩提"
        case .hulu: "葫芦"
        case .woodenFish: "木鱼"
        }
    }

    var assetName: String {
        switch self {
        case .walnut: "WalnutLionheadA"
        case .sandalwood: "RedSandalwoodString"
        case .olivePit: "OlivePitBracelet"
        case .bodhi: "BodhiBracelet"
        case .vajra: "VajraBracelet"
        case .hulu: "HuluGourd"
        case .woodenFish: "WoodenFish"
        }
    }

    var usesVerticalSwipe: Bool { self == .sandalwood || self == .hulu }
    var hasElasticCord: Bool { self == .sandalwood || self == .olivePit || self == .bodhi || self == .vajra }
    var isWoodenFish: Bool { self == .woodenFish }
    var countUnit: String { self == .hulu ? "次" : (isWoodenFish ? "槌" : "圈") }

    var beadCount: Int? {
        switch self {
        case .sandalwood: BeadMotion.count
        case .olivePit: 10
        case .bodhi: 16
        case .vajra: 17
        case .walnut, .hulu, .woodenFish: nil
        }
    }

    var soundPeriod: Double { beadCount.map { 360 / Double($0) } ?? (self == .walnut ? 180 : 360) }

    var patinaLevels: [Level] { patinaLevels(.sandalwood) }

    func patinaLevels(_ material: BeadMaterial) -> [Level] {
        voice(material).stages.enumerated().map { index, stage in
            Level(value: index + 1, name: stage.line, plain: stage.plain, threshold: PatinaRules.thresholds[index])
        }
    }
}

enum AutoKnockPace: Int, CaseIterable, Identifiable {
    case slow = 40
    case steady = 70
    case brisk = 110

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .slow: "慢"
        case .steady: "中"
        case .brisk: "快"
        }
    }
    var interval: Double { 60 / Double(rawValue) }
}

enum AutoKnockTimer: Int, CaseIterable, Identifiable {
    case off = 0
    case five = 5
    case ten = 10
    case twenty = 20
    case thirty = 30
    case hour = 60

    var id: Int { rawValue }
    var title: String { self == .off ? "不定时" : (self == .hour ? "1 小时" : "\(rawValue) 分钟") }
    var shortTitle: String { self == .off ? "定时" : (self == .hour ? "1小时" : "\(rawValue)分") }
}

enum WoodenFishTone: String, CaseIterable, Identifiable {
    case clear
    case deep
    case temple

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clear: "清脆"
        case .deep: "浑厚"
        case .temple: "寺院余韵"
        }
    }

    var resourceName: String {
        switch self {
        case .clear: "mokugyo-hit"
        case .deep: "muyu-deep"
        case .temple: "muyu-temple"
        }
    }

    var playerCount: Int {
        switch self {
        case .clear: 3
        case .deep: 5
        case .temple: 8
        }
    }
}

struct Level {
    let value: Int
    let name: String
    let plain: String
    let threshold: Double
}

#if os(iOS)
@MainActor
final class GameState: ObservableObject {
    @AppStorage("patinaHaptics") var hapticsEnabled = true
    @Published private(set) var keepsakes: [String: Keepsake] = [:]
    @Published var storageError: String?
    private var keepsakesReadable = true
    private var restorePending = false
    @Published private(set) var isQuiet = false
    @Published private(set) var quietSession = QuietSession()
    @Published var quietFinished = false
    @AppStorage("walnutTotalCircles") private var walnutTotalCircles = 0.0
    @AppStorage("sandalwoodTotalCircles") private var sandalwoodTotalCircles = 0.0
    @AppStorage("olivePitTotalCircles") private var olivePitTotalCircles = 0.0
    @AppStorage("bodhiTotalCircles") private var bodhiTotalCircles = 0.0
    @AppStorage("vajraTotalCircles") private var vajraTotalCircles = 0.0
    @AppStorage("huluTotalCircles") private var huluTotalCircles = 0.0
    @AppStorage("walnutTodayCircles") private var walnutTodayCircles = 0.0
    @AppStorage("sandalwoodTodayCircles") private var sandalwoodTodayCircles = 0.0
    @AppStorage("olivePitTodayCircles") private var olivePitTodayCircles = 0.0
    @AppStorage("bodhiTodayCircles") private var bodhiTodayCircles = 0.0
    @AppStorage("vajraTodayCircles") private var vajraTodayCircles = 0.0
    @AppStorage("huluTodayCircles") private var huluTodayCircles = 0.0
    @AppStorage("walnutActivePlaySeconds") private var walnutActivePlaySecondsStored = 0.0
    @AppStorage("sandalwoodActivePlaySeconds") private var sandalwoodActivePlaySecondsStored = 0.0
    @AppStorage("olivePitActivePlaySeconds") private var olivePitActivePlaySecondsStored = 0.0
    @AppStorage("bodhiActivePlaySeconds") private var bodhiActivePlaySecondsStored = 0.0
    @AppStorage("vajraActivePlaySeconds") private var vajraActivePlaySecondsStored = 0.0
    @AppStorage("huluActivePlaySeconds") private var huluActivePlaySecondsStored = 0.0
    @AppStorage("woodenFishMerit") private var woodenFishMerit = 0.0
    @AppStorage("woodenFishTodayHits") private var woodenFishTodayHits = 0.0
    @AppStorage("woodenFishTone") var woodenFishTone = WoodenFishTone.clear.rawValue
    @AppStorage("woodenFishAutoPace") var autoKnockPace = AutoKnockPace.steady.rawValue
    @Published private(set) var autoKnocking = false {
        didSet {
            UIApplication.shared.isIdleTimerDisabled = autoKnocking
            SoundSession.update(soundscape: soundscapeActive, autoKnock: autoKnocking)
        }
    }
    private var autoKnockElapsed = 0.0
    @AppStorage("woodenFishAutoMinutes") var autoKnockMinutes = AutoKnockTimer.off.rawValue {
        didSet { if autoKnocking { armAutoKnockDeadline() } }
    }
    @Published private(set) var autoKnockSecondsLeft: Int?
    private var autoKnockDeadline: TimeInterval?
    private var autoKnockTimer: Timer?
    private var nextAutoKnockAt: TimeInterval = 0
    private var lastKnockAt: Date?

    @AppStorage("playJournal") private var journalData = Data()
    private(set) var journal = PlayJournal()
    private var journalDirty = false
    private var journalReadable = true
    private var lastJournalSave = Date.distantPast
    private var lastWidgetReload = Date.distantPast

    @AppStorage("practiceOn") var practiceOn = false
    @AppStorage("practiceGoalMalas") private var practiceGoalMalas = 1
    @Published private(set) var malaPulse = 0
    private var beadRemainder = 0.0

    @AppStorage("strandMaterial") private var strandMaterialRaw = BeadMaterial.sandalwood.rawValue
    private var strandCircles = StrandCircles(nil, total: 0)
    private var liftedItems: Set<String> = []

    @AppStorage("soundscapeScene") var soundscapeSceneRaw = SoundscapeScene.rain.rawValue {
        didSet { if soundscapeActive, soundscapeSceneRaw != oldValue { startSoundscape() } }
    }
    @AppStorage("soundscapeMinutes") var soundscapeMinutes = 30 {
        didSet { if soundscapeActive, soundscapeMinutes != oldValue { armSoundscapeDeadline() } }
    }
    @AppStorage("soundscapeFish") var soundscapeFish = true
    @Published private(set) var soundscapeActive = false {
        didSet { SoundSession.update(soundscape: soundscapeActive, autoKnock: autoKnocking) }
    }
    @Published private(set) var soundscapeSecondsLeft: Int?
    private let ambient = AmbientPlayer()
    private var soundscapeTimer: Timer?
    private var soundscapeDeadline: TimeInterval?
    private var nextAmbientKnockAt: TimeInterval = 0

    @Published private(set) var cloudRestoreOffers: [CloudBackup.Entry] = []
    @Published private(set) var cloudBackupNeedsSpace = false
    @AppStorage("cloudRestoreDeclined") private var cloudRestoreDeclined = false
    private let cloudBackup = CloudBackup()
    private let watchSync = WatchSync()
    @AppStorage("todayDate") private var todayDate = ""
    @AppStorage("showPatinaFeedback") var showPatinaFeedback = true
    @AppStorage("showPatinaProgress") private var showPatinaProgress = true
    @AppStorage("patinaSoundVolume") var soundVolume = 0.7
    @AppStorage("hasSeenWalnutGuide") private var hasSeenWalnutGuide = false
    @AppStorage("hasSeenSandalwoodGuide") private var hasSeenSandalwoodGuide = false
    @AppStorage("hasSeenOlivePitGuide") private var hasSeenOlivePitGuide = false
    @AppStorage("hasSeenBodhiGuide") private var hasSeenBodhiGuide = false
    @AppStorage("hasSeenVajraGuide") private var hasSeenVajraGuide = false
    @AppStorage("hasSeenHuluGuide") private var hasSeenHuluGuide = false
    @AppStorage("hasSeenWoodenFishGuide") private var hasSeenWoodenFishGuide = false
    @AppStorage("dailyCareDate") private var dailyCareDate = ""
    @AppStorage("dailyCareStreak") private var dailyCareStreak = 0

    @Published private(set) var item: Item = UserDefaults.standard.string(forKey: "lastItem").flatMap(Item.init(rawValue:)) ?? .walnut
    @Published var muted = UserDefaults.standard.bool(forKey: "muted") {
        didSet {
            UserDefaults.standard.set(muted, forKey: "muted")
            if muted { sound.silence() }
        }
    }
    @Published var remark: Remark?
    @AppStorage("remarkDay") private var remarkDay = ""
    @AppStorage("remarkTurn") private var remarkTurn = 0
    private var remarkTask: Task<Void, Never>?
    private var handTurned = false
    private var crossedStage = false
    private var pieceChanged = false

    var portraitMaker: ((Item, BeadMaterial, Double) async -> Data?)?
    private var pendingPortraits: Set<String> = []

    private let sound = PatinaSound()
    var walnuts = WalnutPhysics()
    var theta = 0.0
    var cord = CordSpring()
    private var sandalwoodRoll = SandalwoodRoll()
    private var sandalwoodInput = SandalwoodDragInput()
    private var speed = 0.0
    private var lastFrame: Date?
    private var lastPoint: CGPoint?
    private var lastAngle: Double?
    private var lastMoveAt = Date.distantPast
    private var circleCounter = CircleCounter()
    private var isInteracting = false
    private var pendingPlaySeconds: [Item: Double] = [:]
    private var lastActiveMoveAt: Date?
    private var lastPlaySaveAt = Date.distantPast
    var collisionGlow = 0.0
    var patinaFlow = 0.0
    var warmth = 0.0
    var woodenFishStrikeElapsed = 0.0

    private let dailyCareGoal = 100

    init() {
        loadJournal()
        let defaults = UserDefaults.standard
        settleGrowth(strandCircles: defaults.dictionary(forKey: "strandCircles") as? [String: Double],
                     lifted: defaults.stringArray(forKey: "liftedItems"))
        resetTodayIfNeeded()
        defer { finishLaunch() }
        do {
            let pending = try KeepsakeStore.pendingURL()
            restorePending = FileManager.default.fileExists(atPath: pending.path)
            let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            try KeepsakeStore.clearInterruptedPreservation(in: documents)
            if restorePending {
                let restore = try ArchiveRestore.decode(KeepsakeStore.readLimited(pending), resuming: true)
                if restore.scope == .progressOnly {
                    do { keepsakes = try KeepsakeStore.load() }
                    catch {
                        keepsakesReadable = false
                        storageError = ArchiveError.unreadable.localizedDescription
                    }
                }
                try completeRestore(restore)
            } else {
                keepsakes = try KeepsakeStore.load()
                try archive().validate()
            }
        }
        catch {
            keepsakes = [:]
            keepsakesReadable = false
            storageError = restorePending
                ? "上次恢复未能完成，原备份已保留。请从右上角“更多 → 存档与恢复”重新导入一份完整存档。"
                : ArchiveError.unreadable.localizedDescription
        }
    }

    private func loadJournal() {
        do {
            if let saved = try KeepsakeStore.readJournal(journalData, preservingTo: KeepsakeStore.unreadableJournalURL()) {
                journal = saved
                return
            }
            journalData = Data()
            storageError = "日历没能读出来，原来的数据已经另存了一份，从今天起重新记。"
        } catch {
            journalReadable = false
            storageError = "日历没能读出来，原来的数据还留在原处，这几次盘玩先不记进日历。"
        }
    }

    private var storedTotals: [String: Double] {
        Dictionary(uniqueKeysWithValues: Item.allCases.map { ($0.id, storedTotal(of: $0)) })
    }

    private func settleGrowth(strandCircles saved: [String: Double]?, lifted: [String]?) {
        strandCircles = StrandCircles(saved, total: sandalwoodTotalCircles)
        liftedItems = PatinaRules.lifted(lifted, totals: storedTotals)
        UserDefaults.standard.set(strandCircles.counts, forKey: "strandCircles")
        UserDefaults.standard.set(liftedItems.sorted(), forKey: "liftedItems")
    }

    var displayName: String { name(of: item) }
    var plainName: String { title(of: item) }

    func title(of piece: Item) -> String { piece == .sandalwood ? strandMaterial.title : piece.title }

    func name(of piece: Item) -> String {
        guard let name = keepsakes[piece.id]?.name, !name.isEmpty else { return title(of: piece) }
        return name
    }
    var currentKeepsake: Keepsake? { keepsakes[item.id] }
    var quietRemaining: String {
        let seconds = Int(ceil(quietSession.remaining))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    func startQuiet() {
        isQuiet = true
        quietFinished = false
        quietSession.start(at: ProcessInfo.processInfo.systemUptime)
        dismissRemark()
    }

    func tickQuiet(active: Bool) {
        guard isQuiet else { return }
        guard active else { quietSession.pause(); return }
        let wasRunning = quietSession.running
        quietSession.tick(at: ProcessInfo.processInfo.systemUptime)
        if wasRunning && !quietSession.running {
            quietFinished = true
            if hapticsEnabled { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        }
    }

    func endQuiet() { isQuiet = false; quietFinished = false; quietSession.stop() }

    func ensureKeepsake() {
        guard keepsakesReadable, !restorePending else { return }
        if keepsakes[item.id] == nil {
            var updated = keepsakes
            updated[item.id] = Keepsake(startedAt: Date())
            persistKeepsakes(updated)
        }
        let first = currentKeepsake?.photos.isEmpty == true
        guard first || !item.isWoodenFish else { return }
        remember(caption: first ? (totalCount > 0 ? "已经上手" : "初见") : level.name, level: level.value)
    }

    func renameKeepsake(_ name: String) {
        guard keepsakesReadable else { storageError = ArchiveError.unreadable.localizedDescription; return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 20, !trimmed.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            storageError = "名字最多 20 个字，请不要使用换行或控制字符。"; return
        }
        ensureKeepsake()
        var updated = keepsakes
        updated[item.id]?.name = trimmed
        persistKeepsakes(updated)
    }

    private func persistKeepsakes(_ books: [String: Keepsake]) {
        do { try KeepsakeStore.save(books); keepsakes = books }
        catch { storageError = "纪念册未能保存，请检查可用空间后重试。" }
    }

    private func remember(caption: String, level: Int) {
        let piece = item, material = strandMaterial, key = "\(piece.id)-\(level)"
        guard keepsakesReadable, currentKeepsake?.needsPhoto(at: level) == true, pendingPortraits.insert(key).inserted else { return }
        let date = Date(), count = totalCount, flat = blend, shown = patina
        Task {
            let made = await portraitMaker?(piece, material, shown)
            guard pendingPortraits.remove(key) != nil else { return }
            if portraitMaker != nil, made == nil, UIApplication.shared.applicationState != .active { return }
            guard let png = usablePortrait(made) ?? usablePortrait(flatPortrait(of: piece, material, blend: flat)) else {
                storageError = "纪念照生成失败，盘玩进度已保留。"; return
            }
            guard keepsakesReadable, var current = keepsakes[piece.id], current.needsPhoto(at: level) else { return }
            current.photos.append(KeepsakePhoto(date: max(date, current.startedAt), count: count, level: level, caption: caption, png: png))
            current.photos.sort { $0.date < $1.date }
            var updated = keepsakes
            updated[piece.id] = current
            persistKeepsakes(updated)
        }
    }

    private func usablePortrait(_ png: Data?) -> Data? {
        png.flatMap { PanArchive.accepts(photo: $0) && UIImage(data: $0) != nil ? $0 : nil }
    }

    private func flatPortrait(of piece: Item, _ material: BeadMaterial, blend: Double) -> Data? {
        let renderer = ImageRenderer(content: KeepsakePortrait(item: piece, material: material, blend: blend).frame(width: 300, height: 300))
        renderer.scale = 1
        return renderer.uiImage?.pngData()
    }

    func archive(allowUnreadableJournal: Bool = false) throws -> PanArchive {
        guard !restorePending || allowUnreadableJournal else { throw ArchiveError.unreadable }
        guard keepsakesReadable || allowUnreadableJournal else { throw ArchiveError.unreadable }
        refreshDailyCare()
        return PanArchive(
            totals: storedTotals,
            today: ["walnut": walnutTodayCircles, "sandalwood": sandalwoodTodayCircles, "olivePit": olivePitTodayCircles, "bodhi": bodhiTodayCircles, "vajra": vajraTodayCircles, "hulu": huluTodayCircles, "woodenFish": woodenFishTodayHits],
            todayDate: todayDate, careDate: dailyCareDate, careStreak: dailyCareStreak,
            soundVolume: soundVolume, woodenFishTone: woodenFishTone, haptics: hapticsEnabled,
            feedback: showPatinaFeedback, progress: showPatinaProgress, keepsakes: keepsakesReadable && !restorePending ? keepsakes : [:],
            playSeconds: playSecondsArchive(), journal: journal,
            practiceGoal: practiceGoalMalas, strandMaterial: strandMaterialRaw,
            strandCircles: strandCircles.counts, lifted: liftedItems.sorted())
    }

    func restore(_ restore: ArchiveRestore) throws {
        if restore.scope == .progressOnly, restorePending { throw ArchiveError.unreadable }
        try validateImages(restore.archive)
        if let receipts = try? WatchReceipts.local() {
            do { try recoverWatchReceipt(in: receipts) }
            catch { try receipts.preservePendingBeforeRestore() }
        }
        let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let backup = documents.appendingPathComponent(restore.scope.recoveryFilename)
        if restorePending {
            try KeepsakeStore.preserveFile(KeepsakeStore.pendingURL(), as: documents.appendingPathComponent("未完成的恢复.json"))
        } else if restore.scope == .full, !keepsakesReadable {
            try KeepsakeStore.preserveFile(KeepsakeStore.url(), as: documents.appendingPathComponent("原纪念册.json"))
        }
        if !restorePending || !FileManager.default.fileExists(atPath: backup.path) {
            let before = try archive(allowUnreadableJournal: true)
            let backupData = try restore.scope == .progressOnly
                ? ArchiveRestore(before, scope: .progressOnly).encoded()
                : before.encoded()
            try KeepsakeStore.write(backupData, to: backup)
        }
        try KeepsakeStore.write(restore.encoded(), to: KeepsakeStore.pendingURL())
        restorePending = true
        do { try completeRestore(restore) }
        catch {
            if restore.scope == .full { keepsakesReadable = false }
            storageError = "恢复尚未完成，已保留恢复前备份。请重新打开应用，系统会继续本次恢复。"
            throw error
        }
    }

    private func validateImages(_ archive: PanArchive) throws {
        try archive.validate()
        for book in archive.keepsakes.values {
            for photo in book.photos {
                guard let source = CGImageSourceCreateWithData(photo.png as CFData, nil),
                      CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) != nil else { throw ArchiveError.image }
            }
        }
    }

    private func completeRestore(_ restore: ArchiveRestore) throws {
        let archive = restore.archive
        try validateImages(archive)
        if restore.scope == .full {
            try KeepsakeStore.save(archive.keepsakes)
        } else if keepsakesReadable {
            let joined = keepsakes.merging(archive.keepsakes) { $0.joined(with: $1) }
            if joined != keepsakes { try KeepsakeStore.save(joined); keepsakes = joined }
        }
        if !journalReadable, archive.journal != nil {
            try KeepsakeStore.write(journalData, to: KeepsakeStore.unreadableJournalURL())
            journalReadable = true
        }
        haltSound()
        walnutTotalCircles = archive.totals["walnut"]!; sandalwoodTotalCircles = archive.totals["sandalwood"]!
        olivePitTotalCircles = archive.totals["olivePit"]!; bodhiTotalCircles = archive.totals["bodhi"]!
        vajraTotalCircles = archive.totals["vajra"]!; huluTotalCircles = archive.totals["hulu"]!
        woodenFishMerit = archive.totals["woodenFish"]!
        walnutTodayCircles = archive.today["walnut"]!; sandalwoodTodayCircles = archive.today["sandalwood"]!
        olivePitTodayCircles = archive.today["olivePit"]!; bodhiTodayCircles = archive.today["bodhi"]!
        vajraTodayCircles = archive.today["vajra"]!; huluTodayCircles = archive.today["hulu"]!
        woodenFishTodayHits = archive.today["woodenFish"]!
        settleGrowth(strandCircles: archive.strandCircles, lifted: archive.lifted)
        applyPlaySeconds(archive.playSeconds)
        todayDate = archive.todayDate; dailyCareDate = archive.careDate; dailyCareStreak = archive.careStreak
        soundVolume = archive.soundVolume; woodenFishTone = archive.woodenFishTone; hapticsEnabled = archive.haptics
        showPatinaFeedback = archive.feedback; showPatinaProgress = archive.progress
        if let restored = archive.journal { journal = restored; journalData = (try? JSONEncoder().encode(restored)) ?? Data() }
        if let goal = archive.practiceGoal { practiceGoalMalas = goal }
        if let material = archive.strandMaterial { strandMaterialRaw = material }
        if restore.scope == .full {
            keepsakes = archive.keepsakes
            keepsakesReadable = true
            pendingPortraits = []
        }
        guard UserDefaults.standard.synchronize() else { throw ArchiveError.unreadable }
        try FileManager.default.removeItem(at: KeepsakeStore.pendingURL())
        restorePending = false
        circleCounter.reset(); lastPoint = nil; lastAngle = nil; pendingPlaySeconds = [:]; lastActiveMoveAt = nil
        crossedStage = false; pieceChanged = false
        resetTodayIfNeeded()
        resumeSound()
        if restore.scope == .full { ensureKeepsake() }
        else { cloudRestoreDeclined = false }
        objectWillChange.send()
    }

    private var stage: Int { PatinaRules.stage(at: totalCircles) }
    var level: Level { item.patinaLevels(strandMaterial)[stage - 1] }
    var progress: Double { PatinaRules.progress(at: totalCircles) }
    var blend: Double { PatinaRules.blend(at: totalCircles) }

    var patina: Double { patina(of: item) }

    func patina(of item: Item, material: BeadMaterial? = nil) -> Double {
        PatinaRules.patina(at: circles(of: item, material: material ?? strandMaterial), lifted: liftedItems.contains(item.id))
    }

    func patina(of item: Item, atCount count: Int) -> Double {
        PatinaRules.patina(at: Double(count), lifted: liftedItems.contains(item.id))
    }

    func days(with item: Item) -> Int {
        guard let start = keepsakes[item.id]?.startedAt else { return 1 }
        let calendar = Calendar.current
        let passed = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: Date())).day ?? 0
        return max(1, passed + 1)
    }

    var dailyTotalCount: Int { totalTodayCount }
    var todayCount: Int { Int(todayCircles) }
    var totalCount: Int { Int(totalCircles) }
    var activePlaySeconds: Double { item.isWoodenFish ? 0 : storedPlaySeconds(for: item) + (pendingPlaySeconds[item] ?? 0) }
    var formattedActivePlayTime: String {
        let seconds = Int(activePlaySeconds.rounded(.down))
        return seconds < 60 ? "不足 1 分钟" : "\(seconds / 60) 分钟"
    }
    var isWoodenFish: Bool { item.isWoodenFish }
    var woodenFishMeritCount: Int { Int(woodenFishMerit) }
    var woodenFishTodayCount: Int { Int(woodenFishTodayHits) }
    var onboardingText: String {
        if item.isWoodenFish { return "轻点木鱼，一槌一静" }
        if item == .hulu { return "上下轻揉，让葫芦在掌心慢下来" }
        if item.usesVerticalSwipe { return "上下捻动，盘出顺手的节奏" }
        return "围着\(plainName)画圈，盘满第一圈"
    }
    var interactionLabel: String { item.isWoodenFish ? "敲木鱼" : "盘\(plainName)" }
    var interactionActionLabel: String { item.isWoodenFish ? "敲一下" : (item == .hulu ? "揉一下" : "盘一圈") }
    var shouldShowOnboarding: Bool { !isQuiet && !hasSeenCurrentGuide }
    var shouldAnimate: Bool {
        let moving = usesSandalwoodRoll ? sandalwoodRoll.isSettling : abs(currentSpeed) >= 0.5 || cord.isMoving
        return isInteracting || moving || warmth > 0 || autoKnocking || collisionGlow > 0.01 || patinaFlow > 0.01 || woodenFishStrikeElapsed > 0
    }

    var usesSandalwoodRoll: Bool { item == .sandalwood && strandMaterial == .sandalwood }
    var sceneAngle: Double { usesSandalwoodRoll ? sandalwoodRoll.angle : theta }
    var sceneCordStretch: Double { usesSandalwoodRoll ? sandalwoodRoll.bend : cord.stretch }
    var sceneGrip: SandalwoodGrip? { usesSandalwoodRoll ? sandalwoodRoll.grip : nil }
    var sceneGripPressure: Double { usesSandalwoodRoll ? sandalwoodRoll.pressure : 0 }

    private var hasSeenCurrentGuide: Bool {
        get {
            switch item {
            case .walnut: hasSeenWalnutGuide
            case .sandalwood: hasSeenSandalwoodGuide
            case .olivePit: hasSeenOlivePitGuide
            case .bodhi: hasSeenBodhiGuide
            case .vajra: hasSeenVajraGuide
            case .hulu: hasSeenHuluGuide
            case .woodenFish: hasSeenWoodenFishGuide
            }
        }
        set {
            switch item {
            case .walnut: hasSeenWalnutGuide = newValue
            case .sandalwood: hasSeenSandalwoodGuide = newValue
            case .olivePit: hasSeenOlivePitGuide = newValue
            case .bodhi: hasSeenBodhiGuide = newValue
            case .vajra: hasSeenVajraGuide = newValue
            case .hulu: hasSeenHuluGuide = newValue
            case .woodenFish: hasSeenWoodenFishGuide = newValue
            }
        }
    }

    var remainingText: String {
        let levels = item.patinaLevels(strandMaterial)
        guard stage < levels.count else { return "已盘透" }
        let next = levels[stage]
        return "再盘 \(Int(next.threshold - totalCircles).formatted()) \(item.countUnit)，\(next.name)"
    }

    func refreshDailyCare() {
        if resetTodayIfNeeded() { objectWillChange.send() }
    }

    func presentShareUnavailable() {
        storageError = "晒图没能生成，请再试一次。"
    }

    func select(_ next: Item) {
        guard next != item else { return }
        cancelSandalwoodDrag()
        flushActivePlayTime()
        changePiece()
        item = next
        UserDefaults.standard.set(next.id, forKey: "lastItem")
        theta = 0
        speed = 0
        cord.reset()
        sandalwoodRoll = SandalwoodRoll()
        sandalwoodInput.reset()
        warmth = 0
        stopAutoKnock()
        walnuts.reset()
        lastPoint = nil
        lastAngle = nil
        collisionGlow = 0
        patinaFlow = 0
        woodenFishStrikeElapsed = 0
        sound.reset()
        ensureKeepsake()
    }

    private func changePiece() {
        dismissRemark()
        crossedStage = false
        pieceChanged = true
        circleCounter.reset()
    }

    @discardableResult
    func consumeFrame(_ date: Date) -> GameSceneFrame {
        let dt = advance(to: date)
        if usesSandalwoodRoll {
            sound.updateSandalwoodRub(speed: isInteracting ? sandalwoodRoll.velocity : 0, muted: muted, volume: soundVolume, dt: dt)
        } else {
            let spinTheta = item == .walnut ? walnuts.theta : theta
            let spinSpeed = item == .walnut ? walnuts.speed : speed
            sound.hapticsEnabled = hapticsEnabled
            sound.update(item: item, theta: spinTheta, speed: spinSpeed, muted: muted, volume: soundVolume, dt: dt)
        }
        return sceneFrame
    }

    func enterBackground() {
        cancelSandalwoodDrag()
        flushActivePlayTime()
        persistJournal()
        (try? WatchReceipts.local())?.maintain(now: Date())
        publishSnapshot(force: true)
        backUpToCloudIfSafe()
        if soundscapeActive || autoKnocking {
            isInteracting = false
            speed = 0
            sandalwoodRoll.stop()
            if usesSandalwoodRoll { sound.endSandalwoodRub() }
            objectWillChange.send()
        } else {
            haltSound()
        }
    }

    func haltSound() {
        flushActivePlayTime()
        dismissRemark()
        isInteracting = false
        speed = 0
        cord.reset()
        sandalwoodRoll.stop()
        sandalwoodInput.reset(cancelledAt: Date())
        warmth = 0
        stopAutoKnock()
        stopSoundscape()
        walnuts.stop()
        collisionGlow = 0
        patinaFlow = 0
        woodenFishStrikeElapsed = 0
        sound.suspend()
        objectWillChange.send()
    }

    func prewarmSound() {
        guard !muted else { return }
        sound.prewarm()
    }

    func resumeSound() {
        sound.resume()
        prewarmSound()
    }

    @discardableResult
    func advance(to date: Date) -> TimeInterval {
        let wasAnimating = shouldAnimate
        let dt = min(max(date.timeIntervalSince(lastFrame ?? date), 0), 0.05)
        lastFrame = date
        if item == .walnut {
            let collision = walnuts.update(dt: dt)
            if collision.collided {
                collisionGlow = max(collisionGlow, 0.42 + collision.intensity * 0.58)
            }
        } else if usesSandalwoodRoll {
            sandalwoodRoll.advance(dt: dt, holding: isInteracting, idle: date.timeIntervalSince(lastMoveAt))
        } else if !item.isWoodenFish {
            let friction = item == .sandalwood ? 2.8 : (item == .bodhi ? 1.5 : 1.1)
            speed *= exp(-friction * dt)
            if abs(speed) < 0.5 { speed = 0 }
            theta += speed * dt
            if item.hasElasticCord, let snap = cord.update(dt: dt, holding: isInteracting) {
                sound.hapticsEnabled = hapticsEnabled
                sound.cordSnap(item: item, intensity: snap, muted: muted, volume: soundVolume)
            }
        }
        let heat = isInteracting && !item.isWoodenFish ? min(1, abs(currentSpeed) / 540) : 0
        warmth += (heat - warmth) * min(1, dt * (heat > warmth ? 3.5 : 1.2))
        if warmth < 0.005 { warmth = 0 }
        collisionGlow *= exp(-dt / 0.12)
        patinaFlow = max(0, patinaFlow - dt / 0.58)
        if woodenFishStrikeElapsed > 0 {
            woodenFishStrikeElapsed += dt
            if woodenFishStrikeElapsed >= 0.32 { woodenFishStrikeElapsed = 0 }
        }
        if wasAnimating != shouldAnimate { objectWillChange.send() }
        return dt
    }

    func stageTouching(_ on: Bool) {
        guard on != isInteracting else { return }
        if on {
            beginTouch()
        } else {
            flushActivePlayTime()
            isInteracting = false
            settleRemark()
            objectWillChange.send()
        }
    }

    func stageTurned(degrees: Double) {
        guard !restorePending else { return }
        addDegrees(degrees)
        recordActivePlay(at: Date(), movedDegrees: degrees)
    }

    func stagePassed(beads: Int) {
        guard practiceOn, practiceAvailable, !item.isWoodenFish, !restorePending, beads > 0 else { return }
        addBeads(beads)
    }

    private func beginTouch() {
        dismissRemark()
        handTurned = false
        lastActiveMoveAt = nil
        isInteracting = true
        objectWillChange.send()
    }

    func dismissRemark() {
        remarkTask?.cancel()
        if remark != nil { remark = nil }
    }

    private func settleRemark() {
        dismissRemark()
        guard handTurned else { return }
        remarkTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled, let self, let said = self.nextRemark() else { return }
            self.remark = said
            UIAccessibility.post(notification: .announcement, argument: "\(said.line)。\(said.plain)")
            guard !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self.remark = nil
        }
    }

    private func nextRemark() -> Remark? {
        guard showPatinaFeedback, !isQuiet, !isInteracting, !autoKnocking else { return nil }
        let said: Remark
        if crossedStage {
            said = Remark(line: level.name, plain: level.plain)
        } else if pieceChanged || remarkDay != todayKey {
            let sayings = item.voice(strandMaterial).sayings
            said = sayings[remarkTurn % sayings.count]
            remarkTurn = (remarkTurn + 1) % 1000
        } else {
            return nil
        }
        crossedStage = false
        pieceChanged = false
        remarkDay = todayKey
        return said
    }

    func dragChanged(_ value: DragGesture.Value, size: CGSize) {
        guard !restorePending else { return }
        if usesSandalwoodRoll {
            dragSandalwood(value, size: size)
            return
        }
        if !isInteracting { beginTouch() }
        let now = Date()
        let point = value.location
        defer {
            lastPoint = point
            lastMoveAt = now
        }

        guard let previous = lastPoint else {
            lastAngle = angle(of: point, in: size)
            return
        }
        let dt = max(now.timeIntervalSince(lastMoveAt), 1 / 120)
        let delta: Double
        if item.usesVerticalSwipe {
            let span = max(1, Double(min(size.width, size.height) * (item == .hulu ? 0.42 : 0.30)))
            let factor = item == .hulu ? 360.0 : 360.0 / (2 * .pi)
            delta = -Double(point.y - previous.y) / span * factor
        } else {
            guard let next = angle(of: point, in: size), let old = lastAngle else {
                lastAngle = angle(of: point, in: size)
                return
            }
            delta = normalized(next - old)
            lastAngle = next
        }
        let capped = max(-720, min(720, delta / dt))
        let cappedDelta = capped * dt
        if item == .walnut {
            walnuts.drive(angularSpeed: capped, dt: dt)
        } else {
            speed += (capped - speed) * 0.65
            if item.hasElasticCord { cord.pull(degrees: cappedDelta) }
        }
        countPracticeBeads(degrees: cappedDelta)
        addDegrees(cappedDelta)
        recordActivePlay(at: now, movedDegrees: cappedDelta)
    }

    private func dragSandalwood(_ value: DragGesture.Value, size: CGSize) {
        let now = Date()
        let movement: SandalwoodDragInput.Movement
        switch sandalwoodInput.track(start: value.startLocation, point: value.location, eventTime: value.time, handledAt: now) {
        case .ignored:
            return
        case .began:
            lastMoveAt = value.time
            flushActivePlayTime()
            beginTouch()
            sound.endSandalwoodRub()
            sandalwoodRoll.begin(grip: BeadMotion.grip(at: value.startLocation, sceneSize: size))
            sound.hapticsEnabled = hapticsEnabled
            sound.prepareSandalwoodTouch()
            return
        case .moved(let tracked):
            lastMoveAt = value.time
            movement = tracked
        }

        let displayDegrees = BeadMotion.turningDegrees(forVerticalTravel: movement.travel, sceneHeight: size.height, grip: sandalwoodRoll.grip)
        let displaySpeed = max(-720, min(720, displayDegrees / movement.displayInterval))
        if let contact = sandalwoodRoll.drag(degrees: displaySpeed * movement.displayInterval, dt: movement.displayInterval) {
            sound.hapticsEnabled = hapticsEnabled
            sound.sandalwoodTouch(intensity: contact, muted: muted, volume: soundVolume)
            if !hasSeenCurrentGuide {
                hasSeenCurrentGuide = true
                objectWillChange.send()
            }
        }
        let countedDegrees = movement.countedDegrees(in: size)
        countPracticeBeads(degrees: countedDegrees)
        addDegrees(countedDegrees)
        recordActivePlay(at: now, movedDegrees: countedDegrees)
    }

    func dragEnded(at date: Date, cancelled: Bool = false) {
        guard isInteracting else { return }
        if !cancelled, usesSandalwoodRoll, date < lastMoveAt { return }
        flushActivePlayTime()
        lastActiveMoveAt = nil
        lastPoint = nil
        lastAngle = nil
        sandalwoodInput.reset(cancelledAt: cancelled ? date : nil)
        if usesSandalwoodRoll {
            sound.endSandalwoodRub()
            if cancelled { sandalwoodRoll.stop() }
            else { sandalwoodRoll.release(idle: date.timeIntervalSince(lastMoveAt)) }
        }
        isInteracting = false
        if !cancelled { settleRemark() }
        objectWillChange.send()
    }

    func cancelSandalwoodDrag() {
        guard usesSandalwoodRoll, isInteracting else { return }
        dragEnded(at: Date(), cancelled: true)
    }

    func sandalwoodGestureDidReset() {
        guard usesSandalwoodRoll, isInteracting else { return }
        let revision = sandalwoodInput.revision
        DispatchQueue.main.async { [weak self] in
            guard self?.sandalwoodInput.revision == revision else { return }
            self?.cancelSandalwoodDrag()
        }
    }
    func performPrimaryAction() {
        if item.isWoodenFish {
            hitWoodenFish()
        } else {
            countPracticeBeads(degrees: 360)
            addDegrees(360)
            settleRemark()
        }
    }

    func toggleAutoKnock() {
        guard item.isWoodenFish, !restorePending else { return }
        if autoKnocking { stopAutoKnock(); return }
        stopSoundscape()
        autoKnocking = true
        autoKnockElapsed = 0
        armAutoKnockDeadline()
        nextAutoKnockAt = 0
        autoKnockTimer?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.autoKnockTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoKnockTimer = timer
        autoKnockTick()
        LiveSession.start(title: "自动敲木鱼", subtitle: autoKnockSubtitle, endDate: autoKnockEndDate, merit: woodenFishTodayCount)
    }

    private var autoKnockSubtitle: String { "节奏\((AutoKnockPace(rawValue: autoKnockPace) ?? .steady).title)" }
    private var autoKnockEndDate: Date? { autoKnockSecondsLeft.map { Date().addingTimeInterval(Double($0)) } }

    private func autoKnockTick() {
        let now = ProcessInfo.processInfo.systemUptime
        if let deadline = autoKnockDeadline {
            let left = Int((deadline - Date().timeIntervalSinceReferenceDate).rounded(.up))
            if left <= 0 { stopAutoKnock(); return }
            if left != autoKnockSecondsLeft { autoKnockSecondsLeft = left }
        }
        guard now >= nextAutoKnockAt else { return }
        nextAutoKnockAt = now + (AutoKnockPace(rawValue: autoKnockPace) ?? .steady).interval
        knock(byHand: false)
        LiveSession.update(endDate: autoKnockEndDate, merit: woodenFishTodayCount, subtitle: autoKnockSubtitle)
    }

    private func armAutoKnockDeadline() {
        let minutes = AutoKnockTimer(rawValue: autoKnockMinutes)?.rawValue ?? 0
        autoKnockDeadline = minutes > 0 ? Date().timeIntervalSinceReferenceDate + Double(minutes * 60) : nil
        autoKnockSecondsLeft = minutes > 0 ? minutes * 60 : nil
        if autoKnocking { LiveSession.update(endDate: autoKnockEndDate, merit: woodenFishTodayCount, subtitle: autoKnockSubtitle, force: true) }
    }

    private func stopAutoKnock() {
        let wasRunning = autoKnocking
        autoKnockTimer?.invalidate()
        autoKnockTimer = nil
        autoKnocking = false
        autoKnockDeadline = nil
        autoKnockSecondsLeft = nil
        if wasRunning && !soundscapeActive { LiveSession.end() }
    }

    func hitWoodenFish() { knock(byHand: true) }

    private func knock(byHand: Bool) {
        guard !restorePending else { return }
        guard item.isWoodenFish else { return }
        let now = Date()
        if let last = lastKnockAt, now.timeIntervalSince(last) < 0.095 { return }
        ensureKeepsake()
        resetTodayIfNeeded()
        let before = stage
        addMerit(1, timed: byHand, at: now)
        if stage > before { crossedStage = true }
        hasSeenCurrentGuide = true
        lastFrame = nil
        woodenFishStrikeElapsed = 0.001
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in self?.playKnockSound() }
        if practiceOn { addBeads(1) }
        if byHand {
            handTurned = true
            settleRemark()
        }
        objectWillChange.send()
    }

    private func playKnockSound() {
        sound.hapticsEnabled = hapticsEnabled
        sound.woodenFishHit(tone: WoodenFishTone(rawValue: woodenFishTone) ?? .clear, muted: muted, volume: soundVolume)
    }

    private func addMerit(_ count: Int, timed: Bool, at now: Date) {
        woodenFishMerit += Double(count)
        woodenFishTodayHits += Double(count)
        let gap = lastKnockAt.map { min(3, now.timeIntervalSince($0)) } ?? 1
        lastKnockAt = now
        recordJournal {
            $0.merit += Double(count)
            if timed { $0.seconds += gap }
        }
    }

    private func recordActivePlay(at now: Date, movedDegrees: Double) {
        guard !item.isWoodenFish, movedDegrees.isFinite, abs(movedDegrees) >= 0.08 else { return }
        let interval = activePlayInterval(since: lastActiveMoveAt, at: now, degrees: movedDegrees)
        pendingPlaySeconds[item, default: 0] += interval
        recordJournal { $0.seconds += interval }
        lastActiveMoveAt = now
        if now.timeIntervalSince(lastPlaySaveAt) >= 2 { flushActivePlayTime() }
    }

    private func flushActivePlayTime() {
        guard !pendingPlaySeconds.isEmpty else { return }
        for (playedItem, seconds) in pendingPlaySeconds where seconds.isFinite && seconds > 0 {
            setStoredPlaySeconds(storedPlaySeconds(for: playedItem) + seconds, for: playedItem)
        }
        pendingPlaySeconds = [:]
        lastPlaySaveAt = Date()
        persistJournal()
    }

    private func playSecondsArchive() -> [String: Double] {
        flushActivePlayTime()
        return Item.allCases.filter { !$0.isWoodenFish }.reduce(into: [:]) { result, playedItem in
            result[playedItem.id] = storedPlaySeconds(for: playedItem)
        }
    }

    private func applyPlaySeconds(_ seconds: [String: Double]) {
        for playedItem in Item.allCases where !playedItem.isWoodenFish {
            setStoredPlaySeconds(seconds[playedItem.id] ?? 0, for: playedItem)
        }
    }

    private func storedPlaySeconds(for playedItem: Item) -> Double {
        switch playedItem {
        case .walnut: walnutActivePlaySecondsStored
        case .sandalwood: sandalwoodActivePlaySecondsStored
        case .olivePit: olivePitActivePlaySecondsStored
        case .bodhi: bodhiActivePlaySecondsStored
        case .vajra: vajraActivePlaySecondsStored
        case .hulu: huluActivePlaySecondsStored
        case .woodenFish: 0
        }
    }

    private func setStoredPlaySeconds(_ seconds: Double, for playedItem: Item) {
        let validSeconds = max(0, min(seconds.isFinite ? seconds : 0, 1_000_000_000))
        switch playedItem {
        case .walnut: walnutActivePlaySecondsStored = validSeconds
        case .sandalwood: sandalwoodActivePlaySecondsStored = validSeconds
        case .olivePit: olivePitActivePlaySecondsStored = validSeconds
        case .bodhi: bodhiActivePlaySecondsStored = validSeconds
        case .vajra: vajraActivePlaySecondsStored = validSeconds
        case .hulu: huluActivePlaySecondsStored = validSeconds
        case .woodenFish: break
        }
    }

    private func storedTotal(of piece: Item) -> Double {
        switch piece {
        case .walnut: walnutTotalCircles
        case .sandalwood: sandalwoodTotalCircles
        case .olivePit: olivePitTotalCircles
        case .bodhi: bodhiTotalCircles
        case .vajra: vajraTotalCircles
        case .hulu: huluTotalCircles
        case .woodenFish: woodenFishMerit
        }
    }

    private func circles(of piece: Item, material: BeadMaterial) -> Double {
        piece == .sandalwood ? strandCircles[material] : storedTotal(of: piece)
    }

    private var totalCircles: Double { circles(of: item, material: strandMaterial) }

    private func addCircles(_ count: Double) {
        switch item {
        case .walnut: walnutTotalCircles += count
        case .sandalwood:
            sandalwoodTotalCircles += count
            strandCircles.add(count, to: strandMaterial)
            UserDefaults.standard.set(strandCircles.counts, forKey: "strandCircles")
        case .olivePit: olivePitTotalCircles += count
        case .bodhi: bodhiTotalCircles += count
        case .vajra: vajraTotalCircles += count
        case .hulu: huluTotalCircles += count
        case .woodenFish: break
        }
    }

    private var todayCircles: Double {
        get {
            switch item {
            case .walnut: walnutTodayCircles
            case .sandalwood: sandalwoodTodayCircles
            case .olivePit: olivePitTodayCircles
            case .bodhi: bodhiTodayCircles
            case .vajra: vajraTodayCircles
            case .hulu: huluTodayCircles
            case .woodenFish: woodenFishTodayHits
            }
        }
        set {
            switch item {
            case .walnut: walnutTodayCircles = newValue
            case .sandalwood: sandalwoodTodayCircles = newValue
            case .olivePit: olivePitTodayCircles = newValue
            case .bodhi: bodhiTodayCircles = newValue
            case .vajra: vajraTodayCircles = newValue
            case .hulu: huluTodayCircles = newValue
            case .woodenFish: woodenFishTodayHits = newValue
            }
        }
    }

    private var totalTodayCount: Int {
        Int(walnutTodayCircles + sandalwoodTodayCircles + olivePitTodayCircles + bodhiTodayCircles + vajraTodayCircles + huluTodayCircles)
    }

    private var currentSpeed: Double {
        if item == .walnut { return walnuts.speed }
        return usesSandalwoodRoll ? sandalwoodRoll.velocity : speed
    }

    private func addDegrees(_ degrees: Double) {
        guard !restorePending, !item.isWoodenFish else { return }
        guard degrees.isFinite, abs(degrees) > 0 else { return }
        handTurned = true
        let dayChanged = resetTodayIfNeeded()
        let before = stage
        let circles = circleCounter.add(degrees)
        guard circles > 0 else {
            if dayChanged { objectWillChange.send() }
            return
        }
        ensureKeepsake()
        addCircles(Double(circles))
        todayCircles += Double(circles)
        recordJournal { $0.circles += Double(circles) }
        hasSeenCurrentGuide = true
        patinaFlow = 1
        updateDailyCare()
        if stage > before {
            crossedStage = true
            remember(caption: level.name, level: level.value)
        }
        objectWillChange.send()
    }

    private func updateDailyCare() {
        guard totalTodayCount >= dailyCareGoal, dailyCareDate != todayDate else { return }
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()).map { Self.dayKey($0) }
        dailyCareStreak = dailyCareDate == yesterday ? dailyCareStreak + 1 : 1
        dailyCareDate = todayDate
    }

    @discardableResult
    private func resetTodayIfNeeded() -> Bool {
        let key = Self.dayKey(Date())
        guard todayDate != key else { return false }
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()).map { Self.dayKey($0) }
        if dailyCareDate != yesterday { dailyCareStreak = 0 }
        todayDate = key
        walnutTodayCircles = 0
        sandalwoodTodayCircles = 0
        olivePitTodayCircles = 0
        bodhiTodayCircles = 0
        vajraTodayCircles = 0
        huluTodayCircles = 0
        woodenFishTodayHits = 0
        return true
    }

    private func angle(of point: CGPoint, in size: CGSize) -> Double? {
        let dx = point.x - size.width / 2
        let dy = point.y - size.height * 0.55
        guard hypot(dx, dy) > 30 else { return nil }
        return atan2(dy, dx) * 180 / .pi
    }

    private func normalized(_ value: Double) -> Double {
        var degrees = value.truncatingRemainder(dividingBy: 360)
        if degrees > 180 { degrees -= 360 }
        if degrees <= -180 { degrees += 360 }
        return degrees
    }

    private static func dayKey(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"
    }
}

extension GameState {
    var todayKey: String { DayKey.string(Date()) }
    var todayRecord: DayRecord { journal[todayKey] }

    fileprivate func finishLaunch() {
        do {
            let receipts = try WatchReceipts.local()
            try recoverWatchReceipt(in: receipts)
            receipts.maintain(now: Date())
        }
        catch { if storageError == nil { storageError = "上次手表同步尚未完成，原同步记录已保留。" } }
        NotificationCenter.default.addObserver(forName: StopPanchuanSessionIntent.notification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stopSoundscape()
                self?.stopAutoKnockFromOutside()
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notification in
            guard notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated {
                self?.stopSoundscape()
                self?.stopAutoKnockFromOutside()
            }
        }
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main) { [weak self] notification in
            let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            MainActor.assumeIsolated {
                if reason == NSUbiquitousKeyValueStoreQuotaViolationChange { self?.reportCloudBackupQuota() }
                else { self?.offerCloudRestoreIfFresh() }
            }
        }
        watchSync.onDelta = { [weak self] batch in self?.applyWatchDelta(batch) }
        watchSync.onActivated = { [weak self] in self?.publishSnapshot(force: true) }
        LiveSession.endAll()
        watchSync.activate()
        offerCloudRestoreIfFresh()
        publishSnapshot(force: true)
    }

    private func stopAutoKnockFromOutside() { if autoKnocking { toggleAutoKnock() } }

    func recordJournal(_ change: (inout DayRecord) -> Void) {
        journal.update(todayKey, change)
        journalDirty = true
        if Date().timeIntervalSince(lastJournalSave) > 2 { persistJournal() }
    }

    func persistJournal() {
        guard journalReadable, journalDirty, let data = try? JSONEncoder().encode(journal) else { return }
        journalData = data
        journalDirty = false
        lastJournalSave = Date()
        publishSnapshot()
    }

    func publishSnapshot(force: Bool = false) {
        let today = todayRecord
        let calendar = Calendar.current
        let week = (0..<7).reversed().map { offset -> Double in
            let day = calendar.date(byAdding: .day, value: -offset, to: Date()) ?? Date()
            return (journal[DayKey.string(day)].seconds / 60).rounded(.down)
        }
        let greeting = Seasons.greeting()
        let snapshot = SharedSnapshot(day: todayKey, todaySeconds: today.seconds, todayCircles: today.circles,
                                      todayMerit: today.merit, todayBeads: today.beads,
                                      practiceGoalBeads: practiceOn ? Double(Practice.beadsPerMala) : 0,
                                      streak: 0, week: week, greetingTitle: greeting.title,
                                      greetingNote: greeting.note, totalMerit: woodenFishMerit)
        snapshot.save()
        watchSync.send(snapshot)
        if force || Date().timeIntervalSince(lastWidgetReload) > 300 {
            lastWidgetReload = Date()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    var practiceAvailable: Bool { item != .walnut && item != .hulu }
    var todayBeads: Int { Int(todayRecord.beads) }
    var todayMalas: Int { todayBeads / Practice.beadsPerMala }
    private var practiceGoalBeads: Int { max(1, practiceGoalMalas) * Practice.beadsPerMala }
    var malaPosition: Int { todayBeads % Practice.beadsPerMala }
    var malaRound: Int { todayMalas + 1 }

    func togglePractice() {
        practiceOn.toggle()
        beadRemainder = 0
        publishSnapshot(force: true)
        objectWillChange.send()
    }

    fileprivate func countPracticeBeads(degrees: Double) {
        guard practiceOn, practiceAvailable, !item.isWoodenFish, !restorePending, degrees.isFinite else { return }
        beadRemainder += abs(degrees)
        let period = item.soundPeriod
        var beads = 0
        while beadRemainder >= period { beadRemainder -= period; beads += 1 }
        if beads > 0 { addBeads(beads) }
    }

    fileprivate func addBeads(_ count: Int, day: String? = nil) {
        let key = day ?? todayKey
        let before = journal[key]
        journal.update(key) { $0.beads += Double(count) }
        journalDirty = true
        guard key == todayKey else { persistJournal(); return }
        let beforeMalas = Int(before.beads) / Practice.beadsPerMala
        if todayMalas > beforeMalas {
            malaPulse += 1
            sound.hapticsEnabled = hapticsEnabled
            sound.malaBell(muted: muted, volume: soundVolume)
        }
        markPracticeDoneIfReached()
        objectWillChange.send()
    }

    @discardableResult
    fileprivate func markPracticeDoneIfReached() -> Bool {
        guard !todayRecord.practiceDone, todayBeads >= practiceGoalBeads else { return false }
        journal.update(todayKey) { $0.practiceDone = true }
        journalDirty = true
        persistJournal()
        return true
    }

    var strandMaterial: BeadMaterial { BeadMaterial(rawValue: strandMaterialRaw) ?? .sandalwood }

    func unlockProgress(_ material: BeadMaterial) -> Double { 1 }

    func selectMaterial(_ material: BeadMaterial) {
        guard strandMaterial != material else { return }
        if item == .sandalwood {
            changePiece()
            theta = sceneAngle
            sandalwoodRoll = SandalwoodRoll(angle: theta)
            sandalwoodInput.reset()
            speed = 0
            cord.reset()
            isInteracting = false
            lastPoint = nil
            sound.reset()
        }
        strandMaterialRaw = material.rawValue
        objectWillChange.send()
    }

    var soundscapeScene: SoundscapeScene { SoundscapeScene(rawValue: soundscapeSceneRaw) ?? .rain }
    private var soundscapeSubtitle: String { soundscapeScene.title + (soundscapeFish ? " · 伴木鱼" : "") }
    private var soundscapeEndDate: Date? { soundscapeSecondsLeft.map { Date().addingTimeInterval(Double($0)) } }

    func startSoundscape() {
        stopSoundscape()
        if autoKnocking { toggleAutoKnock() }
        ambient.onFailure = { [weak self] in self?.stopSoundscape() }
        ambient.start(soundscapeScene, volume: Float(soundVolume))
        soundscapeActive = true
        let now = ProcessInfo.processInfo.systemUptime
        armSoundscapeDeadline()
        nextAmbientKnockAt = now + 2
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.soundscapeTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        soundscapeTimer = timer
        LiveSession.start(title: "睡前声景", subtitle: soundscapeSubtitle, endDate: soundscapeEndDate, merit: 0)
    }

    private func armSoundscapeDeadline() {
        soundscapeDeadline = soundscapeMinutes > 0 ? Date().timeIntervalSinceReferenceDate + Double(soundscapeMinutes * 60) : nil
        soundscapeSecondsLeft = soundscapeMinutes > 0 ? soundscapeMinutes * 60 : nil
        LiveSession.update(endDate: soundscapeEndDate, merit: 0, subtitle: soundscapeSubtitle, force: true)
    }

    func stopSoundscape() {
        guard soundscapeActive else { return }
        soundscapeTimer?.invalidate()
        soundscapeTimer = nil
        ambient.stop()
        soundscapeActive = false
        soundscapeDeadline = nil
        soundscapeSecondsLeft = nil
        persistJournal()
        if !autoKnocking { LiveSession.end() }
    }

    private func soundscapeTick() {
        let now = ProcessInfo.processInfo.systemUptime
        var fade = 1.0
        if let deadline = soundscapeDeadline {
            let left = deadline - Date().timeIntervalSinceReferenceDate
            if left <= 0 { stopSoundscape(); return }
            soundscapeSecondsLeft = Int(left.rounded(.up))
            fade = min(1, left / 60)
        }
        ambient.setVolume(Float(soundVolume * fade))
        if soundscapeFish, now >= nextAmbientKnockAt {
            nextAmbientKnockAt = now + 4.5
            sound.hapticsEnabled = false
            sound.woodenFishHit(tone: .deep, muted: false, volume: soundVolume * 0.55 * fade)
            LiveSession.update(endDate: soundscapeEndDate, merit: 0, subtitle: soundscapeSubtitle)
        }
    }

    fileprivate func applyWatchDelta(_ batch: WatchTransferQueue.Batch) {
        let now = Date()
        let day = batch.day
        guard !batch.isExpired(at: now), let uuid = UUID(uuidString: batch.id),
              let receipts = try? WatchReceipts.local() else { return }
        let merit = min(100_000, batch.merit)
        let beads = min(100_000, batch.beads)
        resetTodayIfNeeded()

        var canStage = true
        do { try recoverWatchReceipt(in: receipts) }
        catch {
            storageError = "上次手表同步尚未完成，原同步记录已保留。"
            if let pending = try? receipts.pending(), pending.id == uuid, pending.day == day { return }
            canStage = false
        }
        if (try? receipts.contains(uuid, day: day, now: now)) == true { return }

        let isToday = day == todayKey
        var projected = journal
        projected.update(day) { record in
            record.merit += Double(merit)
            record.seconds += Double(merit)
            record.beads += Double(beads)
            if isToday, beads > 0, record.beads >= Double(practiceGoalBeads) { record.practiceDone = true }
        }
        let receipt = WatchReceipts.Pending(
            id: uuid, day: day, totalMerit: woodenFishMerit + Double(merit),
            todayHits: isToday ? woodenFishTodayHits + Double(merit) : nil, dayRecord: projected[day]
        )
        var staged = false
        if canStage {
            do { try receipts.stage(receipt); staged = true }
            catch { staged = false }
        }
        if !staged {
            receipts.rememberFallback(uuid, day: day, now: now)
        }
        if merit > 0 {
            woodenFishMerit = receipt.totalMerit
            if let hits = receipt.todayHits { woodenFishTodayHits = hits }
            journal.update(day) { $0.merit += Double(merit); $0.seconds += Double(merit) }
            journalDirty = true
        }
        if beads > 0 { addBeads(beads, day: day) }
        persistJournal()
        if staged {
            do { try finishWatchReceipt(receipt, in: receipts) }
            catch { storageError = "手表同步尚未完成，已保留待入账记录。" }
        }
        publishSnapshot(force: true)
        objectWillChange.send()
    }

    private func recoverWatchReceipt(in store: WatchReceipts) throws {
        guard let receipt = try store.pending() else { return }
        woodenFishMerit = max(woodenFishMerit, receipt.totalMerit)
        if receipt.day == todayKey, let hits = receipt.todayHits { woodenFishTodayHits = max(woodenFishTodayHits, hits) }
        journal.update(receipt.day) { $0 = receipt.merging(into: $0) }
        journalDirty = true
        persistJournal()
        try finishWatchReceipt(receipt, in: store)
    }

    private func finishWatchReceipt(_ receipt: WatchReceipts.Pending, in store: WatchReceipts) throws {
        guard !journalDirty, UserDefaults.standard.synchronize() else { throw ArchiveError.unreadable }
        try store.finish(receipt)
    }

    fileprivate func offerCloudRestoreIfFresh() {
        guard !cloudRestoreDeclined, cloudRestoreOffers.isEmpty, !restorePending,
              localProgress == 0, journal.days.isEmpty else { return }
        cloudRestoreOffers = availableCloudBackups()
    }

    func availableCloudBackups() -> [CloudBackup.Entry] { cloudBackup.entries() }

    func removeCloudBackup(_ entry: CloudBackup.Entry) -> CloudBackup.RemovalResult {
        let result = cloudBackup.remove(entry)
        if result == .removed { cloudBackupNeedsSpace = false }
        return result
    }

    private func reportCloudBackupQuota() {
        guard !cloudBackupNeedsSpace else { return }
        cloudBackupNeedsSpace = true
        if storageError == nil { storageError = "iCloud 备份空间已满。可从右上角“更多 → 存档与恢复”管理旧备份。" }
    }

    func restoreCloudBackup(_ archive: PanArchive) throws {
        cloudRestoreOffers = []
        try restore(ArchiveRestore(archive, scope: .progressOnly))
    }

    fileprivate func backUpToCloudIfSafe() {
        guard cloudRestoreOffers.isEmpty, !restorePending, !journal.days.isEmpty || localProgress > 0,
              let archive = try? archive() else { return }
        switch cloudBackup.save(archive) {
        case .saved: cloudBackupNeedsSpace = false
        case .full: reportCloudBackupQuota()
        case .skipped: break
        }
    }

    private var localProgress: Double {
        walnutTotalCircles + sandalwoodTotalCircles + olivePitTotalCircles + bodhiTotalCircles + vajraTotalCircles + huluTotalCircles + woodenFishMerit
    }

    func declineCloudRestore() {
        cloudRestoreOffers = []
        cloudRestoreDeclined = true
    }
}
#endif
