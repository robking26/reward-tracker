import Foundation

/// What the 75 Hard widgets show: written by the app whenever something changes, read by the widget.
/// It holds no photos, journal text or finance details.
struct LifeWidgetSnapshot: Codable, Hashable, Sendable {
    static let kind = "SeventyFiveToday"
    private static let key = "lifeWidgetSnapshot"

    var day: String
    var phase: String
    var countdown: String
    var move: Double
    var train: Double
    var habits: Double
    var points: Int
    var weekPoints: Int
    var completion: Double
    var nextUp: String
    var remaining: [String]
    var remainingCount: Int
    var updatedAt: Date

    static func save(_ snapshot: LifeWidgetSnapshot) {
        guard let defaults = UserDefaults(suiteName: WidgetSnapshotStore.appGroup),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    static func load() -> LifeWidgetSnapshot? {
        guard let data = UserDefaults(suiteName: WidgetSnapshotStore.appGroup)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(LifeWidgetSnapshot.self, from: data)
    }

    static let placeholder = LifeWidgetSnapshot(day: "", phase: "Reset", countdown: "45 days to the Life Reset deadline",
                                                move: 0.6, train: 0.4, habits: 0.5, points: 52, weekPoints: 310, completion: 0.55,
                                                nextUp: "Read ten pages", remaining: ["Water", "Read", "Brush teeth"],
                                                remainingCount: 3, updatedAt: .now)
}
