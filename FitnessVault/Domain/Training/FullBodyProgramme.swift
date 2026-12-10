import Foundation

/// Your three full-body sessions, as written in your old programme, and the levels that bring you back to them.
enum FullBodyProgramme {
    /// One exercise in a session: the rep range for each working set, and whether it's paired with the next one.
    struct Slot: Hashable, Sendable {
        var exerciseID: String
        var ranges: [ClosedRange<Int>]
        var supersetWithNext = false
        /// Your old programme took this to failure (dips). Only ever reintroduced at the last level.
        var wasToFailure = false
    }

    private static func slot(_ id: String, _ ranges: [ClosedRange<Int>], superset: Bool = false, failure: Bool = false) -> Slot {
        Slot(exerciseID: id, ranges: ranges, supersetWithNext: superset, wasToFailure: failure)
    }

    static func slots(_ focus: TrainingFocus) -> [Slot] {
        switch focus {
        case .session1:
            [slot("inclineMachinePress", [6...8, 6...8]),
             slot("inclineFly", [10...12, 10...12]),
             slot("machineRow", [6...8, 8...10]),
             slot("latPulldown", [6...8, 8...10]),
             slot("legExtension", [8...10, 10...12]),
             slot("legPress", [6...8, 6...8]),
             slot("cableCurl", [10...12, 10...12, 10...12], superset: true),
             slot("cablePushdown", [10...12, 10...12, 10...12])]
        case .session2:
            [slot("machineShoulderPress", [6...8, 6...8]),
             slot("lateralRaise", [10...12, 10...12]),
             slot("seatedCableRow", [6...8, 8...10]),
             slot("dumbbellRow", [6...8, 8...10]),
             slot("legCurl", [8...10, 10...12]),
             slot("romanianDeadlift", [6...8, 6...8]),
             slot("dumbbellCurl", [10...12, 10...12, 10...12], superset: true),
             slot("skullCrusher", [10...12, 10...12, 10...12])]
        case .session3:
            [slot("pecDeck", [8...10, 10...12]),
             slot("seatedLateralRaise", [10...12, 10...12]),
             slot("closeGripPulldown", [6...8, 8...10]),
             slot("lowRow", [6...8, 8...10]),
             slot("gobletSquat", [6...8, 8...10, 10...12]),
             slot("lyingLegCurl", [6...8, 8...10, 10...12]),
             slot("hammerCurl", [10...12, 10...12, 10...12], superset: true),
             slot("assistedDip", [8...10, 8...10, 8...10], failure: true)]
        default: []
        }
    }

    static func rangeText(_ ranges: [ClosedRange<Int>]) -> String {
        func text(_ range: ClosedRange<Int>) -> String { "\(range.lowerBound)–\(range.upperBound)" }
        if Set(ranges).count == 1, let first = ranges.first { return "\(ranges.count) × \(text(first))" }
        return ranges.map(text).joined(separator: ", ")
    }
}

/// How far back into your old programme you are. You haven't trained since May 2026, so it starts at level 1
/// and only moves up when you choose to, after enough sessions that felt fine. Never because time has passed.
enum ReturnLevel: Int, Codable, CaseIterable, Comparable, Sendable {
    case reintroduce = 1, rebuild, volume, full

    static func < (lhs: ReturnLevel, rhs: ReturnLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    var title: String {
        switch self {
        case .reintroduce: "Level 1 · Reintroduce"
        case .rebuild: "Level 2 · Rebuild"
        case .volume: "Level 3 · Full volume"
        case .full: "Level 4 · Full programme"
        }
    }

    var shortTitle: String { "Level \(rawValue)" }

    var detail: String {
        switch self {
        case .reintroduce: "One working set of each exercise at light weights. Stop with three reps still in the tank."
        case .rebuild: "Up to two working sets, still light. Two reps in reserve, nothing to failure."
        case .volume: "Your programme's sets and reps, weights from your own progression. One or two reps in reserve."
        case .full: "Your programme as written. Dips can go close to failure only if shoulders and elbows feel fine."
        }
    }

    /// Most working sets per exercise.
    var maxSets: Int? {
        switch self {
        case .reintroduce: 1
        case .rebuild: 2
        case .volume, .full: nil
        }
    }

    /// Applied to first-time starting estimates only; once you've logged a weight, progression decides.
    var startingWeightFactor: Double {
        switch self {
        case .reintroduce: 0.6
        case .rebuild: 0.8
        case .volume, .full: 1
        }
    }

    /// Sessions at this level before moving up is suggested.
    var sessionsBeforeNext: Int {
        switch self {
        case .reintroduce: 3
        case .rebuild: 4
        case .volume: 6
        case .full: 0
        }
    }

    var next: ReturnLevel? { ReturnLevel(rawValue: rawValue + 1) }
}

enum ReturnRules {
    struct Suggestion: Hashable, Sendable {
        var ready: Bool
        var message: String
    }

    /// Whether to offer the next level. Pain in any recent session, or an IT band that isn't settled, holds it.
    static func suggestion(level: ReturnLevel, sessionsAtLevel: Int, painInRecent: Bool, knee: KneeStatus) -> Suggestion {
        guard let next = level.next else {
            return Suggestion(ready: false, message: "You're back on your full programme.")
        }
        let needed = level.sessionsBeforeNext
        if knee != .settled {
            return Suggestion(ready: false, message: "Staying at \(level.shortTitle) until your IT band settles.")
        }
        if painInRecent {
            return Suggestion(ready: false, message: "Something hurt recently, so \(level.shortTitle) again until it's comfortable.")
        }
        if sessionsAtLevel < needed {
            let left = needed - sessionsAtLevel
            return Suggestion(ready: false,
                              message: "\(left) more \(left == 1 ? "session" : "sessions") at \(level.shortTitle) before \(next.shortTitle).")
        }
        return Suggestion(ready: true, message: "\(sessionsAtLevel) comfortable sessions. Ready for \(next.shortTitle) when you are.")
    }

    /// Rounds a scaled starting weight down to something you can load.
    static func scaled(_ kg: Double?, factor: Double, increment: Double) -> Double? {
        guard let kg else { return nil }
        guard factor < 1 else { return kg }
        let step = increment > 0 ? increment : 1
        return max(step, (kg * factor / step).rounded(.down) * step)
    }
}
