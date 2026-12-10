import Foundation

/// Which reminders you want, and when. Stored with the rest of the Life state.
struct NotificationPreferences: Codable, Hashable, Sendable {
    var enabled = true
    var morning = true
    var afternoon = true
    var evening = true
    var tasks = true
    var deadlines = true
    var exercise = true
    var weighIn = true
    var weeklyReview = true
    var milestones = true
    /// Minutes after midnight, UK time. Working days and days off differ so the morning one never comes too early.
    var workdayMorningMinute = 7 * 60 + 30
    var dayOffMorningMinute = 8 * 60 + 30
    var eveningMinute = 20 * 60 + 30

    static let earliestMinute = 7 * 60
    static let latestMinute = 21 * 60 + 30

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = NotificationPreferences()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? base.enabled
        morning = try c.decodeIfPresent(Bool.self, forKey: .morning) ?? base.morning
        afternoon = try c.decodeIfPresent(Bool.self, forKey: .afternoon) ?? base.afternoon
        evening = try c.decodeIfPresent(Bool.self, forKey: .evening) ?? base.evening
        tasks = try c.decodeIfPresent(Bool.self, forKey: .tasks) ?? base.tasks
        deadlines = try c.decodeIfPresent(Bool.self, forKey: .deadlines) ?? base.deadlines
        exercise = try c.decodeIfPresent(Bool.self, forKey: .exercise) ?? base.exercise
        weighIn = try c.decodeIfPresent(Bool.self, forKey: .weighIn) ?? base.weighIn
        weeklyReview = try c.decodeIfPresent(Bool.self, forKey: .weeklyReview) ?? base.weeklyReview
        milestones = try c.decodeIfPresent(Bool.self, forKey: .milestones) ?? base.milestones
        workdayMorningMinute = try c.decodeIfPresent(Int.self, forKey: .workdayMorningMinute) ?? base.workdayMorningMinute
        dayOffMorningMinute = try c.decodeIfPresent(Int.self, forKey: .dayOffMorningMinute) ?? base.dayOffMorningMinute
        eveningMinute = try c.decodeIfPresent(Int.self, forKey: .eveningMinute) ?? base.eveningMinute
    }
}

/// Notification categories and actions, shared by the planner and the app's notification handler.
enum ReminderCategory {
    /// Done, Remind me later, Open today's plan.
    static let task = "life.task"
    /// Remind me later, Open.
    static let general = "life.general"
    /// Open the project, Remind me later.
    static let project = "life.project"

    static let doneAction = "life.done"
    static let laterAction = "life.later"
    static let openAction = "life.open"

    static let prefix = "life."
}

/// Plans the day's reminders from what's actually left. Pure, so it's testable; the app schedules the result
/// and re-plans whenever something changes, which removes reminders for things you've already done.
/// iOS decides exact delivery, so nothing here promises a time.
enum ReminderPlanner {
    struct Day: Sendable {
        var day: DayKey
        var type: DayType
        /// Essential habits not yet done, in the order they come in the day, with the part of the day.
        var essentialsLeft: [(title: String, part: DayPart)]
        var essentialsTotal: Int
        /// The first planned project task that isn't done.
        var task: ProjectTask?
        /// Shown as e.g. "1 more workout of 45 min", when exercise isn't done.
        var workoutsLeft: String?
        var weighInDue: Bool
        var challengeDay: Int?
        var reviewDue: Bool
        /// The most pressing project risk, with a practical next step.
        var risk: (project: ProjectID, message: String)?
        /// Days to the preferred Life Reset finish, when it's close.
        var daysToPreferredFinish: Int?
    }

    struct Input: Sendable {
        var now: Date
        var preferences: NotificationPreferences
        /// Today, then tomorrow.
        var days: [Day]
    }

    static func plan(_ input: Input) -> [PlannedNotification] {
        let prefs = input.preferences
        guard prefs.enabled else { return [] }
        var result: [PlannedNotification] = []
        for (index, day) in input.days.enumerated() {
            let isToday = index == 0
            func at(_ minute: Int) -> Date {
                let clamped = min(max(minute, NotificationPreferences.earliestMinute), NotificationPreferences.latestMinute)
                return day.day.startDate(calendar: London.calendar).addingTimeInterval(TimeInterval(clamped * 60))
            }
            func add(_ kind: String, _ minute: Int, _ body: String, category: String = ReminderCategory.general,
                     info: [String: String] = [:], discreet: Bool = false) {
                let date = at(minute)
                guard date > input.now else { return }
                var userInfo = info
                if userInfo["url"] == nil { userInfo["url"] = "seventyfivehard://today" }
                result.append(PlannedNotification(id: "\(ReminderCategory.prefix)\(kind).\(day.day)", date: date, body: body,
                                                  isDiscreet: discreet, category: category, userInfo: userInfo))
            }
            // Nothing on a sick day except what you'd want to know: no nudges to do more.
            let ill = day.type == .illness
            let workday = day.type == .office || day.type == .workFromHome
            let morning = workday ? prefs.workdayMorningMinute : prefs.dayOffMorningMinute

            if prefs.milestones, let number = day.challengeDay, let line = milestoneLine(number) {
                add("milestone", morning - 5, line)
            }
            if prefs.weighIn && day.weighInDue && !ill {
                add("weigh-in", morning - 10, "Weekly weigh-in this morning: before breakfast, same scales as last time.",
                    info: ["url": "seventyfivehard://weigh-in"])
            }
            if prefs.morning && !ill {
                add("morning", morning, morningLine(day))
            }
            if prefs.deadlines && !ill, let body = deadlineLine(day) {
                let project = day.risk?.project.rawValue ?? ""
                add("deadline", morning + 120, body, category: ReminderCategory.project,
                    info: ["url": "seventyfivehard://life", "project": project])
            }
            if prefs.tasks && !ill, let task = day.task {
                add("task", workday ? 12 * 60 + 15 : 10 * 60, taskLine(task), category: ReminderCategory.task,
                    info: ["task": task.id])
            }
            // The rest depend on what's left, which is only known for today.
            guard isToday, !ill else { continue }
            let beforeEvening = day.essentialsLeft.filter { $0.part != .evening }.map(\.title)
            if prefs.afternoon && !beforeEvening.isEmpty {
                add("afternoon", 15 * 60, "\(count(beforeEvening.count)) left before this evening: \(list(beforeEvening)).")
            }
            if prefs.exercise, let workouts = day.workoutsLeft {
                add("exercise", 17 * 60 + 30, "Still to do today: \(workouts). A brisk walk counts.")
            }
            if prefs.evening {
                let left = day.essentialsLeft.map(\.title)
                if !left.isEmpty {
                    add("evening", prefs.eveningMinute, "\(count(left.count)) left today: \(list(left)).")
                }
            }
            if prefs.weeklyReview && day.reviewDue && day.day.weekday == 1 {
                add("review", 18 * 60 + 30, "Your Sunday review takes five minutes: how the week went, and what to change for the next one.",
                    info: ["url": "seventyfivehard://review"])
            }
        }
        return result
    }

    // MARK: Wording: direct, supportive, never a telling-off.

    static func count(_ n: Int) -> String {
        switch n {
        case 1: "One thing"
        case 2: "Two things"
        case 3: "Three things"
        default: "\(n) things"
        }
    }

    static func list(_ titles: [String]) -> String {
        let lower = titles.map { $0.prefix(1).lowercased() + $0.dropFirst() }
        if lower.count <= 3 { return lower.joined(separator: ", ") }
        return lower.prefix(3).joined(separator: ", ") + " and \(lower.count - 3) more"
    }

    static func morningLine(_ day: Day) -> String {
        var line = day.essentialsTotal == 1 ? "One essential today." : "\(day.essentialsTotal) essentials today."
        if let first = day.essentialsLeft.first?.title {
            line += " Start with \(first.prefix(1).lowercased() + first.dropFirst())."
        }
        if let task = day.task {
            line += task.project == .finances ? " There's a finances task planned." : " Planned: \(task.title.lowercased())."
        }
        return line
    }

    /// Finance task titles stay off the Lock Screen.
    static func taskLine(_ task: ProjectTask) -> String {
        switch task.project {
        case .finances: return "Today's finances task is ready when you are."
        case .house: return "Today's house task is ready when you are: \(task.title.lowercased())."
        case .van: return "Today's van task is ready when you are: \(task.title.lowercased())."
        default: return "Today's task is ready when you are: \(task.title.lowercased())."
        }
    }

    static func deadlineLine(_ day: Day) -> String? {
        if let risk = day.risk { return risk.message }
        if let days = day.daysToPreferredFinish, (1...3).contains(days) {
            let word = days == 1 ? "One day" : (days == 2 ? "Two days" : "Three days")
            let next = day.task.map { $0.project == .finances ? " Next: today's finances task." : " Next: \($0.title.lowercased())." } ?? ""
            return "\(word) to the preferred Life Reset finish.\(next)"
        }
        return nil
    }

    static func milestoneLine(_ number: Int) -> String? {
        switch number {
        case 1: "Day 1 of 75. Everything you set up since December is ready."
        case 25: "Day 25 of 75. A third of the way, every day complete."
        case 50: "Day 50 of 75. Two thirds done."
        case 75: "Day 75. Finish today and it's done."
        default: nil
        }
    }

    /// A short, practical line for a project that needs attention, from its forecast.
    static func riskMessage(_ forecast: ProjectForecast, title: String) -> String? {
        switch forecast.status {
        case .atRisk, .offTrack, .blocked:
            guard let recommendation = forecast.recommendation else { return nil }
            let lead = forecast.status == .offTrack ? "\(title) won't finish by the deadline at this rate." : "\(title) is at risk."
            return "\(lead) \(recommendation)"
        case .waiting:
            guard let first = forecast.waitingOn.first else { return nil }
            return "\(title): waiting on \(first.lowercased()). Chase it today if there's no date yet."
        case .done, .onTrack:
            return nil
        }
    }
}
