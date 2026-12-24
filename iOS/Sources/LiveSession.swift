import ActivityKit
import Foundation

@MainActor
enum LiveSession {
    private static var current: Activity<PanchuanActivityAttributes>?
    private static var lastUpdate = Date.distantPast

    static func start(title: String, subtitle: String, endDate: Date?, merit: Int) {
        end()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = PanchuanActivityAttributes.ContentState(endDate: endDate, merit: merit, subtitle: subtitle)
        current = try? Activity.request(attributes: PanchuanActivityAttributes(title: title),
                                        content: .init(state: state, staleDate: endDate?.addingTimeInterval(60)))
        lastUpdate = Date()
    }

    static func update(endDate: Date?, merit: Int, subtitle: String, force: Bool = false) {
        guard let activity = current, force || Date().timeIntervalSince(lastUpdate) >= 5 else { return }
        lastUpdate = Date()
        let state = PanchuanActivityAttributes.ContentState(endDate: endDate, merit: merit, subtitle: subtitle)
        Task { await activity.update(.init(state: state, staleDate: endDate?.addingTimeInterval(60))) }
    }

    static func endAll() {
        current = nil
        Task { for activity in Activity<PanchuanActivityAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) } }
    }

    static func end() {
        guard let activity = current else { return }
        current = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
