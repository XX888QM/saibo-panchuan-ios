import Foundation

enum Seasons {
    struct Term: Equatable {
        let name: String
        let note: String
        let month: Int
        fileprivate let c: Double
    }

    static let terms: [Term] = [
        Term(name: "小寒", note: "天冷，核桃别挨着暖气", month: 1, c: 5.4055),
        Term(name: "大寒", note: "屋里太干，旁边放杯水", month: 1, c: 20.12),
        Term(name: "立春", note: "开春风大，别搁窗口吹", month: 2, c: 3.87),
        Term(name: "雨水", note: "返潮天，擦干了再收", month: 2, c: 18.73),
        Term(name: "惊蛰", note: "虫醒了，看看核上有没有虫眼", month: 3, c: 5.63),
        Term(name: "春分", note: "不燥不潮，正好多盘一会", month: 3, c: 20.646),
        Term(name: "清明", note: "雨多地潮，收着也要透气", month: 4, c: 4.81),
        Term(name: "谷雨", note: "潮气重，别闷在塑料袋里", month: 4, c: 20.1),
        Term(name: "立夏", note: "手汗多起来，先擦手再上手", month: 5, c: 5.52),
        Term(name: "小满", note: "别放车里晒，一热就容易裂", month: 5, c: 21.04),
        Term(name: "芒种", note: "快入梅了，盒子先晾干", month: 6, c: 5.678),
        Term(name: "夏至", note: "梅雨天闷，放通风的地方", month: 6, c: 21.37),
        Term(name: "小暑", note: "汗手别盘星月，容易花", month: 7, c: 7.108),
        Term(name: "大暑", note: "三伏手汗多，先擦手再盘", month: 7, c: 22.83),
        Term(name: "立秋", note: "秋老虎还在，盘前先擦手", month: 8, c: 7.5),
        Term(name: "处暑", note: "手干爽了，星月可以多盘", month: 8, c: 23.13),
        Term(name: "白露", note: "昼夜温差大，别放窗台", month: 9, c: 7.646),
        Term(name: "秋分", note: "天干起来，木珠少沾水", month: 9, c: 23.042),
        Term(name: "寒露", note: "风干物燥，盘完装进袋子", month: 10, c: 8.318),
        Term(name: "霜降", note: "风大天干，核桃收好防裂", month: 10, c: 23.438),
        Term(name: "立冬", note: "来暖气了，离暖气片远点", month: 11, c: 7.438),
        Term(name: "小雪", note: "几天不盘，就封好袋口", month: 11, c: 22.36),
        Term(name: "大雪", note: "冷处进热屋，先缓一缓", month: 12, c: 7.18),
        Term(name: "冬至", note: "天最干，橄榄核最怕裂", month: 12, c: 21.94),
    ]

    static func termDay(_ term: Term, year: Int) -> Int {
        let y = Double(year % 100)
        let leapBase = term.month <= 2 ? (year % 100 - 1) : year % 100
        return Int(y * 0.2422 + term.c) - Int(floor(Double(leapBase) / 4))
    }

    static func currentTerm(on date: Date, calendar: Calendar = .current) -> Term {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let year = c.year ?? 2026, month = c.month ?? 1, day = c.day ?? 1
        var current = terms.last!
        for term in terms where term.month < month || (term.month == month && termDay(term, year: year) <= day) {
            current = term
        }
        return current
    }

    static func termStarting(on date: Date, calendar: Calendar = .current) -> Term? {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return terms.first { $0.month == c.month && termDay($0, year: c.year ?? 2026) == c.day }
    }

    static func festival(on date: Date) -> (name: String, note: String)? {
        var lunar = Calendar(identifier: .chinese)
        lunar.timeZone = Calendar.current.timeZone
        let c = lunar.dateComponents([.month, .day, .isLeapMonth], from: date)
        guard c.isLeapMonth != true, let month = c.month, let day = c.day else { return nil }
        switch (month, day) {
        case (1, 1): return ("春节", "新岁安康，盘出好彩头")
        case (1, 15): return ("元宵", "月圆人圆，一串也圆")
        case (5, 5): return ("端午", "安康端午，静心片刻")
        case (7, 7): return ("七夕", "给在意的人盘一串")
        case (8, 15): return ("中秋", "月满人团圆")
        case (9, 9): return ("重阳", "登高望远，手上慢一点")
        case (12, 8): return ("腊八", "腊八粥暖，手串也暖")
        default: break
        }
        if month == 12, let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: date),
           lunar.dateComponents([.month, .day], from: tomorrow) == DateComponents(month: 1, day: 1) {
            return ("除夕", "辞旧迎新，盘满一年")
        }
        return nil
    }

    static func greeting(on date: Date = Date()) -> (title: String, note: String) {
        if let festival = festival(on: date) { return (festival.name, festival.note) }
        let term = currentTerm(on: date)
        return (term.name, term.note)
    }
}
