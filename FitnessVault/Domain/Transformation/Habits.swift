import Foundation

/// Where a habit sits in the day. Ordering is natural, not a strict timetable.
enum DayPart: String, Codable, Sendable, CaseIterable, Comparable {
    case morning, daytime, evening

    var title: String {
        switch self {
        case .morning: "Morning"
        case .daytime: "Daytime"
        case .evening: "Evening"
        }
    }

    static func current(at date: Date) -> DayPart {
        let hour = London.calendar.component(.hour, from: date)
        if hour < 11 { return .morning }
        if hour < 17 { return .daytime }
        return .evening
    }

    private var order: Int { DayPart.allCases.firstIndex(of: self) ?? 0 }
    static func < (lhs: DayPart, rhs: DayPart) -> Bool { lhs.order < rhs.order }
}

/// How a habit is measured.
enum HabitKind: String, Codable, Sendable {
    /// One tap.
    case check
    /// An amount towards a target (pages, ml).
    case amount
    /// Steps, from Apple Health (or typed in when Health has nothing).
    case steps
    /// Exercise minutes, from Apple Health or logged by hand.
    case minutes
    /// The daily progress photo.
    case photo
    /// 75 Hard: separate workouts of 45 minutes or more, counted from Apple Health and what you log.
    case workouts
}

enum Ring: String, Codable, Sendable, CaseIterable {
    case move, train, habits

    var title: String {
        switch self {
        case .move: "Move"
        case .train: "Train"
        case .habits: "Habits"
        }
    }
}

/// The points table. Points are motivational only and have no money value.
enum PointsCategory: String, Codable, Sendable, CaseIterable {
    case steps, exercise, water, reading, alcoholFree, photo, personalCare, journal, nutrition

    var maximum: Double {
        switch self {
        case .steps: 20
        case .exercise: 30
        case .water, .reading, .alcoholFree: 10
        case .photo, .personalCare, .journal, .nutrition: 5
        }
    }

    var title: String {
        switch self {
        case .steps: "Steps"
        case .exercise: "Exercise"
        case .water: "Water"
        case .reading: "Reading"
        case .alcoholFree: "Alcohol-free"
        case .photo: "Progress photo"
        case .personalCare: "Personal care"
        case .journal: "Journal"
        case .nutrition: "Eating well"
        }
    }

    static let dailyMaximum = allCases.reduce(0) { $0 + $1.maximum }
}

/// One habit as it applies on one day. Saved the first time the day is opened, so changing a target
/// later never rewrites how an earlier day went.
struct HabitOccurrence: Codable, Hashable, Sendable, Identifiable {
    enum Availability: String, Codable, Sendable {
        case active
        /// Paused for the day (recovery, illness, or a medical pause). Shown, but not counted against you.
        case suspended
    }

    var id: String
    var title: String
    var symbol: String
    var part: DayPart
    var kind: HabitKind
    var target: Double
    var unit: String
    var quickAdds: [Double]
    var ring: Ring?
    var category: PointsCategory?
    var essential: Bool
    var challenge: Bool
    var availability: Availability = .active
    var note: String?

    var isCounted: Bool { availability == .active }
}

/// Builds a day's habits from the phase, level and day type.
enum HabitCatalogue {
    struct Settings: Codable, Hashable, Sendable {
        var prepWaterMl = 2_500
        var challengeWaterMl = 4_000
        /// Set when water is paused on medical advice. Shown as suspended, never as failed.
        var waterSuspended = false
        /// Weekday of the weekly weigh-in (1 = Sunday, as Calendar counts).
        var weighInWeekday = 1
        /// Targets after Day 75.
        var maintenance = MaintenanceTargets()

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            prepWaterMl = try c.decodeIfPresent(Int.self, forKey: .prepWaterMl) ?? 2_500
            challengeWaterMl = try c.decodeIfPresent(Int.self, forKey: .challengeWaterMl) ?? 4_000
            waterSuspended = try c.decodeIfPresent(Bool.self, forKey: .waterSuspended) ?? false
            weighInWeekday = try c.decodeIfPresent(Int.self, forKey: .weighInWeekday) ?? 1
            maintenance = try c.decodeIfPresent(MaintenanceTargets.self, forKey: .maintenance) ?? MaintenanceTargets()
        }
    }

    static func occurrences(on day: DayKey, schedule: DaySchedule, level: ActivityLevel, timeline: Timeline,
                            settings: Settings) -> [HabitOccurrence] {
        let mode = timeline.mode(on: day)
        let challenge = mode == .execute
        let maintain = mode == .maintain
        let targets = settings.maintenance
        let away = schedule.isAway
        let working = schedule.type == .office || schedule.type == .workFromHome
        var list: [HabitOccurrence] = []

        func add(_ id: String, _ title: String, _ symbol: String, _ part: DayPart, _ kind: HabitKind = .check,
                 target: Double = 1, unit: String = "", quickAdds: [Double] = [], ring: Ring? = nil,
                 category: PointsCategory? = nil, essential: Bool = true, challengeRule: Bool = false,
                 suspended: Bool = false, note: String? = nil) {
            list.append(HabitOccurrence(id: id, title: title, symbol: symbol, part: part, kind: kind, target: target, unit: unit,
                                        quickAdds: quickAdds, ring: ring, category: category, essential: essential,
                                        challenge: challengeRule, availability: suspended ? .suspended : .active, note: note))
        }

        // Morning
        add("teeth-am", "Brush teeth", "mouth", .morning, category: .personalCare)
        add("photo", "Progress photo", "camera", .morning, .photo, ring: .habits, category: .photo, challengeRule: challenge)
        // The physio-approved knee routine (the rehab session in Train), every day. Paused when ill.
        add("rehab", "Knee rehab", "figure.cooldown", .morning, suspended: schedule.type == .illness,
            note: schedule.type == .illness ? "Paused while you're ill." : nil)
        add("breakfast", "Eat breakfast", "cup.and.saucer", .morning, category: .nutrition)
        add("groom", "Shave or trim, get dressed properly", "comb", .morning, category: .personalCare, essential: false)
        if day.weekday == settings.weighInWeekday {
            add("weigh-in", "Weekly weigh-in", "scalemass", .morning, essential: false,
                note: "Weight and body fat, before breakfast. Never a condition of a good day.")
        }

        // Daytime
        let illness = schedule.type == .illness
        add("steps", "Steps", "figure.walk", .daytime, .steps, target: Double(maintain ? targets.steps : level.steps), unit: "steps",
            ring: .move, category: .steps, challengeRule: challenge, suspended: illness,
            note: illness ? "Paused while you're ill." : nil)
        let trainingPaused = schedule.type.suspendsTraining && !challenge
        let minutes = Double(maintain ? targets.exerciseMinutes : level.totalMinutes)
        let trainNote: String? = {
            if trainingPaused { return schedule.type == .illness ? "Paused while you're ill." : "Recovery day: gentle movement only." }
            if challenge { return "Two separate workouts of 45 minutes or more." }
            if !maintain && level.secondMinutes > 0 { return "Optional second session: \(level.secondMinutes) min." }
            return nil
        }()
        if challenge {
            add("exercise", "Two workouts", "figure.strengthtraining.traditional", .daytime, .workouts, target: 2, unit: "workouts",
                ring: .train, category: .exercise, challengeRule: true, note: trainNote)
        } else {
            add("exercise", "Exercise", "figure.strengthtraining.traditional", .daytime, .minutes, target: minutes, unit: "min",
                quickAdds: [15, 30, 45], ring: .train, category: .exercise, challengeRule: false, suspended: trainingPaused,
                note: trainNote)
        }
        let water = Double(challenge ? settings.challengeWaterMl : (maintain ? targets.waterMl : settings.prepWaterMl))
        add("water", "Water", "drop", .daytime, .amount, target: water, unit: "ml", quickAdds: [250, 500, 750],
            ring: .habits, category: .water, challengeRule: challenge, suspended: settings.waterSuspended,
            note: settings.waterSuspended ? "Paused on medical advice." : nil)
        if !away {
            add("lunch", working ? "Packed lunch from home" : "Eat a proper lunch", "takeoutbag.and.cup.and.straw",
                .daytime, category: .nutrition)
        }
        add("reading", "Read", "book", .daytime, .amount, target: Double(maintain ? targets.pages : timeline.readingPages(on: day)), unit: "pages",
            quickAdds: [5, 10], ring: .habits, category: .reading, challengeRule: challenge)

        // Evening
        if !away {
            add("dinner", "Cook dinner", "frying.pan", .evening, category: .nutrition, essential: false)
            add("reset", "Ten-minute house reset", "sparkles", .evening, essential: false)
        }
        if timeline.alcoholFreeCounts(on: day) || (maintain && targets.alcoholFree) {
            add("alcohol", "Alcohol-free today", "wineglass", .evening, ring: .habits, category: .alcoholFree, challengeRule: challenge)
        }
        add("teeth-pm", "Brush teeth", "mouth", .evening, category: .personalCare)
        add("journal", "Journal", "square.and.pencil", .evening, category: .journal, essential: false)
        return list
    }
}

/// What has been recorded against a habit today.
struct HabitProgress: Hashable, Sendable {
    var value: Double
    /// False when Apple Health has nothing for the day yet (as opposed to a confirmed zero).
    var hasData = true
}

/// Rings, points and completion, derived from a day's occurrences and what was recorded. Never stored.
enum Scoring {
    static func fraction(_ occurrence: HabitOccurrence, _ progress: HabitProgress?) -> Double {
        guard let progress, occurrence.target > 0 else { return 0 }
        let raw = progress.value / occurrence.target
        switch occurrence.kind {
        case .check, .photo: return raw >= 1 ? 1 : 0
        case .amount, .steps, .minutes, .workouts: return min(1, max(0, raw))
        }
    }

    static func isDone(_ occurrence: HabitOccurrence, _ progress: HabitProgress?) -> Bool {
        fraction(occurrence, progress) >= 1
    }

    /// 0…1 per ring. Suspended habits don't count either way. Nil when the ring has nothing to count today.
    static func rings(_ occurrences: [HabitOccurrence], _ progress: [String: HabitProgress]) -> [Ring: Double] {
        var result: [Ring: Double] = [:]
        for ring in Ring.allCases {
            let members = occurrences.filter { $0.ring == ring && $0.isCounted }
            guard !members.isEmpty else { continue }
            result[ring] = members.reduce(0) { $0 + fraction($1, progress[$1.id]) } / Double(members.count)
        }
        return result
    }

    struct Points: Hashable, Sendable {
        var byCategory: [PointsCategory: Double]
        /// The most that could be earned today, given what applies.
        var available: Double

        var total: Double { byCategory.values.reduce(0, +) }
        var rounded: Int { Int(total.rounded(.down)) }
    }

    /// Each category is worth its maximum, split evenly across its habits. Binary habits score only when done;
    /// measurable ones score their fraction. Nothing scores past its maximum, and going over a target adds nothing.
    static func points(_ occurrences: [HabitOccurrence], _ progress: [String: HabitProgress]) -> Points {
        var byCategory: [PointsCategory: Double] = [:]
        var available = 0.0
        for category in PointsCategory.allCases {
            let members = occurrences.filter { $0.category == category && $0.isCounted }
            guard !members.isEmpty else { continue }
            available += category.maximum
            let share = members.reduce(0) { $0 + fraction($1, progress[$1.id]) } / Double(members.count)
            byCategory[category] = min(category.maximum, (category.maximum * share * 10).rounded(.down) / 10)
        }
        return Points(byCategory: byCategory, available: min(available, PointsCategory.dailyMaximum))
    }

    /// Share of the day's essential habits done, 0…1.
    static func completion(_ occurrences: [HabitOccurrence], _ progress: [String: HabitProgress]) -> Double {
        let essentials = occurrences.filter { $0.essential && $0.isCounted }
        guard !essentials.isEmpty else { return 1 }
        return essentials.reduce(0) { $0 + fraction($1, progress[$1.id]) } / Double(essentials.count)
    }

    static func remainingEssentials(_ occurrences: [HabitOccurrence], _ progress: [String: HabitProgress]) -> [HabitOccurrence] {
        occurrences.filter { $0.essential && $0.isCounted && !isDone($0, progress[$0.id]) }
    }

    /// Text for what's left, e.g. "3,200 steps to go".
    static func remainingText(_ occurrence: HabitOccurrence, _ progress: HabitProgress?) -> String? {
        guard occurrence.isCounted else { return occurrence.note }
        let value = progress?.value ?? 0
        let left = max(0, occurrence.target - value)
        if left <= 0 { return nil }
        switch occurrence.kind {
        case .steps:
            if progress?.hasData == false { return "No data from Apple Health yet" }
            return "\(Int(left).formatted()) steps to go"
        case .minutes: return "\(Int(left.rounded(.up))) min to go"
        case .workouts: return left <= 1 ? "1 more workout of 45 min" : "\(Int(left)) workouts of 45 min to go"
        case .amount:
            if occurrence.unit == "ml" { return left >= 1000 ? String(format: "%.1f l to go", left / 1000) : "\(Int(left)) ml to go" }
            return "\(Int(left.rounded(.up))) \(occurrence.unit) to go"
        case .check, .photo: return nil
        }
    }
}
