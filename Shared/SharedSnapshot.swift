import Foundation

struct SharedSnapshot: Codable, Equatable {
    static let appGroup = "group.com.yunxin.saibopanchuan"
    static let key = "sharedSnapshot.v1"

    var day: String
    var todaySeconds: Double
    var todayCircles: Double
    var todayMerit: Double
    var todayBeads: Double
    var practiceGoalBeads: Double
    var streak: Int
    var week: [Double]
    var greetingTitle: String
    var greetingNote: String
    var totalMerit: Double

    static let placeholder = SharedSnapshot(day: "", todaySeconds: 23 * 60, todayCircles: 86, todayMerit: 108, todayBeads: 72,
                                            practiceGoalBeads: 108, streak: 5, week: [12, 0, 18, 25, 9, 30, 23],
                                            greetingTitle: "小雪", greetingNote: "天寒手暖，正好慢盘", totalMerit: 1080)

    func normalized(for today: String) -> SharedSnapshot {
        guard day != today else { return self }
        var copy = self
        copy.todaySeconds = 0; copy.todayCircles = 0; copy.todayMerit = 0; copy.todayBeads = 0
        copy.week = Array((week.dropFirst() + [0]).suffix(7))
        return copy
    }

    var todayMinutes: Int { Int(todaySeconds / 60) }
    var practiceProgress: Double { practiceGoalBeads > 0 ? min(1, todayBeads / practiceGoalBeads) : 0 }

    static func load() -> SharedSnapshot? {
        guard let data = UserDefaults(suiteName: appGroup)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SharedSnapshot.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults(suiteName: Self.appGroup)?.set(data, forKey: Self.key)
    }

    static func todayKey(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
}
