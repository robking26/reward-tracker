import Foundation
import SwiftData

/// One thing recorded against a habit: a tick, 500 ml of water, 10 pages. Undo deletes the latest one.
@Model
final class HabitLogRecord {
    var id: UUID = UUID()
    var habitID: String = ""
    /// `yyyy-MM-dd`, UK time.
    var day: String = ""
    var amount: Double = 0
    var createdAt: Date = Date.distantPast
    /// "app" or "widget".
    var source: String = "app"

    init(habitID: String, day: DayKey, amount: Double, createdAt: Date, source: String = "app") {
        self.habitID = habitID
        self.day = day.description
        self.amount = amount
        self.createdAt = createdAt
        self.source = source
    }
}

/// The day's habits and targets as they stood when the day began, plus its kept plan.
@Model
final class DaySnapshotRecord {
    var day: String = ""
    var levelIndex: Int = 0
    var dayType: String = ""
    var habits: Data = Data()
    var plan: Data?
    var createdAt: Date = Date.distantPast

    init(day: DayKey, levelIndex: Int, dayType: DayType, habits: Data, createdAt: Date) {
        self.day = day.description
        self.levelIndex = levelIndex
        self.dayType = dayType.rawValue
        self.habits = habits
        self.createdAt = createdAt
    }
}

/// Everything else about the Life Reset: task states, laundry, schedule changes and settings, as one record.
@Model
final class LifeStateRecord {
    var key: String = "main"
    var data: Data = Data()
    var updatedAt: Date = Date.distantPast

    init(data: Data, updatedAt: Date) {
        self.data = data
        self.updatedAt = updatedAt
    }
}

/// The stored part of the plan. Everything else is derived.
struct LifeState: Codable, Hashable, Sendable {
    var tasks: [String: TaskState] = [:]
    var laundry = LaundryState()
    var overrides: [String: DayOverride] = [:]
    var officeWeekdays: Set<Int> = []
    var commitments: [FixedCommitment] = ScheduleRules.seeded
    var habitSettings = HabitCatalogue.Settings()
    var challengeStart: DayKey = Timeline.defaultChallengeStart
    var progressionPaused = false
    var train = TrainLog()
    /// Weigh-ins you entered or corrected. Apple Health's readings are read fresh, not stored.
    var body: [BodyEntry] = []
    var bodySettings = BodySettings()
    var calories = CalorieProfile()
    /// Achievement id → the day it was first earned. Once earned, never taken away.
    var achievements: [String: String] = [:]

    init() {}

    /// Missing keys fall back to defaults, so a newer app version never loses what's saved.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tasks = try c.decodeIfPresent([String: TaskState].self, forKey: .tasks) ?? [:]
        laundry = try c.decodeIfPresent(LaundryState.self, forKey: .laundry) ?? LaundryState()
        overrides = try c.decodeIfPresent([String: DayOverride].self, forKey: .overrides) ?? [:]
        officeWeekdays = try c.decodeIfPresent(Set<Int>.self, forKey: .officeWeekdays) ?? []
        commitments = try c.decodeIfPresent([FixedCommitment].self, forKey: .commitments) ?? ScheduleRules.seeded
        habitSettings = try c.decodeIfPresent(HabitCatalogue.Settings.self, forKey: .habitSettings) ?? .init()
        challengeStart = try c.decodeIfPresent(DayKey.self, forKey: .challengeStart) ?? Timeline.defaultChallengeStart
        progressionPaused = try c.decodeIfPresent(Bool.self, forKey: .progressionPaused) ?? false
        train = try c.decodeIfPresent(TrainLog.self, forKey: .train) ?? TrainLog()
        body = try c.decodeIfPresent([BodyEntry].self, forKey: .body) ?? []
        bodySettings = try c.decodeIfPresent(BodySettings.self, forKey: .bodySettings) ?? BodySettings()
        calories = try c.decodeIfPresent(CalorieProfile.self, forKey: .calories) ?? CalorieProfile()
        achievements = try c.decodeIfPresent([String: String].self, forKey: .achievements) ?? [:]
    }
}

/// The Life store lives in the App Group container so the widget reads and writes the same records.
enum LifePersistence {
    static let schema = Schema([HabitLogRecord.self, DaySnapshotRecord.self, LifeStateRecord.self])

    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration("Life", schema: schema, isStoredInMemoryOnly: true)
        } else if let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetSnapshotStore.appGroup) {
            configuration = ModelConfiguration("Life", schema: schema, url: folder.appending(path: "Life.store"))
        } else {
            configuration = ModelConfiguration("Life", schema: schema)
        }
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            // Never lose the main app to the new store: fall back to memory and say so in Settings.
            return try! ModelContainer(for: schema, configurations: [ModelConfiguration("Life", schema: schema, isStoredInMemoryOnly: true)])
        }
    }
}
