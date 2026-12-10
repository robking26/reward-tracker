import Foundation

/// The base shape of a day. Commitments sit on top as overlays.
enum DayType: String, Codable, Sendable, CaseIterable, Identifiable {
    case annualLeave, workFromHome, office, weekend, away, recovery, illness

    var id: String { rawValue }

    var title: String {
        switch self {
        case .annualLeave: "Day off"
        case .workFromHome: "Working from home"
        case .office: "Office day"
        case .weekend: "Weekend"
        case .away: "Away"
        case .recovery: "Recovery day"
        case .illness: "Ill"
        }
    }

    var symbol: String {
        switch self {
        case .annualLeave: "sun.max"
        case .workFromHome: "house"
        case .office: "building.2"
        case .weekend: "cup.and.saucer"
        case .away: "suitcase"
        case .recovery: "bed.double"
        case .illness: "cross.case"
        }
    }

    /// Focused hours of project work the day can hold before commitments. Editable defaults.
    var projectHours: Double {
        switch self {
        case .annualLeave: 4
        case .workFromHome: 0.75
        case .office: 0
        case .weekend: 2
        case .away: 0.5
        case .recovery: 1
        case .illness: 0
        }
    }

    /// The most project tasks the day should show.
    var taskLimit: Int {
        switch self {
        case .annualLeave: 3
        case .workFromHome, .away, .recovery: 1
        case .weekend: 2
        case .office, .illness: 0
        }
    }

    /// Whether you're at home with time for physical jobs (DIY, cleaning, the van).
    var allowsPhysicalWork: Bool {
        switch self {
        case .annualLeave, .weekend, .recovery: true
        case .workFromHome, .office, .away, .illness: false
        }
    }

    /// Exercise targets are suspended on these days rather than failed.
    var suspendsTraining: Bool { self == .recovery || self == .illness }
}

/// A fixed commitment, entered by hand (there's no calendar integration).
struct FixedCommitment: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case football, becky, social, work, travel, other

        var symbol: String {
            switch self {
            case .football: "soccerball"
            case .becky: "heart"
            case .social: "person.2"
            case .work: "briefcase"
            case .travel: "car"
            case .other: "calendar"
            }
        }
    }

    var id: String
    var day: DayKey
    /// Minutes after midnight, if there's a start time.
    var minute: Int?
    var title: String
    var kind: Kind
    /// How much of the day's project time it takes (travel included).
    var hours: Double

    var timeText: String? {
        guard let minute else { return nil }
        return String(format: "%02d:%02d", minute / 60, minute % 60)
    }
}

/// Changes you make to a single day: its type, whether it's dry enough for outdoor jobs, whether Becky's free.
struct DayOverride: Codable, Hashable, Sendable {
    var type: DayType?
    var dry: Bool?
    var beckyFree: Bool?
}

/// One day's availability, worked out from the type, commitments and your changes.
struct DaySchedule: Hashable, Sendable {
    var day: DayKey
    var type: DayType
    var commitments: [FixedCommitment]
    var projectHours: Double
    var taskLimit: Int
    var dry: Bool
    var beckyFree: Bool

    var isAway: Bool { type == .away }
}

enum ScheduleRules {
    /// The default base type before any change you make.
    static func baseType(on day: DayKey, officeWeekdays: Set<Int>) -> DayType {
        if day >= Timeline.awayFrom && day <= Timeline.awayThrough { return .away }
        if day.isWeekend { return .weekend }
        if day < Timeline.lloydsStart { return .annualLeave }
        return officeWeekdays.contains(day.weekday) ? .office : .workFromHome
    }

    static func schedule(on day: DayKey, commitments: [FixedCommitment], override: DayOverride?,
                         officeWeekdays: Set<Int>) -> DaySchedule {
        let type = override?.type ?? baseType(on: day, officeWeekdays: officeWeekdays)
        let todays = commitments.filter { $0.day == day }.sorted { ($0.minute ?? 0) < ($1.minute ?? 0) }
        let used = todays.reduce(0) { $0 + $1.hours }
        let hours = max(0, type.projectHours - used)
        // A day whose project time is mostly taken by commitments gets fewer, shorter tasks.
        var limit = type.taskLimit
        if hours < 1 { limit = min(limit, hours >= 0.25 ? 1 : 0) } else if hours < 2.5 { limit = min(limit, 2) }
        let beckyFree = override?.beckyFree ?? (type == .weekend || type == .away)
        return DaySchedule(day: day, type: type, commitments: todays, projectHours: hours, taskLimit: limit,
                           dry: override?.dry ?? false, beckyFree: beckyFree)
    }

    /// Rob's commitments from the plan. Editable in Life → Schedule.
    static let seeded: [FixedCommitment] = {
        func c(_ id: String, _ y: Int, _ m: Int, _ d: Int, _ minute: Int?, _ title: String, _ kind: FixedCommitment.Kind, _ hours: Double) -> FixedCommitment {
            FixedCommitment(id: id, day: London.day(y, m, d), minute: minute, title: title, kind: kind, hours: hours)
        }
        return [
            c("2026-12-12-rovers", 2026, 12, 12, 15 * 60, "Blackburn Rovers", .football, 1.5),
            c("2026-12-13-walk", 2026, 12, 13, 9 * 60, "Long walk with Becky", .becky, 1),
            c("2026-12-15-lunch", 2026, 12, 15, 12 * 60, "Lunch with the new team", .work, 2),
            c("2026-12-18-cinema", 2026, 12, 18, 9 * 60, "Drive-in cinema", .becky, 2),
            c("2026-12-19-walk", 2026, 12, 19, 9 * 60, "Long walk with Becky", .becky, 1),
            c("2026-12-21-walk", 2026, 12, 21, 9 * 60, "Long walk with Becky", .becky, 1),
            c("2026-12-22-quiz", 2026, 12, 22, 16 * 60, "G Dale quiz", .social, 0),
            c("2026-12-23-grace", 2026, 12, 23, 12 * 60, "Grace's birthday", .social, 0),
            c("2026-12-24-payday", 2026, 12, 24, nil, "Payday", .other, 0),
            c("2026-12-24-becky", 2026, 12, 24, 12 * 60, "Plans with Becky", .becky, 0),
            c("2026-12-24-everyman", 2026, 12, 24, 15 * 60 + 30, "Everyman cinema", .social, 0),
            c("2026-12-25-xmas", 2026, 12, 25, nil, "Christmas Day", .social, 0.5),
            c("2026-12-26-rovers", 2026, 12, 26, 15 * 60, "Blackburn Rovers", .football, 0),
            c("2026-12-26-evening", 2026, 12, 26, 18 * 60, "Evening plans", .social, 0),
            c("2026-12-28-jacob", 2026, 12, 28, nil, "Jacob's 30th", .social, 0),
            c("2026-12-29-rose", 2026, 12, 29, nil, "Meeting Rose", .social, 0),
            c("2026-12-30-burton", 2026, 12, 30, nil, "Burton plans", .social, 0),
            c("2026-12-31-nye", 2026, 12, 31, nil, "New Year's Eve", .social, 0.5),
            c("2027-01-01-derby", 2027, 1, 1, 15 * 60, "Derby County v Blackburn Rovers", .football, 0.5),
            c("2027-01-01-airbnb", 2027, 1, 1, nil, "Airbnb", .travel, 0),
            c("2027-01-02-airbnb", 2027, 1, 2, nil, "Airbnb and travel", .travel, 0),
            c("2027-01-03-travel", 2027, 1, 3, nil, "Travel home", .travel, 0.5),
            c("2027-01-23-rovers", 2027, 1, 23, 15 * 60, "Blackburn Rovers", .football, 1.5),
            c("2027-01-25-lloyds", 2027, 1, 25, 9 * 60, "Start at Lloyds", .work, 0),
            c("2027-02-06-rovers", 2027, 2, 6, 15 * 60, "Blackburn Rovers", .football, 1.5),
            c("2027-02-16-rovers", 2027, 2, 16, 19 * 60 + 45, "Blackburn Rovers", .football, 0),
            c("2027-02-20-rovers", 2027, 2, 20, 15 * 60, "Blackburn Rovers", .football, 1.5),
            c("2027-03-06-rovers", 2027, 3, 6, 15 * 60, "Blackburn Rovers", .football, 1.5),
            c("2027-03-16-rovers", 2027, 3, 16, 19 * 60 + 45, "Blackburn Rovers", .football, 0),
            c("2027-04-03-rovers", 2027, 4, 3, 15 * 60, "Blackburn Rovers", .football, 1.5),
            c("2027-04-05-lighthouse", 2027, 4, 5, 19 * 60, "Lighthouse Family", .social, 0),
            c("2027-04-10-rovers", 2027, 4, 10, 15 * 60, "Blackburn Rovers", .football, 1.5),
            c("2027-04-17-celebration", 2027, 4, 17, 18 * 60, "Celebration meal with Becky", .becky, 0),
        ]
    }()
}
