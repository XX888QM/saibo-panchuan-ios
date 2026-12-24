import Foundation

struct DayRecord: Codable, Equatable {
    var seconds = 0.0
    var circles = 0.0
    var merit = 0.0
    var beads = 0.0
    var practiceDone = false

    var isActive: Bool { seconds >= 1 || circles > 0 || merit > 0 || beads > 0 }
    var minutes: Int { Int(seconds / 60) }
}

struct DayKey {
    static func string(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    static func date(_ key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...9999).contains(parts[0]),
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              string(date, calendar: calendar) == key else { return nil }
        return date
    }
}

struct PlayJournal: Codable, Equatable {
    static let maximumDays = 3700
    static let beadsPerMala = 108

    private(set) var days: [String: DayRecord] = [:]

    init(days: [String: DayRecord] = [:]) { self.days = days }

    subscript(key: String) -> DayRecord { days[key] ?? DayRecord() }

    mutating func update(_ key: String, _ change: (inout DayRecord) -> Void) {
        var record = days[key] ?? DayRecord()
        change(&record)
        record.seconds = Self.clamp(record.seconds)
        record.circles = Self.clamp(record.circles)
        record.merit = Self.clamp(record.merit)
        record.beads = Self.clamp(record.beads)
        days[key] = record
        if days.count > Self.maximumDays, let oldest = days.keys.min(by: Self.isEarlier) { days[oldest] = nil }
    }

    func streak(endingAt date: Date, calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: date)
        if !self[DayKey.string(day, calendar: calendar)].isActive {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while self[DayKey.string(day, calendar: calendar)].isActive {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    func summary(from start: Date, through end: Date, calendar: Calendar = .current) -> DaySummary {
        var result = DaySummary()
        var day = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        while day <= last {
            let record = self[DayKey.string(day, calendar: calendar)]
            if record.isActive { result.activeDays += 1 }
            result.seconds += record.seconds
            result.circles += record.circles
            result.merit += record.merit
            result.beads += record.beads
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    func validate() -> Bool {
        days.count <= Self.maximumDays && days.allSatisfy { key, record in
            DayKey.date(key) != nil
                && [record.seconds, record.circles, record.merit, record.beads].allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1_000_000_000 }
        }
    }

    private static func clamp(_ value: Double) -> Double { max(0, min(value.isFinite ? value : 0, 1_000_000_000)) }
    private static func isEarlier(_ a: String, _ b: String) -> Bool {
        (DayKey.date(a) ?? .distantFuture) < (DayKey.date(b) ?? .distantFuture)
    }
}

struct DaySummary: Equatable {
    var activeDays = 0
    var seconds = 0.0
    var circles = 0.0
    var merit = 0.0
    var beads = 0.0

    var formattedDuration: String {
        let minutes = Int(seconds / 60)
        return minutes >= 60 ? "\(minutes / 60) 小时 \(minutes % 60) 分" : "\(minutes) 分钟"
    }
}
