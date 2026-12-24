import Foundation

@main
enum JournalTests {
    static func main() {
        let cal = Calendar(identifier: .gregorian)
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d))! }

        var journal = PlayJournal()
        for d in [20, 21, 22, 24, 25] { journal.update(DayKey.string(day(2026, 11, d), calendar: cal)) { $0.seconds += 300; $0.circles += 10 } }
        assert(journal.streak(endingAt: day(2026, 11, 25), calendar: cal) == 2, "连续天数遇断档要停")
        assert(journal.streak(endingAt: day(2026, 11, 26), calendar: cal) == 2, "今天没盘不清零，从昨天数")
        let month = journal.summary(from: day(2026, 11, 1), through: day(2026, 11, 30), calendar: cal)
        assert(month.activeDays == 5 && month.seconds == 1500 && month.circles == 50)
        journal.update("2026-11-25") { $0.seconds = .nan; $0.beads = -3 }
        assert(journal["2026-11-25"].seconds == 0 && journal["2026-11-25"].beads == 0, "坏数值要被夹住")
        assert(journal.validate())
        assert(!PlayJournal(days: ["坏日期": DayRecord()]).validate())
        assert(DayKey.date("2026-13-40") == nil && DayKey.date("2026-01-05") == nil && DayKey.date("0-0-0") == nil, "日期键必须规范")
        assert(DayKey.date("2026-1-5") != nil)

        assert(Seasons.termDay(Seasons.terms.first { $0.name == "立春" }!, year: 2026) == 4)
        assert(Seasons.termDay(Seasons.terms.first { $0.name == "小雪" }!, year: 2026) == 22)
        assert(Seasons.termDay(Seasons.terms.first { $0.name == "冬至" }!, year: 2026) == 22)
        assert(Seasons.currentTerm(on: day(2026, 11, 26), calendar: cal).name == "小雪")
        assert(Seasons.currentTerm(on: day(2026, 1, 2), calendar: cal).name == "冬至", "年初还在冬至")
        assert(Seasons.festival(on: day(2027, 2, 6))?.name == "春节", "2027 春节是 2 月 6 日")
        assert(Seasons.festival(on: day(2027, 2, 5))?.name == "除夕")
        assert(Seasons.festival(on: day(2026, 5, 24)) == nil, "四月初八按节气显示")
        assert(Seasons.terms.count == 24 && Seasons.terms.allSatisfy { (1...16).contains($0.note.count) }, "节气短句不超过 16 个字")
        let totals = ["walnut": 10.0, "sandalwood": 20, "olivePit": 0, "bodhi": 0, "vajra": 0, "hulu": 0, "woodenFish": 5]
        let base = PanArchive(totals: totals, today: totals, todayDate: "2026-11-26", careDate: "", careStreak: 0,
                              soundVolume: 0.7, woodenFishTone: "clear", haptics: true, feedback: true, progress: true,
                              keepsakes: [:], journal: journal, practiceGoal: 3, strandMaterial: "amber")
        let decoded = try! PanArchive.decode(try! base.encoded())
        assert(decoded.journal == journal && decoded.practiceGoal == 3 && decoded.strandMaterial == "amber", "新字段要随存档往返")
        var bad = base; bad.strandMaterial = "gold"
        assert((try? bad.encoded()) == nil, "未知珠材要被拒绝")
        bad = base; bad.practiceGoal = 99
        assert((try? bad.encoded()) == nil, "功课目标越界要被拒绝")
        print("JournalTests passed")
    }
}
