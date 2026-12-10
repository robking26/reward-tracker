import Foundation

/// The six personal 75 Hard rules. These are your configured rules, not a claim to reproduce the official programme.
enum ChallengeRule: String, Codable, Sendable, CaseIterable, Identifiable {
    case workouts, water, reading, alcohol, steps, photo

    var id: String { rawValue }

    /// The habit that records it.
    var habitID: String {
        switch self {
        case .workouts: "exercise"
        case .water: "water"
        case .reading: "reading"
        case .alcohol: "alcohol"
        case .steps: "steps"
        case .photo: "photo"
        }
    }

    var title: String {
        switch self {
        case .workouts: "Two workouts of 45 minutes"
        case .water: "Water target"
        case .reading: "Ten pages"
        case .alcohol: "No alcohol"
        case .steps: "12,500 steps"
        case .photo: "Progress photo"
        }
    }

    var shortTitle: String {
        switch self {
        case .workouts: "workouts"
        case .water: "water"
        case .reading: "reading"
        case .alcohol: "alcohol-free"
        case .steps: "steps"
        case .photo: "photo"
        }
    }

    init?(habitID: String) {
        guard let rule = Self.allCases.first(where: { $0.habitID == habitID }) else { return nil }
        self = rule
    }
}

/// Where a challenge day has got to.
enum ChallengeDayState: String, Codable, Sendable {
    case upcoming, inProgress, awaitingReview, completed, incomplete, interrupted

    var title: String {
        switch self {
        case .upcoming: "Upcoming"
        case .inProgress: "In progress"
        case .awaitingReview: "Awaiting review"
        case .completed: "Complete"
        case .incomplete: "Incomplete"
        case .interrupted: "Paused for health"
        }
    }
}

/// One run at the 75 days. Restarting starts a new attempt; every earlier record stays.
struct ChallengeAttempt: Codable, Hashable, Sendable, Identifiable {
    enum Ending: String, Codable, Sendable {
        /// You chose to start again from Day 1.
        case restarted
        /// All 75 days done.
        case finished
    }

    var id: UUID = UUID()
    var start: DayKey
    /// The first day of a personal modified plan, if you chose to continue after a missed or paused day.
    var modifiedFrom: DayKey?
    /// Days you confirmed early (before 10:00 the next day), `yyyy-MM-dd`.
    var confirmed: Set<String> = []
    /// Rules you corrected for a logging or sync error, by day.
    var corrections: [String: Set<ChallengeRule>] = [:]
    /// Days paused for illness, injury or medical advice.
    var health: Set<String> = []
    var endedOn: DayKey?
    var ending: Ending?

    init(start: DayKey) {
        self.start = start
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        start = try c.decode(DayKey.self, forKey: .start)
        modifiedFrom = try c.decodeIfPresent(DayKey.self, forKey: .modifiedFrom)
        confirmed = try c.decodeIfPresent(Set<String>.self, forKey: .confirmed) ?? []
        corrections = try c.decodeIfPresent([String: Set<ChallengeRule>].self, forKey: .corrections) ?? [:]
        health = try c.decodeIfPresent(Set<String>.self, forKey: .health) ?? []
        endedOn = try c.decodeIfPresent(DayKey.self, forKey: .endedOn)
        ending = try c.decodeIfPresent(Ending.self, forKey: .ending)
    }

    var end: DayKey { start.plus(Timeline.challengeLength - 1) }
    var isModified: Bool { modifiedFrom != nil }

    func number(of day: DayKey) -> Int? {
        let number = start.days(to: day) + 1
        return (1...Timeline.challengeLength).contains(number) ? number : nil
    }
}

/// Every attempt, oldest first. The last one without an ending is current.
struct ChallengeHistory: Codable, Hashable, Sendable {
    var attempts: [ChallengeAttempt] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        attempts = try c.decodeIfPresent([ChallengeAttempt].self, forKey: .attempts) ?? []
    }

    /// The attempt in play, created from the planned start date if there isn't one yet.
    func current(plannedStart: DayKey) -> ChallengeAttempt {
        if let last = attempts.last, last.ending == nil { return last }
        if let last = attempts.last, last.ending == .finished { return last }
        return ChallengeAttempt(start: plannedStart)
    }

    mutating func update(plannedStart: DayKey, _ change: (inout ChallengeAttempt) -> Void) {
        var attempt = current(plannedStart: plannedStart)
        change(&attempt)
        if let index = attempts.firstIndex(where: { $0.id == attempt.id }) {
            attempts[index] = attempt
        } else {
            attempts.append(attempt)
        }
    }

    /// Ends the current attempt and starts a new one. Day 75 moves with it.
    mutating func restart(plannedStart: DayKey, on day: DayKey, newStart: DayKey) {
        update(plannedStart: plannedStart) {
            $0.endedOn = day
            $0.ending = .restarted
        }
        attempts.append(ChallengeAttempt(start: newStart))
    }
}

/// Decides each challenge day from what was recorded. Pure, so the rules are testable with a fixed clock.
enum ChallengeRules {
    /// A day stays open for late Apple Health data until this time the next morning, unless you confirm it sooner.
    static let reviewHour = 10

    /// What was recorded for one rule on one day.
    enum Requirement: Hashable, Sendable {
        case met
        case notMet
        /// Paused on medical advice (water): recorded as such, and doesn't fail the day.
        case suspended
    }

    struct DayResult: Hashable, Sendable {
        var day: DayKey
        var number: Int
        var state: ChallengeDayState
        /// Rules not met yet (in progress or awaiting review) or missed (incomplete).
        var missing: [ChallengeRule]
        var corrected: [ChallengeRule]
        var suspended: [ChallengeRule]
    }

    static func reviewDeadline(for day: DayKey) -> Date {
        day.plus(1).startDate(calendar: London.calendar).addingTimeInterval(TimeInterval(reviewHour * 3_600))
    }

    static func evaluate(day: DayKey, attempt: ChallengeAttempt, requirements: [ChallengeRule: Requirement],
                         now: Date) -> DayResult? {
        guard let number = attempt.number(of: day) else { return nil }
        let key = day.description
        let today = DayKey(now, calendar: London.calendar)
        let corrected = Set(attempt.corrections[key] ?? [])
        var missing: [ChallengeRule] = []
        var suspended: [ChallengeRule] = []
        for rule in ChallengeRule.allCases {
            switch requirements[rule] ?? .notMet {
            case .met: break
            case .suspended: suspended.append(rule)
            case .notMet where corrected.contains(rule): break
            case .notMet: missing.append(rule)
            }
        }
        let correctedList = ChallengeRule.allCases.filter { corrected.contains($0) && requirements[$0] == .notMet }
        func result(_ state: ChallengeDayState) -> DayResult {
            DayResult(day: day, number: number, state: state, missing: missing, corrected: correctedList, suspended: suspended)
        }
        if let ended = attempt.endedOn, day > ended { return nil }
        if day > today { return result(.upcoming) }
        if attempt.health.contains(key) { return result(.interrupted) }
        // Everything met reads as complete straight away; there's no need to wait for midnight.
        if missing.isEmpty { return result(.completed) }
        if day == today { return result(.inProgress) }
        if now < reviewDeadline(for: day) && !attempt.confirmed.contains(key) { return result(.awaitingReview) }
        return result(.incomplete)
    }

    /// Whether the attempt is still 75 uninterrupted days under the original rules, so far.
    static func isUninterrupted(_ attempt: ChallengeAttempt, results: [DayResult]) -> Bool {
        !attempt.isModified && !results.contains { $0.state == .incomplete || $0.state == .interrupted }
    }

    /// The first day that needs a decision: missed and not yet followed by a modified plan.
    static func needsDecision(_ attempt: ChallengeAttempt, results: [DayResult]) -> DayResult? {
        results.first { result in
            guard result.state == .incomplete || result.state == .interrupted else { return false }
            if let from = attempt.modifiedFrom, from <= result.day.plus(1) { return false }
            return true
        }
    }

    /// One plain line about a day, e.g. "Day 12 · missed: steps, water".
    static func line(_ result: DayResult) -> String {
        switch result.state {
        case .incomplete:
            return "Day \(result.number) · missed: \(result.missing.map(\.shortTitle).joined(separator: ", "))"
        case .awaitingReview:
            return "Day \(result.number) · waiting for: \(result.missing.map(\.shortTitle).joined(separator: ", "))"
        default:
            return "Day \(result.number) · \(result.state.title.lowercased())"
        }
    }
}

/// Totals for the Day 75 screen and the Life Reset summary.
struct JourneyTotals: Hashable, Sendable {
    var days = 0
    var completeDays = 0
    var workouts = 0
    var steps = 0
    var distanceKm = 0.0
    var pages = 0
    var alcoholFreeDays = 0
    var photos = 0
    var averageCompletion = 0.0
    var weightChangeKg: Double?

    /// Consistency in words, without judging the number.
    var consistencyLine: String {
        guard days > 0 else { return "Nothing recorded yet." }
        return "\(completeDays) of \(days) days had every essential done (\(Int((averageCompletion * 100).rounded()))% on average)."
    }
}

/// A mandatory project that isn't done, for the honest Life Reset summary.
struct OutstandingProject: Hashable, Sendable, Identifiable {
    var title: String
    var detail: String
    var id: String { title }
}

/// Maintenance targets after Day 75: sustainable, and yours to change as life changes.
struct MaintenanceTargets: Codable, Hashable, Sendable {
    var steps = 10_000
    var exerciseMinutes = 45
    var waterMl = 2_500
    var pages = 10
    var alcoholFree = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = MaintenanceTargets()
        steps = try c.decodeIfPresent(Int.self, forKey: .steps) ?? base.steps
        exerciseMinutes = try c.decodeIfPresent(Int.self, forKey: .exerciseMinutes) ?? base.exerciseMinutes
        waterMl = try c.decodeIfPresent(Int.self, forKey: .waterMl) ?? base.waterMl
        pages = try c.decodeIfPresent(Int.self, forKey: .pages) ?? base.pages
        alcoholFree = try c.decodeIfPresent(Bool.self, forKey: .alcoholFree) ?? base.alcoholFree
    }
}

/// The checklist before a viewing, once the house is live.
enum ViewingPrep {
    struct Item: Hashable, Sendable, Identifiable {
        var id: String
        var title: String
    }

    static let items: [Item] = [
        Item(id: "tidy", title: "Ten-minute tidy of every room"),
        Item(id: "surfaces", title: "Clear kitchen and bathroom surfaces"),
        Item(id: "beds", title: "Make the beds"),
        Item(id: "bins", title: "Empty the bins"),
        Item(id: "laundry", title: "Laundry put away, nothing drying"),
        Item(id: "air", title: "Open windows for ten minutes"),
        Item(id: "lights", title: "Lights on, curtains open"),
        Item(id: "outside", title: "Front path clear"),
        Item(id: "valuables", title: "Valuables and paperwork out of sight"),
    ]
}
