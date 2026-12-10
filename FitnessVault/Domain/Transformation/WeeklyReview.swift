import Foundation

/// What you wrote in a Sunday review. Kept in the Life state by the Monday of the week.
struct WeeklyReviewNote: Codable, Hashable, Sendable {
    var worked: String = ""
    var change: String = ""
    var completedAt: Date

    init(worked: String = "", change: String = "", completedAt: Date) {
        self.worked = worked
        self.change = change
        self.completedAt = completedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        worked = try c.decodeIfPresent(String.self, forKey: .worked) ?? ""
        change = try c.decodeIfPresent(String.self, forKey: .change) ?? ""
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt) ?? .distantPast
    }
}

/// The four default reflection questions. Answers are optional, one line each unless you want more.
enum ReflectionPrompt: Int, CaseIterable, Sendable, Identifiable {
    case feeling, wentWell, improve, proud

    var id: Int { rawValue }

    var question: String {
        switch self {
        case .feeling: "How am I feeling today?"
        case .wentWell: "What went well?"
        case .improve: "What could I improve tomorrow?"
        case .proud: "What am I proud of?"
        }
    }
}

/// A short Sunday review: counts and trends for the week, side by side, with no claims about what caused what.
enum WeeklyReview {
    struct DayFigures: Hashable, Sendable {
        var day: DayKey
        var essentials: Int
        var essentialsDone: Int
        var completion: Double
        var points: Double
        var workouts: Int
        var exerciseDone: Bool
    }

    struct Mood: Hashable, Sendable {
        var day: DayKey
        var mood: Double
        var energy: Double?
    }

    struct Input: Sendable {
        var week: DayKey
        var days: [DayFigures]
        var previousWeekPoints: Int?
        var tasksCompleted: [String]
        var risks: [ProjectForecast]
        /// Smoothed weight at the start and end of the week, if there are readings.
        var weightStartKg: Double?
        var weightEndKg: Double?
        var photoDays: Int
        var moods: [Mood]
        var previousMoods: [Mood]
    }

    struct Summary: Sendable {
        var week: DayKey
        var daysCounted: Int
        var essentialsDone: Int
        var essentialsTotal: Int
        var completeDays: Int
        var bestDay: DayKey?
        var points: Int
        var previousWeekPoints: Int?
        var workouts: Int
        var exerciseDays: Int
        var tasksCompleted: [String]
        var risks: [ProjectForecast]
        var weightChangeKg: Double?
        var photoDays: Int
        var moodAverage: Double?
        var previousMoodAverage: Double?
        var energyAverage: Double?
        var previousEnergyAverage: Double?
    }

    static func summarise(_ input: Input) -> Summary {
        let days = input.days
        let best = days.filter { $0.completion > 0 }.max { a, b in a.completion == b.completion ? a.day > b.day : a.completion < b.completion }
        func average(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }
        let weightChange: Double? = {
            guard let start = input.weightStartKg, let end = input.weightEndKg else { return nil }
            return end - start
        }()
        return Summary(
            week: input.week, daysCounted: days.count,
            essentialsDone: days.reduce(0) { $0 + $1.essentialsDone }, essentialsTotal: days.reduce(0) { $0 + $1.essentials },
            completeDays: days.filter { $0.completion >= 0.999 }.count, bestDay: best?.day,
            points: Int(days.reduce(0) { $0 + $1.points }.rounded(.down)), previousWeekPoints: input.previousWeekPoints,
            workouts: days.reduce(0) { $0 + $1.workouts }, exerciseDays: days.filter(\.exerciseDone).count,
            tasksCompleted: input.tasksCompleted,
            risks: input.risks.filter { $0.status != .onTrack && $0.status != .done }.sorted { $0.status.severity < $1.status.severity },
            weightChangeKg: weightChange, photoDays: input.photoDays,
            moodAverage: average(input.moods.map(\.mood)), previousMoodAverage: average(input.previousMoods.map(\.mood)),
            energyAverage: average(input.moods.compactMap(\.energy)),
            previousEnergyAverage: average(input.previousMoods.compactMap(\.energy)))
    }

    /// Plain observations, each stating one fact. Deliberately no "because".
    static func observations(_ summary: Summary) -> [String] {
        var lines: [String] = []
        if summary.daysCounted > 0 {
            lines.append("\(summary.completeDays) of \(summary.daysCounted) days had every essential done.")
        }
        if let best = summary.bestDay { lines.append("Strongest day: \(best.longTitle).") }
        if let previous = summary.previousWeekPoints {
            let delta = summary.points - previous
            lines.append(delta == 0 ? "Points level with last week." : "Points \(delta > 0 ? "up" : "down") \(abs(delta)) on last week.")
        }
        if let mood = summary.moodAverage {
            var line = String(format: "Mood averaged %.1f out of 5", mood)
            if let before = summary.previousMoodAverage {
                let delta = mood - before
                line += abs(delta) < 0.05 ? ", the same as last week" : String(format: " (%+.1f on last week)", delta)
            }
            lines.append(line + ".")
        }
        if let energy = summary.energyAverage {
            lines.append(String(format: "Energy averaged %.1f out of 5.", energy))
        }
        return lines
    }

    /// The week a review covers: on Sunday, this week; early in the week, last week if it wasn't reviewed.
    static func weekToReview(today: DayKey, reviewed: Set<DayKey>) -> DayKey {
        let thisWeek = today.weekStart
        let lastWeek = thisWeek.plus(-7)
        if today.weekday == 1 { return thisWeek }
        if (today.weekday == 2 || today.weekday == 3) && !reviewed.contains(lastWeek) { return lastWeek }
        return thisWeek
    }
}
