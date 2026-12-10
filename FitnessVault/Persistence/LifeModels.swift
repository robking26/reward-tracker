import Foundation
import SwiftData

// The Life records and store are in Shared/LifeStore.swift, so the widget writes to the same store.

extension HabitLogRecord {
    convenience init(habitID: String, day: DayKey, amount: Double, createdAt: Date, source: String = "app") {
        self.init(habitID: habitID, dayString: day.description, amount: amount, createdAt: createdAt, source: source)
    }
}

extension DaySnapshotRecord {
    convenience init(day: DayKey, levelIndex: Int, dayType: DayType, habits: Data, createdAt: Date) {
        self.init(dayString: day.description, levelIndex: levelIndex, dayTypeRaw: dayType.rawValue, habits: habits, createdAt: createdAt)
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
    var notifications = NotificationPreferences()
    /// Sunday reviews by the Monday of their week (`yyyy-MM-dd`).
    var reviews: [String: WeeklyReviewNote] = [:]
    /// Every 75 Hard attempt, with corrections, confirmations and health pauses.
    var challenge = ChallengeHistory()
    /// Viewing-prep ticks by day, once the house is on the market.
    var viewingPrep: [String: Set<String>] = [:]
    /// Days with a viewing booked (`yyyy-MM-dd`).
    var viewings: Set<String> = []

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
        notifications = try c.decodeIfPresent(NotificationPreferences.self, forKey: .notifications) ?? NotificationPreferences()
        reviews = try c.decodeIfPresent([String: WeeklyReviewNote].self, forKey: .reviews) ?? [:]
        challenge = try c.decodeIfPresent(ChallengeHistory.self, forKey: .challenge) ?? ChallengeHistory()
        viewingPrep = try c.decodeIfPresent([String: Set<String>].self, forKey: .viewingPrep) ?? [:]
        viewings = try c.decodeIfPresent(Set<String>.self, forKey: .viewings) ?? []
    }
}

