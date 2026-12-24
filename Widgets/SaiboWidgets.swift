import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

private extension Color {
    static func adaptive(_ l: (Double, Double, Double), _ d: (Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { t in
            let c = t.userInterfaceStyle == .dark ? d : l
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
    static let cloth = adaptive((0.914, 0.925, 0.906), (0.106, 0.133, 0.125))
    static let ink = adaptive((0.114, 0.145, 0.133), (0.910, 0.925, 0.910))
    static let secondaryInk = adaptive((0.322, 0.373, 0.349), (0.639, 0.694, 0.671))
    static let turquoise = adaptive((0.122, 0.478, 0.451), (0.435, 0.812, 0.765))
}

private extension SharedSnapshot {
    var tally: String {
        let parts = [todayCircles >= 1 ? "\(Int(todayCircles).formatted()) 圈" : nil,
                     todayMerit >= 1 ? "\(Int(todayMerit).formatted()) 槌" : nil].compactMap { $0 }
        return parts.isEmpty ? "不急，慢慢来" : parts.joined(separator: " · ")
    }
}

private let todayURL = URL(string: "saibopanchuan://today")!

struct TodayEntry: TimelineEntry { let date: Date; let snapshot: SharedSnapshot }

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: .now, snapshot: .placeholder) }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date.now
        let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0),
                                                 matchingPolicy: .nextTime) ?? now.addingTimeInterval(1800)
        let next = min(midnight, now.addingTimeInterval(1800))
        completion(Timeline(entries: [current()], policy: .after(next)))
    }

    private func current() -> TodayEntry {
        let today = SharedSnapshot.todayKey()
        let snap = SharedSnapshot.load()?.normalized(for: today)
            ?? SharedSnapshot(day: today, todaySeconds: 0, todayCircles: 0, todayMerit: 0, todayBeads: 0,
                              practiceGoalBeads: 0, streak: 0, week: Array(repeating: 0, count: 7),
                              greetingTitle: "", greetingNote: "", totalMerit: 0)
        return TodayEntry(date: .now, snapshot: snap)
    }
}

private struct TodaySummary: View {
    let s: SharedSnapshot
    @ScaledMetric(relativeTo: .largeTitle) private var numeral = 48

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(s.greetingTitle.isEmpty ? "今日慢盘" : s.greetingTitle)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.ink)
            Spacer(minLength: 4)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(s.todayMinutes)")
                    .font(.system(size: numeral, weight: .light)).monospacedDigit()
                    .foregroundStyle(Color.ink)
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.3)
                Text("分钟").font(.footnote).foregroundStyle(Color.secondaryInk)
            }
            Text(s.tally)
                .font(.caption).monospacedDigit()
                .foregroundStyle(Color.secondaryInk)
                .minimumScaleFactor(0.4)
        }
        .lineLimit(1)
    }
}

private struct WeekStrand: View {
    let week: [Double]
    let today: Date

    private var labels: [String] {
        let names = ["日", "一", "二", "三", "四", "五", "六"]
        let cal = Calendar.current
        return (0..<7).map { i in
            let d = cal.date(byAdding: .day, value: i - 6, to: today) ?? today
            return names[cal.component(.weekday, from: d) - 1]
        }
    }

    var body: some View {
        let values = (week + Array(repeating: 0, count: 7)).prefix(7)
        let peak = max(values.max() ?? 0, 1)
        let labels = labels
        HStack(spacing: 0) {
            ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                let isToday = i == 6
                let size = v > 0 ? 6 + 9 * (v / peak).squareRoot() : 4
                VStack(spacing: 6) {
                    ZStack {
                        HStack(spacing: size + 3) { Rectangle(); Rectangle() }
                            .foregroundStyle(Color.ink.opacity(0.16)).frame(height: 1)
                        Circle().fill(isToday ? Color.turquoise : Color.ink.opacity(0.5))
                            .frame(width: size, height: size)
                            .widgetAccentable(isToday)
                    }
                    .frame(height: 18)
                    Text(labels[i])
                        .font(.caption2.weight(isToday ? .semibold : .regular))
                        .foregroundStyle(isToday ? Color.ink : Color.secondaryInk)
                }
                .frame(minWidth: 0, maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel(isToday ? "今天 \(Int(v)) 分钟" : "周\(labels[i]) \(Int(v)) 分钟")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

private struct BeadLine: View {
    let s: SharedSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(s.todayBeads < 108 ? "今天数了 \(Int(s.todayBeads)) 颗" : "今天数了 \(Int(s.todayBeads) / 108) 串 \(Int(s.todayBeads) % 108) 颗")
                .font(.caption).monospacedDigit()
                .foregroundStyle(Color.secondaryInk)
                .lineLimit(1).minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            Capsule().fill(Color.ink.opacity(0.12)).frame(height: 3)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        Capsule().fill(Color.turquoise).frame(width: g.size.width * (s.todayBeads.truncatingRemainder(dividingBy: 108) / 108))
                    }
                }
        }
    }
}

private struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodayEntry

    var body: some View {
        Group {
            if family == .systemMedium {
                HStack(spacing: 20) {
                    TodaySummary(s: entry.snapshot).frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 0) {
                        WeekStrand(week: entry.snapshot.week, today: entry.date)
                        if entry.snapshot.practiceGoalBeads > 0 {
                            Spacer(minLength: 8)
                            BeadLine(s: entry.snapshot)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            } else {
                TodaySummary(s: entry.snapshot)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .containerBackground(Color.cloth, for: .widget)
        .widgetURL(todayURL)
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Today", provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("今日慢盘")
        .description("今天盘了多久、敲了几槌，一眼就知道。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct LockScreenView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodayEntry

    var body: some View {
        let s = entry.snapshot
        Group {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text("今天 \(s.todayMinutes) 分钟").font(.headline).monospacedDigit().widgetAccentable()
                    Text(s.tally).font(.caption).monospacedDigit()
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
            case .accessoryInline:
                Text("\(s.greetingTitle.isEmpty ? "慢盘" : s.greetingTitle) · \(s.todayMinutes) 分钟")
            default:
                if s.practiceGoalBeads > 0 {
                    Gauge(value: s.practiceProgress) {
                        Text("数珠")
                    } currentValueLabel: {
                        Text("\(Int(s.todayBeads))").monospacedDigit().contentTransition(.numericText())
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .widgetAccentable()
                } else {
                    ZStack {
                        AccessoryWidgetBackground()
                        VStack(spacing: 0) {
                            Text("\(s.todayMinutes)").font(.system(size: 20, weight: .semibold)).monospacedDigit()
                            Text("分").font(.system(size: 10))
                        }
                        .widgetAccentable()
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .containerBackground(Color.cloth, for: .widget)
        .widgetURL(todayURL)
    }
}

struct LockScreenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LockScreen", provider: TodayProvider()) { entry in
            LockScreenView(entry: entry)
        }
        .configurationDisplayName("慢盘锁屏")
        .description("在锁屏上看今天盘了多久、数了几颗。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private typealias ActivityState = PanchuanActivityAttributes.ContentState

private func countdown(_ end: Date) -> Text {
    Text(timerInterval: Date.now...max(Date.now, end), countsDown: true)
}

private func symbol(for title: String) -> String { title.contains("声景") ? "moon.stars.fill" : "circle.circle.fill" }

private struct StopButton: View {
    var body: some View {
        Button(intent: StopPanchuanSessionIntent()) {
            Label("停止", systemImage: "stop.fill")
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(Color.turquoise.opacity(0.18)))
                .foregroundStyle(Color.ink)
        }
        .buttonStyle(.plain)
    }
}

private struct LiveBanner: View {
    let title: String
    let state: ActivityState

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(Color.ink)
                Text(state.subtitle).font(.footnote).foregroundStyle(Color.secondaryInk)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 8) {
                Group {
                    if let end = state.endDate { countdown(end) } else { Text(state.merit > 0 ? "今天 \(state.merit) 槌" : "一直放") }
                }
                .font(.system(.title, weight: .light)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.trailing)
                StopButton()
            }
        }
        .padding(18)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .widgetURL(todayURL)
    }
}

struct PanchuanLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PanchuanActivityAttributes.self) { context in
            LiveBanner(title: context.attributes.title, state: context.state)
                .activityBackgroundTint(Color.cloth)
                .activitySystemActionForegroundColor(Color.turquoise)
        } dynamicIsland: { context in
            let sym = symbol(for: context.attributes.title)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(context.attributes.title).font(.headline)
                        Text(context.state.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Group {
                        if let end = context.state.endDate { countdown(end) } else { Text(context.state.merit > 0 ? "今天 \(context.state.merit) 槌" : "一直放") }
                    }
                    .font(.system(.title2, weight: .light)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) { StopButton() }
            } compactLeading: {
                Image(systemName: sym).foregroundStyle(Color.turquoise)
            } compactTrailing: {
                Group {
                    if let end = context.state.endDate { countdown(end) } else if context.state.merit > 0 { Text("\(context.state.merit)") } else { Image(systemName: "infinity") }
                }
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: 44).foregroundStyle(Color.turquoise)
            } minimal: {
                Image(systemName: sym).foregroundStyle(Color.turquoise)
            }
            .keylineTint(Color.turquoise)
            .widgetURL(todayURL)
        }
    }
}

@main
struct SaiboWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        LockScreenWidget()
        PanchuanLiveActivity()
    }
}

#Preview("小", as: .systemSmall) {
    TodayWidget()
} timeline: {
    TodayEntry(date: .now, snapshot: .placeholder)
}

#Preview("中", as: .systemMedium) {
    TodayWidget()
} timeline: {
    TodayEntry(date: .now, snapshot: .placeholder)
}

#Preview("锁屏圆", as: .accessoryCircular) {
    LockScreenWidget()
} timeline: {
    TodayEntry(date: .now, snapshot: .placeholder)
}

#Preview("锁屏矩形", as: .accessoryRectangular) {
    LockScreenWidget()
} timeline: {
    TodayEntry(date: .now, snapshot: .placeholder)
}

#Preview("锁屏行", as: .accessoryInline) {
    LockScreenWidget()
} timeline: {
    TodayEntry(date: .now, snapshot: .placeholder)
}

#Preview("实时活动", as: .content, using: PanchuanActivityAttributes(title: "睡前声景")) {
    PanchuanLiveActivity()
} contentStates: {
    ActivityState(endDate: .now.addingTimeInterval(1500), merit: 0, subtitle: "雨夜 · 伴木鱼")
    ActivityState(endDate: nil, merit: 108, subtitle: "自动敲击中")
}
