import Foundation
import SwiftData

/// What the 75 Hard widgets show: written by the app whenever something changes, read by the widget.
/// It holds no photos, journal text or finance details.
struct LifeWidgetSnapshot: Codable, Hashable, Sendable {
    static let kind = "SeventyFiveToday"
    static let stepsKind = "SeventyFiveSteps"
    private static let key = "lifeWidgetSnapshot"

    /// One habit on the widget's checklist.
    struct Item: Codable, Hashable, Sendable, Identifiable {
        enum Kind: String, Codable, Sendable {
            /// One tap: the widget can tick it.
            case check
            /// Water: the widget can add to it.
            case water
            /// Counted elsewhere (steps, workouts, photo, reading): the widget only shows it.
            case shown
        }

        var id: String
        var title: String
        var symbol: String
        var kind: Kind
        var done: Bool
        var essential: Bool
        /// "8 / 10 pages", for things the widget can't tick.
        var detail: String?
    }

    struct Amount: Codable, Hashable, Sendable {
        var value: Double
        var target: Double
        var fraction: Double { target > 0 ? min(1, value / target) : 0 }
    }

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
    // Added for interactive widgets; older snapshots decode without them.
    var items: [Item]? = nil
    var water: Amount? = nil
    var steps: Amount? = nil
    var workouts: String? = nil
    /// The next project task, with finance tasks reduced to "A finances task".
    var nextTask: String? = nil
    var challengeDay: Int? = nil

    static func save(_ snapshot: LifeWidgetSnapshot) {
        guard let defaults = UserDefaults(suiteName: WidgetSnapshotStore.appGroup),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    static func load() -> LifeWidgetSnapshot? {
        guard let data = UserDefaults(suiteName: WidgetSnapshotStore.appGroup)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(LifeWidgetSnapshot.self, from: data)
    }

    static let placeholder = LifeWidgetSnapshot(
        day: "", phase: "Reset", countdown: "45 days to the Life Reset deadline",
        move: 0.6, train: 0.4, habits: 0.5, points: 52, weekPoints: 310, completion: 0.55,
        nextUp: "Read ten pages", remaining: ["Water", "Read", "Brush teeth"], remainingCount: 3, updatedAt: .now,
        items: [
            Item(id: "teeth-am", title: "Brush teeth", symbol: "mouth", kind: .check, done: true, essential: true),
            Item(id: "water", title: "Water", symbol: "drop", kind: .water, done: false, essential: true, detail: "1,500 / 2,500 ml"),
            Item(id: "reading", title: "Read", symbol: "book", kind: .shown, done: false, essential: true, detail: "4 / 10 pages"),
            Item(id: "alcohol", title: "Alcohol-free today", symbol: "wineglass", kind: .check, done: false, essential: true),
        ],
        water: Amount(value: 1_500, target: 2_500), steps: Amount(value: 6_200, target: 10_000),
        workouts: "Exercise: 20 more minutes", nextTask: "Declutter the office", challengeDay: nil)

    /// Marks a habit done after the widget ticked it, until the app recalculates everything.
    mutating func markDone(_ habitID: String) {
        guard var list = items, let index = list.firstIndex(where: { $0.id == habitID }), !list[index].done else { return }
        list[index].done = true
        items = list
        if list[index].essential {
            remainingCount = max(0, remainingCount - 1)
            remaining.removeAll { $0 == list[index].title }
        }
    }

    mutating func addWater(_ ml: Double) {
        guard var amount = water else { return }
        let wasDone = amount.value >= amount.target
        amount.value += ml
        water = amount
        if var list = items, let index = list.firstIndex(where: { $0.kind == .water }) {
            list[index].detail = "\(Int(amount.value).formatted()) / \(Int(amount.target).formatted()) ml"
            items = list
            if !wasDone && amount.value >= amount.target { markDone(list[index].id) }
        }
    }
}

/// What a widget button does. It writes to the same Life store as the app, then updates the widget's copy
/// so it shows straight away; the app recalculates rings and points when it next opens.
@MainActor
enum LifeWidgetActions {
    static let waterHabitID = "water"

    /// `yyyy-MM-dd` in UK time, matching the app's day keys.
    nonisolated static func londonDay(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .current
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    /// Ticks a one-tap habit for today. Does nothing if it's already ticked, so a double tap never double-counts.
    @discardableResult
    static func complete(_ habitID: String, in container: ModelContainer, at date: Date = .now) -> Bool {
        let day = londonDay(date)
        let context = ModelContext(container)
        let existing = (try? context.fetchCount(FetchDescriptor<HabitLogRecord>(
            predicate: #Predicate { $0.habitID == habitID && $0.day == day }))) ?? 0
        guard existing == 0 else { return false }
        context.insert(HabitLogRecord(habitID: habitID, dayString: day, amount: 1, createdAt: date, source: "widget"))
        do { try context.save() } catch { return false }
        if var snapshot = LifeWidgetSnapshot.load(), snapshot.day == day {
            snapshot.markDone(habitID)
            LifeWidgetSnapshot.save(snapshot)
        }
        return true
    }

    @discardableResult
    static func addWater(_ ml: Double, in container: ModelContainer, at date: Date = .now) -> Bool {
        guard ml > 0 else { return false }
        let day = londonDay(date)
        let context = ModelContext(container)
        context.insert(HabitLogRecord(habitID: waterHabitID, dayString: day, amount: ml, createdAt: date, source: "widget"))
        do { try context.save() } catch { return false }
        if var snapshot = LifeWidgetSnapshot.load(), snapshot.day == day {
            snapshot.addWater(ml)
            LifeWidgetSnapshot.save(snapshot)
        }
        return true
    }
}
