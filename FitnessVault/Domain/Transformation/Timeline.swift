import Foundation

/// Everything in the transformation plan runs on UK time, whatever the phone's time zone.
enum London {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .current
        calendar.locale = Locale(identifier: "en_GB")
        calendar.firstWeekday = 2
        return calendar
    }()

    static func day(_ year: Int, _ month: Int, _ day: Int) -> DayKey { DayKey(year: year, month: month, day: day) }
}

extension DayKey {
    /// 1 is Sunday, 2 Monday … 7 Saturday.
    var weekday: Int { London.calendar.component(.weekday, from: startDate(calendar: London.calendar)) }
    var isWeekend: Bool { weekday == 1 || weekday == 7 }
    /// Monday of this day's week.
    var weekStart: DayKey { adding(days: -((weekday + 5) % 7), calendar: London.calendar) }

    func plus(_ days: Int) -> DayKey { adding(days: days, calendar: London.calendar) }

    /// Whole days from this day to `other` (negative if `other` is earlier). Safe across clock changes.
    func days(to other: DayKey) -> Int {
        London.calendar.dateComponents([.day], from: startDate(calendar: London.calendar),
                                       to: other.startDate(calendar: London.calendar)).day ?? 0
    }

    /// Every day from this one through `last`, inclusive.
    func through(_ last: DayKey) -> [DayKey] {
        guard self <= last else { return [] }
        return (0...days(to: last)).map { plus($0) }
    }

    var shortTitle: String {
        startDate(calendar: London.calendar).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    var longTitle: String {
        startDate(calendar: London.calendar).formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

/// The four modes the app moves through. They share the same habits, rings and projects.
enum TransformationMode: String, Codable, Sendable, CaseIterable {
    case reset, build, execute, maintain

    var title: String {
        switch self {
        case .reset: "Reset"
        case .build: "Build"
        case .execute: "75 Hard"
        case .maintain: "Maintain"
        }
    }
}

/// A preparation phase (or the challenge and maintenance) with its focus.
struct TransformationPhase: Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var start: DayKey
    /// Inclusive. Nil means open-ended.
    var end: DayKey?
    var focus: String

    func contains(_ day: DayKey) -> Bool { day >= start && end.map { day <= $0 } ?? true }
}

/// One step of the movement progression. Configurable defaults, not a medical prescription.
struct ActivityLevel: Hashable, Sendable, Identifiable {
    var index: Int
    var from: DayKey
    var steps: Int
    /// The main daily activity, in minutes.
    var activityMinutes: Int
    /// An optional (before February) or required (during the challenge) second activity.
    var secondMinutes: Int
    var secondRequired: Bool

    var id: Int { index }
    var totalMinutes: Int { activityMinutes + (secondRequired ? secondMinutes : 0) }

    var summary: String {
        let steps = steps.formatted()
        if secondMinutes == 0 { return "\(steps) steps · \(activityMinutes) min" }
        return "\(steps) steps · \(activityMinutes) + \(secondMinutes) min\(secondRequired ? "" : " (optional)")"
    }
}

/// A fixed date on the journey.
struct Milestone: Hashable, Sendable, Identifiable {
    enum Kind: String, Sendable { case deadline, target, challenge, personal }
    var id: String
    var day: DayKey
    var title: String
    var kind: Kind
    var minute: Int? = nil
}

/// The dates the whole plan is built backwards from. Challenge dates follow the (editable) start date.
struct Timeline: Hashable, Sendable {
    static let prepStart = London.day(2026, 12, 11)
    static let laundryTarget = London.day(2026, 12, 21)
    static let awayFrom = London.day(2026, 12, 22)
    static let awayThrough = London.day(2027, 1, 3)
    static let dryJanuary = London.day(2027, 1, 1)
    static let buildStart = London.day(2027, 1, 4)
    static let preferredFinish = London.day(2027, 1, 22)
    static let lifeResetDeadline = London.day(2027, 1, 24)
    static let lloydsStart = London.day(2027, 1, 25)
    static let rehearsalEnd = London.day(2027, 1, 31)
    static let defaultChallengeStart = London.day(2027, 2, 1)
    static let listingPreferred = London.day(2027, 2, 14)
    static let listingDeadline = London.day(2027, 2, 28)
    static let birthday = London.day(2027, 4, 26)
    /// The celebration meal is a personal commitment: it stays on 17 April even if the challenge restarts.
    static let celebrationMeal = London.day(2027, 4, 17)
    static let challengeLength = 75

    var challengeStart: DayKey = Timeline.defaultChallengeStart

    var challengeEnd: DayKey { challengeStart.plus(Self.challengeLength - 1) }
    /// The day after Day 75, when maintenance begins.
    var maintenanceStart: DayKey { challengeEnd.plus(1) }
    var celebration: DayKey { Self.celebrationMeal }
    /// Days of preparation from 10 December to the day before the challenge, inclusive.
    var preparationDays: Int { Self.prepStart.days(to: challengeStart) }

    func challengeDay(_ number: Int) -> DayKey { challengeStart.plus(number - 1) }

    /// 1…75 during the challenge, nil otherwise.
    func challengeDayNumber(on day: DayKey) -> Int? {
        let number = challengeStart.days(to: day) + 1
        return (1...Self.challengeLength).contains(number) ? number : nil
    }

    func mode(on day: DayKey) -> TransformationMode {
        if day > challengeEnd { return .maintain }
        if day >= challengeStart { return .execute }
        if day >= Self.buildStart { return .build }
        return .reset
    }

    var phases: [TransformationPhase] {
        [
            TransformationPhase(id: "clear", title: "Clear the backlog", start: Self.prepStart, end: London.day(2026, 12, 21),
                                focus: "Laundry, decluttering, orders and bookings with long lead times."),
            TransformationPhase(id: "momentum", title: "Keep momentum", start: Self.awayFrom, end: Self.awayThrough,
                                focus: "Away. Keep moving, reading and looking after yourself. Small admin only."),
            TransformationPhase(id: "sprint1", title: "Sprint 1", start: Self.buildStart, end: London.day(2027, 1, 10),
                                focus: "Attic, bedroom and office. Subscriptions and debts. Back to the gym gently."),
            TransformationPhase(id: "sprint2", title: "Sprint 2", start: London.day(2027, 1, 11), end: London.day(2027, 1, 17),
                                focus: "Boiler cover, kitchen, dining room, shower. Joint account and budget. Van panels."),
            TransformationPhase(id: "completion", title: "Completion sprint", start: London.day(2027, 1, 18), end: Self.preferredFinish,
                                focus: "Outdoor work, carpets, deep clean, mattress and curtains. Close every project."),
            TransformationPhase(id: "contingency", title: "Contingency", start: London.day(2027, 1, 23), end: Self.lifeResetDeadline,
                                focus: "Finish anything left, check every definition of done, rest before Lloyds."),
            TransformationPhase(id: "transition", title: "Work transition", start: Self.lloydsStart, end: challengeStart.plus(-1),
                                focus: "Settle into Lloyds, rehearse the 75 Hard day, keep the house tidy."),
            TransformationPhase(id: "challenge", title: "75 Hard", start: challengeStart, end: challengeEnd,
                                focus: "Two workouts, water, ten pages, 12,500 steps, a photo, no alcohol. Every day."),
            TransformationPhase(id: "maintain", title: "Maintain", start: maintenanceStart, end: nil,
                                focus: "Keep what works. Sustainable training, an organised home and life."),
        ]
    }

    func phase(on day: DayKey) -> TransformationPhase {
        phases.first { $0.contains(day) } ?? phases[0]
    }

    /// The movement progression from the plan. Each level is a ceiling: readiness decides whether you move up.
    var levels: [ActivityLevel] {
        [
            ActivityLevel(index: 0, from: Self.prepStart, steps: 7_000, activityMinutes: 20, secondMinutes: 0, secondRequired: false),
            ActivityLevel(index: 1, from: Self.dryJanuary, steps: 8_000, activityMinutes: 30, secondMinutes: 0, secondRequired: false),
            ActivityLevel(index: 2, from: Self.buildStart, steps: 8_500, activityMinutes: 35, secondMinutes: 0, secondRequired: false),
            ActivityLevel(index: 3, from: London.day(2027, 1, 11), steps: 9_500, activityMinutes: 45, secondMinutes: 15, secondRequired: false),
            ActivityLevel(index: 4, from: London.day(2027, 1, 18), steps: 11_000, activityMinutes: 45, secondMinutes: 30, secondRequired: false),
            ActivityLevel(index: 5, from: Self.lloydsStart, steps: 12_500, activityMinutes: 45, secondMinutes: 45, secondRequired: false),
            ActivityLevel(index: 6, from: challengeStart, steps: 12_500, activityMinutes: 45, secondMinutes: 45, secondRequired: true),
            ActivityLevel(index: 7, from: maintenanceStart, steps: 10_000, activityMinutes: 45, secondMinutes: 0, secondRequired: false),
        ]
    }

    /// The level the calendar allows on `day`, before readiness is taken into account.
    func calendarLevel(on day: DayKey) -> ActivityLevel {
        levels.last { $0.from <= day } ?? levels[0]
    }

    /// Pages of reading a day: five in December, ten from January.
    func readingPages(on day: DayKey) -> Int { day < Self.dryJanuary ? 5 : 10 }

    /// Alcohol-free days count from 1 January.
    func alcoholFreeCounts(on day: DayKey) -> Bool { day >= Self.dryJanuary && mode(on: day) != .maintain }

    var milestones: [Milestone] {
        [
            Milestone(id: "laundry", day: Self.laundryTarget, title: "Laundry backlog cleared", kind: .target),
            Milestone(id: "dry", day: Self.dryJanuary, title: "Dry January begins", kind: .target),
            Milestone(id: "preferred", day: Self.preferredFinish, title: "Life Reset finished (preferred)", kind: .target),
            Milestone(id: "deadline", day: Self.lifeResetDeadline, title: "Life Reset deadline", kind: .deadline),
            Milestone(id: "lloyds", day: Self.lloydsStart, title: "Start at Lloyds", kind: .deadline, minute: 9 * 60),
            Milestone(id: "rehearsal", day: Self.rehearsalEnd, title: "Work routine rehearsed", kind: .target),
            Milestone(id: "day1", day: challengeDay(1), title: "75 Hard Day 1", kind: .challenge),
            Milestone(id: "listed", day: Self.listingDeadline, title: "House on the market", kind: .deadline),
            Milestone(id: "day25", day: challengeDay(25), title: "Day 25", kind: .challenge),
            Milestone(id: "day50", day: challengeDay(50), title: "Day 50", kind: .challenge),
            Milestone(id: "day75", day: challengeEnd, title: "Day 75", kind: .challenge),
            Milestone(id: "celebration", day: celebration, title: "Celebration meal with Becky", kind: .personal, minute: 18 * 60),
            Milestone(id: "birthday", day: Self.birthday, title: "33rd birthday", kind: .personal),
        ].sorted { $0.day < $1.day }
    }

    /// What the countdown on Today shows.
    func countdown(on day: DayKey) -> String {
        if day < Self.prepStart {
            let days = day.days(to: Self.prepStart)
            return days == 1 ? "Starts tomorrow" : "Starts in \(days) days"
        }
        if let number = challengeDayNumber(on: day) { return "Day \(number) of \(Self.challengeLength)" }
        if day <= Self.lifeResetDeadline {
            let days = day.days(to: Self.lifeResetDeadline)
            return days == 0 ? "Life Reset deadline today" : "\(days) day\(days == 1 ? "" : "s") to the Life Reset deadline"
        }
        if day < challengeStart {
            let days = day.days(to: challengeStart)
            return "\(days) day\(days == 1 ? "" : "s") to 75 Hard"
        }
        return "Maintenance"
    }

    /// A second, smaller countdown during preparation.
    func secondaryCountdown(on day: DayKey) -> String? {
        guard day <= Self.lifeResetDeadline else { return nil }
        let days = day.days(to: challengeStart)
        return "\(days) days to 75 Hard"
    }
}

/// Decides whether the movement level actually goes up. The calendar sets the ceiling; consistency and
/// symptoms decide whether you get there. One step at a time, never more.
enum ReadinessGate {
    struct Decision: Hashable, Sendable {
        var index: Int
        var reason: String?
    }

    static let threshold = 0.8

    /// - Parameters:
    ///   - calendarIndex: the level the calendar allows today.
    ///   - previousIndex: the level used yesterday, if any.
    ///   - lastWeekCompletion: average Move and Train completion over the last seven days (0…1), if known.
    ///   - knee: the current IT band status.
    ///   - paused: progression paused by hand.
    static func decide(calendarIndex: Int, previousIndex: Int?, lastWeekCompletion: Double?,
                       knee: KneeStatus, paused: Bool) -> Decision {
        guard let previous = previousIndex else { return Decision(index: calendarIndex) }
        // A flare (moderate or worse) drops back to the last tolerated level: one below the calendar's, or lower
        // if you were already being held there. It doesn't keep falling day after day.
        if knee == .flare {
            let index = max(0, min(previous, calendarIndex - 1))
            return Decision(index: min(index, calendarIndex),
                            reason: "Your IT band flared up, so the targets drop back a level until it settles.")
        }
        if calendarIndex <= previous { return Decision(index: calendarIndex) }
        if paused { return Decision(index: previous, reason: "Progression is paused. Staying at this level.") }
        if knee != .settled {
            return Decision(index: previous, reason: "Your IT band isn't settled, so the targets stay where they are.")
        }
        if let completion = lastWeekCompletion, completion < threshold {
            return Decision(index: previous,
                            reason: "Last week was \(Int((completion * 100).rounded()))% complete. Repeat this level before stepping up.")
        }
        return Decision(index: previous + 1)
    }
}
