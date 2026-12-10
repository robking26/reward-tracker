import Foundation

// MARK: - Workouts from every source, merged (75 Hard: two separate workouts of 45 minutes)

enum WorkoutKind: String, Codable, CaseIterable, Sendable {
    case walk, swim, strength, run, cycle, rehab, other

    var title: String {
        switch self {
        case .walk: "Walk"
        case .swim: "Swim"
        case .strength: "Strength"
        case .run: "Run"
        case .cycle: "Cycle"
        case .rehab: "Rehab"
        case .other: "Workout"
        }
    }

    var symbol: String {
        switch self {
        case .walk: "figure.walk"
        case .swim: "figure.pool.swim"
        case .strength: "dumbbell"
        case .run: "figure.run"
        case .cycle: "figure.outdoor.cycle"
        case .rehab: "figure.cooldown"
        case .other: "figure.mixed.cardio"
        }
    }
}

enum WorkoutSource: String, Codable, Sendable {
    /// Recorded by the Apple Watch, iPhone or another app, read from Apple Health.
    case health
    /// A gym session logged in this app.
    case gym
    case couchTo5K
    case swimLog
    /// Typed in by hand (for example, a walk without the Watch).
    case manual

    var title: String {
        switch self {
        case .health: "Apple Health"
        case .gym: "Gym log"
        case .couchTo5K: "Couch to 5K"
        case .swimLog: "Swim log"
        case .manual: "Added by hand"
        }
    }
}

struct WorkoutEntry: Hashable, Codable, Sendable, Identifiable {
    var id: String
    var kind: WorkoutKind
    var start: Date
    var end: Date
    var source: WorkoutSource
    var title: String

    var minutes: Double { max(0, end.timeIntervalSince(start) / 60) }

    func overlaps(_ other: WorkoutEntry) -> Bool { start < other.end && other.start < end }
}

enum WorkoutMerge {
    /// Two records of the same kind that start and end within five minutes of each other are the same workout.
    static let tolerance: TimeInterval = 5 * 60
    static let challengeMinimumMinutes: Double = 45

    static func isDuplicate(_ a: WorkoutEntry, _ b: WorkoutEntry) -> Bool {
        a.kind == b.kind && abs(a.start.timeIntervalSince(b.start)) <= tolerance && abs(a.end.timeIntervalSince(b.end)) <= tolerance
    }

    /// One record per real workout, oldest first. Apple Health's copy wins, as it has the measured times.
    static func merge(_ entries: [WorkoutEntry]) -> [WorkoutEntry] {
        let ordered = entries.sorted { lhs, rhs in
            if (lhs.source == .health) != (rhs.source == .health) { return lhs.source == .health }
            return lhs.start < rhs.start
        }
        var kept: [WorkoutEntry] = []
        for entry in ordered where entry.end > entry.start {
            if kept.contains(where: { $0.id == entry.id || isDuplicate($0, entry) }) { continue }
            kept.append(entry)
        }
        return kept.sorted { $0.start < $1.start }
    }

    /// The workouts that count towards the challenge: at least 45 minutes each and not overlapping one another.
    /// Chooses the most that fit (earliest finish first), so overlapping records never count twice and a single
    /// 90-minute workout counts once.
    static func qualifying(_ entries: [WorkoutEntry], minimumMinutes: Double = challengeMinimumMinutes) -> [WorkoutEntry] {
        let candidates = merge(entries).filter { $0.minutes >= minimumMinutes }.sorted { $0.end < $1.end }
        var chosen: [WorkoutEntry] = []
        for entry in candidates where chosen.allSatisfy({ !$0.overlaps(entry) }) {
            chosen.append(entry)
        }
        return chosen
    }

    /// Minutes covered by any workout, counting overlapping time once.
    static func activeMinutes(_ entries: [WorkoutEntry]) -> Double {
        let sorted = merge(entries).sorted { $0.start < $1.start }
        var total: TimeInterval = 0
        var current: (start: Date, end: Date)?
        for entry in sorted {
            if let range = current, entry.start <= range.end {
                current = (range.start, max(range.end, entry.end))
            } else {
                if let range = current { total += range.end.timeIntervalSince(range.start) }
                current = (entry.start, entry.end)
            }
        }
        if let range = current { total += range.end.timeIntervalSince(range.start) }
        return total / 60
    }
}

// MARK: - Discomfort (the simple IT band check-in)

enum Discomfort: String, Codable, CaseIterable, Comparable, Sendable {
    case none, mild, moderate, significant

    static func < (lhs: Discomfort, rhs: Discomfort) -> Bool { lhs.rank < rhs.rank }

    private var rank: Int {
        switch self {
        case .none: 0
        case .mild: 1
        case .moderate: 2
        case .significant: 3
        }
    }

    var title: String {
        switch self {
        case .none: "No discomfort"
        case .mild: "Mild"
        case .moderate: "Moderate"
        case .significant: "Significant"
        }
    }

    /// A typical 0–10 score for the level, used when only the level is given.
    var typicalScore: Int {
        switch self {
        case .none: 0
        case .mild: 2
        case .moderate: 4
        case .significant: 7
        }
    }

    /// Matches the existing knee rules: 3 or more holds progression, 6 or more is a flare.
    init(score: Int) {
        switch score {
        case ...0: self = .none
        case 1...2: self = .mild
        case 3...5: self = .moderate
        default: self = .significant
        }
    }
}

// MARK: - Couch to 5K (NHS nine-week programme)

struct RunInterval: Hashable, Codable, Sendable {
    var running: Bool
    var seconds: Int
}

enum CouchTo5K {
    static let weeks = 9
    static let runsPerWeek = 3
    /// Five minutes' brisk walking before every run, and the same to cool down.
    static let warmUpSeconds = 300

    private static func run(_ seconds: Int) -> RunInterval { RunInterval(running: true, seconds: seconds) }
    private static func walk(_ seconds: Int) -> RunInterval { RunInterval(running: false, seconds: seconds) }

    private static func repeated(_ times: Int, _ pattern: [RunInterval]) -> [RunInterval] {
        Array((0..<times).map { _ in pattern }.joined())
    }

    /// The intervals for one run, without the warm-up and cool-down.
    static func intervals(week: Int, run number: Int) -> [RunInterval] {
        switch week {
        case 1: return repeated(8, [run(60), walk(90)])
        case 2: return repeated(6, [run(90), walk(120)])
        case 3: return repeated(2, [run(90), walk(90), run(180), walk(180)])
        case 4: return [run(180), walk(90), run(300), walk(150), run(180), walk(90), run(300)]
        case 5:
            switch number {
            case 1: return Array(repeated(3, [run(300), walk(180)]).dropLast())
            case 2: return [run(480), walk(300), run(480)]
            default: return [run(1_200)]
            }
        case 6:
            switch number {
            case 1: return [run(300), walk(180), run(480), walk(180), run(300)]
            case 2: return [run(600), walk(180), run(600)]
            default: return [run(1_500)]
            }
        case 7: return [run(1_500)]
        case 8: return [run(1_680)]
        default: return [run(1_800)]
        }
    }

    static func totalMinutes(week: Int, run number: Int) -> Int {
        let seconds = intervals(week: week, run: number).reduce(0) { $0 + $1.seconds } + 2 * warmUpSeconds
        return Int((Double(seconds) / 60).rounded())
    }

    static func summary(week: Int, run number: Int) -> String {
        let parts = intervals(week: week, run: number)
        let running = parts.filter(\.running).reduce(0) { $0 + $1.seconds }
        func time(_ seconds: Int) -> String {
            seconds % 60 == 0 ? "\(seconds / 60) min" : "\(seconds / 60) min \(seconds % 60) s"
        }
        if parts.count == 1 { return "\(time(running)) continuous run" }
        let blocks = parts.filter(\.running).count
        return "\(blocks) runs, \(time(running)) running in total"
    }
}

enum RunOutcome: String, Codable, Sendable {
    case completed
    /// Stopped early. Doesn't count towards the week.
    case partial
    /// Swapped for a low-impact session (swim, bike, cross-trainer). Kind to the IT band; doesn't count as a run.
    case substituted
}

struct RunLogEntry: Hashable, Codable, Sendable, Identifiable {
    var id = UUID()
    var date: Date
    var week: Int
    var run: Int
    var outcome: RunOutcome
    var before: Discomfort
    var after: Discomfort
    var minutes: Int
    var substitute: WorkoutKind?
    var note: String?
}

struct CouchTo5KState: Hashable, Codable, Sendable {
    /// Week 1 is done (it was hard); Week 2 is next, subject to symptoms and your physio.
    var week = 2
    var weekStarted: Date?
    var completedWeeks: [Int] = [1]
    var log: [RunLogEntry] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        week = try c.decodeIfPresent(Int.self, forKey: .week) ?? 2
        weekStarted = try c.decodeIfPresent(Date.self, forKey: .weekStarted)
        completedWeeks = try c.decodeIfPresent([Int].self, forKey: .completedWeeks) ?? [1]
        log = try c.decodeIfPresent([RunLogEntry].self, forKey: .log) ?? []
    }

    /// Runs completed in the current attempt at this week.
    var runsThisWeek: [RunLogEntry] {
        log.filter { $0.week == week && $0.outcome == .completed && $0.date >= (weekStarted ?? .distantPast) }
    }

    var nextRun: Int { min(CouchTo5K.runsPerWeek, runsThisWeek.count + 1) }
    var isWeekComplete: Bool { runsThisWeek.count >= CouchTo5K.runsPerWeek }
    var isProgrammeComplete: Bool { completedWeeks.contains(CouchTo5K.weeks) }
}

enum CouchTo5KRules {
    enum Readiness: Hashable, Sendable {
        case ready(run: Int)
        /// Runs need a rest day in between.
        case restDay(next: DayKey)
        /// The IT band says not today. Swap for something low-impact.
        case paused(reason: String)
        /// Three runs done this week: choose whether to move on or repeat it.
        case weekComplete(canAdvance: Bool, reason: String)
        case finished
    }

    static func readiness(_ state: CouchTo5KState, knee: KneeStatus, today: DayKey, calendar: Calendar = London.calendar) -> Readiness {
        if state.isProgrammeComplete { return .finished }
        if state.isWeekComplete {
            let advance = canAdvance(state)
            return .weekComplete(canAdvance: advance.0, reason: advance.1)
        }
        if knee != .settled {
            return .paused(reason: "Your IT band isn't settled. Swap today's run for a swim or a walk, and don't run through pain.")
        }
        if let last = state.log.filter({ $0.outcome != .substituted }).map(\.date).max() {
            let lastDay = DayKey(last, calendar: calendar)
            if lastDay.days(to: today) < 2 {
                if let recent = state.log.last, recent.after >= .moderate {
                    return .paused(reason: "The last run left moderate discomfort. Rest it, and see your physio if it doesn't settle.")
                }
                return .restDay(next: lastDay.plus(2))
            }
        }
        if let recent = state.log.last, recent.after >= .moderate {
            return .paused(reason: "The last run left moderate discomfort. Try a low-impact session instead until it settles.")
        }
        return .ready(run: state.nextRun)
    }

    /// Never just because a week has passed: only after three runs that didn't make the IT band worse.
    static func canAdvance(_ state: CouchTo5KState) -> (Bool, String) {
        let runs = state.runsThisWeek
        guard runs.count >= CouchTo5K.runsPerWeek else {
            return (false, "\(CouchTo5K.runsPerWeek - runs.count) runs left this week.")
        }
        if runs.contains(where: { $0.after >= .moderate || $0.after > $0.before }) {
            return (false, "At least one run made the IT band worse. Repeat this week; there's no deadline.")
        }
        return (true, "Three comfortable runs. Move on to Week \(state.week + 1), or repeat this one if it felt hard.")
    }

    static func advance(_ state: inout CouchTo5KState, now: Date) {
        if !state.completedWeeks.contains(state.week) { state.completedWeeks.append(state.week) }
        state.week = min(CouchTo5K.weeks, state.week + 1)
        state.weekStarted = now
        if state.completedWeeks.contains(CouchTo5K.weeks) { state.week = CouchTo5K.weeks }
    }

    static func repeatWeek(_ state: inout CouchTo5KState, now: Date) {
        state.weekStarted = now
    }

    static func goBack(_ state: inout CouchTo5KState, now: Date) {
        state.week = max(1, state.week - 1)
        state.weekStarted = now
    }
}

// MARK: - Rehabilitation (only what your physio gives you)

struct RehabExercise: Hashable, Codable, Sendable, Identifiable {
    var id = UUID()
    var name: String
    var instructions: String = ""
    var sets: Int?
    var reps: Int?
    var holdSeconds: Int?
    /// Times a week: 7 is daily, 14 is twice a day.
    var timesPerWeek: Int = 7
    var mediaURL: String?
    var notes: String = ""
    var archived = false

    var dosage: String {
        var parts: [String] = []
        switch (sets, reps) {
        case let (sets?, reps?): parts.append("\(sets) × \(reps)")
        case let (nil, reps?): parts.append("\(reps) reps")
        case let (sets?, nil): parts.append("\(sets) sets")
        default: break
        }
        if let holdSeconds, holdSeconds > 0 { parts.append("\(holdSeconds) s hold") }
        parts.append(RehabRules.frequencyText(timesPerWeek))
        return parts.joined(separator: " · ")
    }
}

struct RehabCompletion: Hashable, Codable, Sendable {
    var exerciseID: UUID
    var day: String
    var at: Date
}

enum RehabRules {
    static func frequencyText(_ timesPerWeek: Int) -> String {
        switch timesPerWeek {
        case 14: "twice a day"
        case 7: "daily"
        case 1: "once a week"
        default: "\(timesPerWeek)× a week"
        }
    }

    static func doneCount(_ exercise: RehabExercise, on day: DayKey, _ completions: [RehabCompletion]) -> Int {
        completions.filter { $0.exerciseID == exercise.id && $0.day == day.description }.count
    }

    /// Whether an exercise still needs doing today.
    static func isDue(_ exercise: RehabExercise, on day: DayKey, _ completions: [RehabCompletion]) -> Bool {
        guard !exercise.archived else { return false }
        let today = doneCount(exercise, on: day, completions)
        if exercise.timesPerWeek >= 7 { return today < max(1, exercise.timesPerWeek / 7) }
        guard today == 0 else { return false }
        let week = Set(day.weekStart.through(day).map(\.description))
        let thisWeek = completions.filter { $0.exerciseID == exercise.id && week.contains($0.day) }.count
        return thisWeek < exercise.timesPerWeek
    }

    static func due(_ exercises: [RehabExercise], on day: DayKey, _ completions: [RehabCompletion]) -> [RehabExercise] {
        exercises.filter { isDue($0, on: day, completions) }
    }
}

// MARK: - Swims you log yourself

struct SwimLogEntry: Hashable, Codable, Sendable, Identifiable {
    var id = UUID()
    var date: Date
    /// Elapsed time, including rests.
    var minutes: Int
    var poolLength: Int = 25
    var lengths: Int
    var restCount: Int = 0
    var pullBuoy = false
    /// Perceived effort, 1–10.
    var effort: Int = 5
    var note: String = ""

    var metres: Int { poolLength * lengths }
}

/// A workout typed in by hand, such as a walk without the Watch.
struct ManualWorkout: Hashable, Codable, Sendable, Identifiable {
    var id = UUID()
    var kind: WorkoutKind
    var start: Date
    var minutes: Int
    var note: String = ""
}

/// Everything the Train tab stores beyond gym sessions and IT band check-ins.
struct TrainLog: Hashable, Codable, Sendable {
    var couchTo5K = CouchTo5KState()
    var rehab: [RehabExercise] = []
    var rehabDone: [RehabCompletion] = []
    var swims: [SwimLogEntry] = []
    var manual: [ManualWorkout] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        couchTo5K = try c.decodeIfPresent(CouchTo5KState.self, forKey: .couchTo5K) ?? CouchTo5KState()
        rehab = try c.decodeIfPresent([RehabExercise].self, forKey: .rehab) ?? []
        rehabDone = try c.decodeIfPresent([RehabCompletion].self, forKey: .rehabDone) ?? []
        swims = try c.decodeIfPresent([SwimLogEntry].self, forKey: .swims) ?? []
        manual = try c.decodeIfPresent([ManualWorkout].self, forKey: .manual) ?? []
    }

    /// The workouts this log adds for a day, ready to merge with Apple Health and the gym log.
    func workouts(on day: DayKey, calendar: Calendar = London.calendar) -> [WorkoutEntry] {
        func onDay(_ date: Date) -> Bool { DayKey(date, calendar: calendar) == day }
        var list: [WorkoutEntry] = []
        for run in couchTo5K.log where onDay(run.date) && run.minutes > 0 {
            let kind: WorkoutKind = run.outcome == .substituted ? (run.substitute ?? .other) : .run
            let title = run.outcome == .substituted ? "Instead of C25K run" : "C25K Week \(run.week), Run \(run.run)"
            list.append(WorkoutEntry(id: "c25k-\(run.id)", kind: kind, start: run.date.addingTimeInterval(-Double(run.minutes) * 60),
                                     end: run.date, source: .couchTo5K, title: title))
        }
        for swim in swims where onDay(swim.date) && swim.minutes > 0 {
            list.append(WorkoutEntry(id: "swim-\(swim.id)", kind: .swim, start: swim.date.addingTimeInterval(-Double(swim.minutes) * 60),
                                     end: swim.date, source: .swimLog, title: "Swim, \(swim.metres) m"))
        }
        for item in manual where onDay(item.start) && item.minutes > 0 {
            list.append(WorkoutEntry(id: "manual-\(item.id)", kind: item.kind, start: item.start,
                                     end: item.start.addingTimeInterval(Double(item.minutes) * 60), source: .manual, title: item.kind.title))
        }
        return list
    }
}
