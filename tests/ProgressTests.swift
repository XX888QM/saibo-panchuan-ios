import Foundation

@main
enum ProgressTests {
    static func main() throws {
        try oldArchivesStillOpen()
        startingColorNeverGetsPaler()
        strandsGrowOnTheirOwn()
        try archivesSurviveRoundTrips()
        wordsAreCompleteAndPlain()
        beadCountsComeFromOnePlace()
        try unreadableJournalIsKept()
        samePhotoIsNotTakenTwice()
        print("ProgressTests passed: old archives, starting color, strands, round trips, wording, bead counts, journal rescue")
    }

    private static let release105 = Data("""
    {"version":1,"exportedAt":786000000,"totals":{"walnut":900,"sandalwood":300,"olivePit":239,"bodhi":240,"vajra":0,"hulu":12,"woodenFish":5000},
     "today":{"walnut":10,"sandalwood":0,"olivePit":0,"bodhi":0,"vajra":0,"hulu":0,"woodenFish":0},"todayDate":"2025-11-28","careDate":"2025-11-28","careStreak":4,
     "soundVolume":0.7,"woodenFishTone":"clear","haptics":true,"feedback":false,"progress":true,"keepsakes":{},"playSeconds":{"walnut":60},
     "journal":{"days":{"2025-11-28":{"seconds":60,"circles":10,"merit":0,"beads":108,"practiceDone":true}}},"practiceGoal":3,"strandMaterial":"amber"}
    """.utf8)

    private struct Release105: Decodable {
        let version: Int, totals: [String: Double], today: [String: Double], todayDate: String, careDate: String, careStreak: Int
        let soundVolume: Double, woodenFishTone: String, haptics: Bool, feedback: Bool, progress: Bool
        let keepsakes: [String: Keepsake], playSeconds: [String: Double]?, journal: PlayJournal?, practiceGoal: Int?, strandMaterial: String?
    }

    private static func oldArchivesStillOpen() throws {
        let old = try PanArchive.decode(release105)
        assert(old.strandCircles == nil && old.lifted == nil && !old.feedback && old.progress && old.careStreak == 4 && old.practiceGoal == 3)
        let strands = StrandCircles(old.strandCircles, total: old.totals["sandalwood"]!)
        assert(BeadMaterial.allCases.allSatisfy { strands[$0] == 300 }, "旧存档四种珠子都从紫檀总圈数起步")
        assert(PatinaRules.lifted(old.lifted, totals: old.totals) == ["walnut", "sandalwood", "bodhi", "woodenFish"], "按存档里的圈数重新判断")

        var new = old
        new.strandCircles = strands.counts
        new.lifted = ["walnut"]
        let reopened = try JSONDecoder().decode(Release105.self, from: new.encoded())
        assert(reopened.totals == old.totals && !reopened.feedback && reopened.progress && reopened.careStreak == 4)
        assert(reopened.strandMaterial == "amber" && reopened.journal == old.journal && reopened.practiceGoal == 3)
    }

    private static func startingColorNeverGetsPaler() {
        assert(PatinaRules.lifted(nil, totals: ["walnut": 0, "hulu": 0]).isEmpty, "新装的都不抬")
        assert(PatinaRules.lifted(nil, totals: ["walnut": 239, "hulu": 240]) == ["hulu"])
        assert(PatinaRules.lifted([], totals: ["walnut": 9000]).isEmpty, "判断过一次就不再变")
        assert(PatinaRules.lifted(["hulu"], totals: ["hulu": 0]) == ["hulu"])
        assert(PatinaRules.blend(at: 0) == 0 && PatinaRules.blend(at: 68000) == 1 && PatinaRules.blend(at: 900_000) == 1)
        assert(abs(PatinaRules.blend(at: 240) - 2.0 / 9) < 1e-12 && abs(PatinaRules.blend(at: 160) - 1.5 / 9) < 1e-12)
        assert(PatinaRules.stage(at: 79) == 1 && PatinaRules.stage(at: 80) == 2 && PatinaRules.stage(at: 68000) == 10)
        var previous = -1.0
        for count in stride(from: 0.0, through: 70000, by: 7) {
            let blend = PatinaRules.blend(at: count), lifted = PatinaRules.patina(at: count, lifted: true)
            assert(PatinaRules.patina(at: count, lifted: false) == blend)
            assert(abs(lifted - (0.42 + 0.58 * blend)) < 1e-12 && lifted >= blend && lifted <= 1 && blend >= previous)
            previous = blend
        }
    }

    private static func strandsGrowOnTheirOwn() {
        var total = 500.0
        var strands = StrandCircles(nil, total: total)
        for (material, count) in [(BeadMaterial.amber, 30.0), (.turquoise, 7), (.amber, 5)] {
            strands.add(count, to: material)
            total += count
        }
        assert(strands[.sandalwood] == 500 && strands[.amber] == 535 && strands[.agarwood] == 500 && strands[.turquoise] == 507)
        assert(BeadMaterial.allCases.reduce(0) { $0 + strands[$1] - 500 } == total - 500, "分到各串的圈数加起来等于总数")
        assert(StrandCircles(strands.counts, total: total) == strands, "存过以后不再按总数重算")
        let partial = StrandCircles(["amber": 3], total: 90)
        assert(partial[.amber] == 3 && partial[.agarwood] == 90)
    }

    private static func archivesSurviveRoundTrips() throws {
        var archive = try PanArchive.decode(release105)
        var strands = StrandCircles(nil, total: 300)
        strands.add(12, to: .amber)
        archive.totals["sandalwood"] = 312
        archive.strandCircles = strands.counts
        archive.lifted = ["bodhi", "walnut"]
        let first = try PanArchive.decode(archive.encoded())
        let second = try PanArchive.decode(first.encoded())
        for copy in [first, second] {
            assert(copy.totals == archive.totals && copy.today == archive.today && copy.playSeconds == archive.playSeconds)
            assert(copy.strandCircles == archive.strandCircles && copy.lifted == archive.lifted && copy.journal == archive.journal)
            assert(copy.feedback == archive.feedback && copy.progress == archive.progress && copy.careStreak == archive.careStreak)
            assert(copy.practiceGoal == archive.practiceGoal && copy.strandMaterial == archive.strandMaterial)
        }
        for scope in [ArchiveRestore.Scope.full, .progressOnly] {
            let restore = try ArchiveRestore.decode(ArchiveRestore(archive, scope: scope).encoded(), resuming: true)
            assert(restore.scope == scope && restore.archive.strandCircles == archive.strandCircles && restore.archive.lifted == archive.lifted)
        }
        for spoil in [{ $0.strandCircles?["amber"] = -1 }, { $0.strandCircles?["gold"] = 1 }, { $0.strandCircles?["amber"] = .nan },
                      { $0.lifted = ["unknown"] }, { $0.practiceGoal = 22 }] as [(inout PanArchive) -> Void] {
            var bad = archive
            spoil(&bad)
            assert((try? bad.encoded()) == nil, "坏值要被拒绝")
        }
    }

    private static func wordsAreCompleteAndPlain() {
        let banned = ["关卡", "抽奖", "金币", "战斗", "解锁", "升级", "阶", "满级", "功德", "佛", "功课", "圆满", "连续", "精选", "良品", "典藏",
                      "精配对", "品级", "包浆突破", "收费", "价格", "鉴定", "真假", "更新", "雕工", "核雕"]
        var texts = BeadMaterial.allCases.flatMap { [$0.title, $0.note] } + Seasons.terms.flatMap { [$0.name, $0.note] }
        for item in Item.allCases {
            let profile = item.collectionProfile
            assert((3...5).contains(profile.terms.count), "\(item.title) 行话要有 3 到 5 条")
            assert(profile.practice.hasPrefix(item.isWoodenFish ? "一种常见敲法：" : "一种常见盘法："))
            texts += [item.title, item.countUnit, profile.category, profile.careNote, profile.practice, profile.colorJourney]
            texts += profile.traits.flatMap { [$0.label, $0.value] } + profile.terms.flatMap { [$0.word, $0.plain] }
            for material in item == .sandalwood ? BeadMaterial.allCases : [.sandalwood] {
                let voice = item.voice(material), levels = item.patinaLevels(material)
                assert(voice.stages.count == 10 && Set(voice.stages.map(\.line)).count == 10, "\(item.title) 十段名字要齐、不重样")
                assert(voice.sayings.count >= 3 && Set(voice.sayings.map(\.line)).count == voice.sayings.count)
                assert(levels.map(\.value) == Array(1...10) && levels.map(\.threshold) == PatinaRules.thresholds)
                assert(levels.map(\.name) == voice.stages.map(\.line) && levels.map(\.plain) == voice.stages.map(\.plain))
                for remark in voice.stages + voice.sayings {
                    assert((1...12).contains(remark.line.count) && (6...30).contains(remark.plain.count) && remark.line != remark.plain, remark.line)
                    texts += [remark.line, remark.plain]
                }
            }
        }
        for material in BeadMaterial.allCases {
            assert((3...5).contains(material.terms.count))
            texts += material.terms.flatMap { [$0.word, $0.plain] }
        }
        for text in texts {
            assert(!text.isEmpty && !banned.contains { text.contains($0) }, "不该出现的字眼：\(text)")
        }
        func first(_ word: String, in item: Item) -> Int {
            item.voice(.sandalwood).stages.firstIndex { ($0.line + $0.plain).contains(word) } ?? 99
        }
        assert(first("包浆", in: .walnut) < first("挂瓷", in: .walnut) && first("挂瓷", in: .walnut) < 10, "核桃先包浆后挂瓷")
        assert(first("挂瓷", in: .bodhi) < first("包浆", in: .bodhi) && first("包浆", in: .bodhi) < 10, "星月先挂瓷后包浆")
        assert(first("刷", in: .vajra) < first("用手盘", in: .vajra) && first("用手盘", in: .vajra) < 10, "金刚先刷后盘")
        assert(first("亮光", in: .hulu) < first("泛红", in: .hulu) && first("泛红", in: .hulu) < 10, "葫芦先亮后红")
        assert(first("沉色", in: .sandalwood) < 10 && first("牛毛", in: .sandalwood) < 10, "紫檀说沉色和木纹")
        assert(Item.olivePit.voice(.amber).stages == Item.olivePit.voice(.sandalwood).stages)
    }

    private static func beadCountsComeFromOnePlace() {
        let expected: [Item: Int] = [.sandalwood: 12, .olivePit: 10, .bodhi: 16, .vajra: 17]
        for item in Item.allCases {
            assert(item.beadCount == expected[item])
            assert((item.beadCount != nil) == item.hasElasticCord)
            if let count = item.beadCount { assert(abs(item.soundPeriod * Double(count) - 360) < 1e-9) }
        }
        assert(Item.sandalwood.beadCount == BeadMotion.count && Item.sandalwood.soundPeriod == BeadMotion.degreesPerBead)
        assert(Item.walnut.soundPeriod == 180 && Item.hulu.soundPeriod == 360)
        assert(Set(Item.allCases.map(\.id)) == PanArchive.itemIDs && Set(BeadMaterial.allCases.map(\.id)) == PanArchive.materialIDs)
    }

    private static func unreadableJournalIsKept() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("saibo-journal-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("kept.json")
        let journal = PlayJournal(days: ["2026-12-1": DayRecord(seconds: 60)])
        let untouched = try KeepsakeStore.readJournal(Data(), preservingTo: file)
        let same = try KeepsakeStore.readJournal(JSONEncoder().encode(journal), preservingTo: file)
        assert(untouched == PlayJournal() && same == journal && !FileManager.default.fileExists(atPath: file.path))
        let damaged = Data("{\"days\":{\"2026-12-1\":{\"seconds\":".utf8)
        let lost = try KeepsakeStore.readJournal(damaged, preservingTo: file)
        let kept = try Data(contentsOf: file)
        assert(lost == nil && kept == damaged, "读不出来的日历要原样另存")
        do {
            _ = try KeepsakeStore.readJournal(damaged, preservingTo: directory.appendingPathComponent("missing/kept.json"))
            assertionFailure("另存失败要报出来")
        } catch {}
    }

    private static func samePhotoIsNotTakenTwice() {
        var book = Keepsake(startedAt: Date())
        assert(book.needsPhoto(at: 1))
        book.photos.append(KeepsakePhoto(date: Date(), count: 0, level: 1, caption: "初见", png: Data()))
        assert(!book.needsPhoto(at: 1) && book.needsPhoto(at: 2))
        book.photos += (0..<10).map { _ in KeepsakePhoto(date: Date(), count: 0, level: 1, caption: "旧照", png: Data()) }
        assert(!book.needsPhoto(at: 2))
        assert(!PanArchive.accepts(photo: Data(repeating: 0, count: 64)))
    }
}
