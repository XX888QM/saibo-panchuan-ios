#if canImport(ActivityKit)
import ActivityKit
import AppIntents
import Foundation

struct PanchuanActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var endDate: Date?
        var merit: Int
        var subtitle: String
    }
    var title: String
}

struct StopPanchuanSessionIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "停止"
    static let notification = Notification.Name("StopPanchuanSession")

    init() {}

    func perform() async throws -> some IntentResult {
        await MainActor.run { NotificationCenter.default.post(name: Self.notification, object: nil) }
        for activity in Activity<PanchuanActivityAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
        return .result()
    }
}
#endif
