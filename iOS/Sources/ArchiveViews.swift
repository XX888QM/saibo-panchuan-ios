import SwiftUI

let chineseLocale = Locale(identifier: "zh_Hans_CN")

struct CalendarPage: View {
    @ObservedObject var game: GameState
    @State private var month = Calendar.current.dateInterval(of: .month, for: Date())!.start
    @State private var selected: Date? = Calendar.current.startOfDay(for: Date())
    @State private var share: SharePayload?
    @Environment(\.colorScheme) private var colorScheme

    private let calendar = Calendar.current
    private var monthEnd: Date { calendar.date(byAdding: DateComponents(month: 1, day: -1), to: month)! }
    private var summary: DaySummary { game.journal.summary(from: month, through: min(monthEnd, Date())) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                Text(monthLine).font(.body).foregroundStyle(PatinaStyle.secondary).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                MonthGrid(journal: game.journal, month: month, selected: $selected)
                if let selected { dayDetail(selected) }
                Text("哪天回来都算数，隔多久都不掉。").font(.footnote).foregroundStyle(PatinaStyle.secondary)
                HStack(spacing: 10) {
                    Button { shareReview(year: false) } label: {
                        Label("本月回顾", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }.buttonStyle(PatinaButtonStyle(filled: true))
                    Button { shareReview(year: true) } label: {
                        Label("今年回顾", systemImage: "calendar").frame(maxWidth: .infinity)
                    }.buttonStyle(PatinaButtonStyle())
                }
            }
            .padding(20)
            .foregroundStyle(PatinaStyle.ink)
        }
        .background { PaperBackground() }
        .navigationTitle("日子")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $share) { ShareSheet(image: $0.image) }
    }

    private var monthLine: String {
        guard summary.activeDays > 0 else { return "这个月还没盘过。" }
        var parts = ["这个月盘了 \(summary.activeDays) 天，一共 \(summary.formattedDuration)"]
        if summary.merit > 0 { parts.append("敲了 \(Int(summary.merit).formatted()) 槌") }
        return parts.joined(separator: "，") + "。"
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(month.formatted(.dateTime.year().month(.wide).locale(chineseLocale)))
                .font(PatinaStyle.title(30))
            Spacer()
            Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .accessibilityLabel("上个月")
            Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .disabled(calendar.date(byAdding: .month, value: 1, to: month)! > Date())
                .accessibilityLabel("下个月")
        }
        .buttonStyle(.plain)
        .foregroundStyle(PatinaStyle.ink)
    }

    private func dayDetail(_ day: Date) -> some View {
        let record = game.journal[DayKey.string(day)]
        var parts = ["盘玩 \(record.minutes) 分钟"]
        if record.circles > 0 { parts.append("\(Int(record.circles)) 圈") }
        if record.merit > 0 { parts.append("敲了 \(Int(record.merit)) 槌") }
        if record.beads > 0 { parts.append("数了 \(Int(record.beads)) 颗") }
        return VStack(alignment: .leading, spacing: 6) {
            Text(day.formatted(.dateTime.month().day().weekday(.wide).locale(chineseLocale)))
                .font(.subheadline.weight(.medium))
            Text(record.isActive ? parts.joined(separator: " · ") : "这天没有盘玩记录")
                .font(.subheadline).foregroundStyle(PatinaStyle.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(PatinaStyle.surface, in: RoundedRectangle(cornerRadius: 14))
        .animation(.easeOut(duration: 0.2), value: selected)
    }

    private func shift(_ value: Int) {
        guard let next = calendar.date(byAdding: .month, value: value, to: month), next <= Date() else { return }
        month = next
        selected = nil
    }

    private func shareReview(year: Bool) {
        let start = year ? calendar.dateInterval(of: .year, for: Date())!.start : month
        let end = year ? Date() : min(monthEnd, Date())
        let title = year ? "\(calendar.component(.year, from: Date())) 这一年" : month.formatted(.dateTime.month(.wide).locale(chineseLocale)) + " · 这个月盘下来"
        let data = ReviewCardData(title: title, summary: game.journal.summary(from: start, through: end), month: year ? nil : month, journal: game.journal,
                                  greeting: Seasons.greeting())
        let renderer = ImageRenderer(content: ReviewCard(data: data).environment(\.colorScheme, colorScheme))
        renderer.scale = 3
        guard let image = renderer.uiImage else { game.storageError = "回顾图生成失败，请重试。"; return }
        share = SharePayload(image: image)
    }
}

struct MonthGrid: View {
    let journal: PlayJournal
    let month: Date
    var selected: Binding<Date?>? = nil
    var compact = false
    @Environment(\.colorScheme) private var scheme

    private let calendar = Calendar.current
    private let weekdays = ["一", "二", "三", "四", "五", "六", "日"]

    private var cells: [Date?] {
        let days = calendar.range(of: .day, in: .month, for: month)!.count
        let weekday = calendar.component(.weekday, from: month)
        let leading = (weekday + 5) % 7
        return Array(repeating: nil, count: leading) + (0..<days).map { calendar.date(byAdding: .day, value: $0, to: month) }
    }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: compact ? 4 : 6), count: 7)
        LazyVGrid(columns: columns, spacing: compact ? 4 : 2) {
            ForEach(weekdays, id: \.self) {
                Text($0).font(.caption2).foregroundStyle(PatinaStyle.secondary)
            }
            ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                if let day { cell(day) } else { Color.clear.frame(height: compact ? 18 : 40) }
            }
        }
    }

    private func cell(_ day: Date) -> some View {
        let record = journal[DayKey.string(day, calendar: calendar)]
        let intensity = record.isActive ? 0.22 + 0.78 * min(1, record.seconds / 1800) : 0
        let isToday = calendar.isDateInToday(day)
        let isSelected = selected?.wrappedValue.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        let future = day > Date()
        return Button {
            selected?.wrappedValue = day
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    Circle().fill(PatinaStyle.accent.opacity(intensity))
                    Circle().stroke(isToday ? PatinaStyle.accent : PatinaStyle.line, lineWidth: isToday ? 1.2 : 0.6)
                    if !compact {
                        Text("\(calendar.component(.day, from: day))")
                            .font(.caption.monospacedDigit())
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .foregroundStyle(intensity > (scheme == .dark ? 0.6 : 0.8) ? PatinaStyle.surface : (future ? PatinaStyle.secondary.opacity(0.5) : PatinaStyle.ink))
                    }
                }
                .frame(width: compact ? 16 : 34, height: compact ? 16 : 34)
                .scaleEffect(isSelected ? 1.1 : 1)
            }
            .frame(maxWidth: .infinity, minHeight: compact ? 18 : 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(selected == nil || future)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel("\(day.formatted(.dateTime.month().day().locale(chineseLocale)))，\(record.isActive ? "盘玩 \(record.minutes) 分钟" : "未盘玩")")
    }
}

struct ReviewCardData {
    let title: String
    let summary: DaySummary
    let month: Date?
    let journal: PlayJournal
    let greeting: (title: String, note: String)
}

struct ReviewCard: View {
    let data: ReviewCardData

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(data.title).font(PatinaStyle.title(24))
            Text(sentence).font(.system(size: 17)).foregroundStyle(PatinaStyle.secondary).lineSpacing(5).padding(.top, 10)
            if let month = data.month {
                MonthGrid(journal: data.journal, month: month, compact: true).padding(.top, 26)
            }
            Spacer(minLength: 24)
            HStack {
                Text("\(data.greeting.title) · \(data.greeting.note)")
                Spacer()
                Text("赛博盘串").foregroundStyle(PatinaStyle.accent)
            }
            .font(.system(size: 12))
            .foregroundStyle(PatinaStyle.secondary)
        }
        .foregroundStyle(PatinaStyle.ink)
        .padding(30)
        .frame(width: 360, height: 480, alignment: .topLeading)
        .background(PatinaStyle.paper)
        .environment(\.dynamicTypeSize, .large)
    }

    private var sentence: String {
        guard data.summary.activeDays > 0 else { return "这段日子还没盘过，什么时候拿起来都行。" }
        var lines = ["有 \(data.summary.activeDays) 天拿起来盘过，加起来 \(data.summary.formattedDuration)。"]
        if data.summary.circles > 0 { lines.append("转了 \(Int(data.summary.circles).formatted()) 圈。") }
        if data.summary.merit > 0 { lines.append("敲了 \(Int(data.summary.merit).formatted()) 槌木鱼。") }
        return lines.joined(separator: "\n")
    }
}
