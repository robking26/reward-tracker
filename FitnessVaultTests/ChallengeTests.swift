import XCTest
@testable import FitnessVault

final class ChallengeRulesTests: XCTestCase {
    private let start = London.day(2027, 2, 1)

    private func at(_ day: DayKey, hour: Double) -> Date {
        day.startDate(calendar: London.calendar).addingTimeInterval(hour * 3_600)
    }

    private func all(_ value: ChallengeRules.Requirement = .met) -> [ChallengeRule: ChallengeRules.Requirement] {
        Dictionary(uniqueKeysWithValues: ChallengeRule.allCases.map { ($0, value) })
    }

    private func missing(_ rules: ChallengeRule...) -> [ChallengeRule: ChallengeRules.Requirement] {
        var result = all()
        for rule in rules { result[rule] = .notMet }
        return result
    }

    func testCompleteOnlyWhenEveryRuleIsMet() {
        let attempt = ChallengeAttempt(start: start)
        let done = ChallengeRules.evaluate(day: start, attempt: attempt, requirements: all(), now: at(start, hour: 21))
        XCTAssertEqual(done?.state, .completed)
        XCTAssertEqual(done?.number, 1)
        let open = ChallengeRules.evaluate(day: start, attempt: attempt, requirements: missing(.reading), now: at(start, hour: 21))
        XCTAssertEqual(open?.state, .inProgress)
        XCTAssertEqual(ChallengeRules.evaluate(day: start.plus(1), attempt: attempt, requirements: all(), now: at(start, hour: 21))?.state,
                       .upcoming)
        XCTAssertNil(ChallengeRules.evaluate(day: start.plus(-1), attempt: attempt, requirements: all(), now: at(start, hour: 21)))
        XCTAssertNil(ChallengeRules.evaluate(day: start.plus(75), attempt: attempt, requirements: all(), now: at(start.plus(80), hour: 9)))
    }

    func testMissedRuleWaitsForLateHealthDataUntilTen() {
        let attempt = ChallengeAttempt(start: start)
        let next = start.plus(1)
        let early = ChallengeRules.evaluate(day: start, attempt: attempt, requirements: missing(.steps), now: at(next, hour: 9))
        XCTAssertEqual(early?.state, .awaitingReview)
        XCTAssertEqual(early?.missing, [.steps])
        // Health catches up overnight: the day completes without anything marked by hand.
        let synced = ChallengeRules.evaluate(day: start, attempt: attempt, requirements: all(), now: at(next, hour: 9))
        XCTAssertEqual(synced?.state, .completed)
        let late = ChallengeRules.evaluate(day: start, attempt: attempt, requirements: missing(.steps, .water), now: at(next, hour: 10))
        XCTAssertEqual(late?.state, .incomplete)
        XCTAssertEqual(late?.missing, [.water, .steps])
        XCTAssertEqual(late.map(ChallengeRules.line), "Day 1 · missed: water, steps")
    }

    func testConfirmingEarlyFinalisesTheDay() {
        var attempt = ChallengeAttempt(start: start)
        attempt.confirmed.insert(start.description)
        let result = ChallengeRules.evaluate(day: start, attempt: attempt, requirements: missing(.photo), now: at(start.plus(1), hour: 7))
        XCTAssertEqual(result?.state, .incomplete)
    }

    func testCorrectionAndMedicalSuspension() {
        var attempt = ChallengeAttempt(start: start)
        attempt.corrections[start.description] = [.steps]
        var requirements = missing(.steps)
        requirements[.water] = .suspended
        let result = ChallengeRules.evaluate(day: start, attempt: attempt, requirements: requirements, now: at(start.plus(2), hour: 12))
        XCTAssertEqual(result?.state, .completed)
        XCTAssertEqual(result?.corrected, [.steps])
        XCTAssertEqual(result?.suspended, [.water])
    }

    func testHealthPauseIsItsOwnStateAndNeedsADecision() {
        var attempt = ChallengeAttempt(start: start)
        attempt.health.insert(start.plus(1).description)
        let now = at(start.plus(3), hour: 12)
        let results = (0..<3).compactMap {
            ChallengeRules.evaluate(day: start.plus($0), attempt: attempt, requirements: $0 == 1 ? missing(.workouts) : all(), now: now)
        }
        XCTAssertEqual(results.map(\.state), [.completed, .interrupted, .completed])
        XCTAssertEqual(ChallengeRules.needsDecision(attempt, results: results)?.number, 2)
        XCTAssertFalse(ChallengeRules.isUninterrupted(attempt, results: results))

        attempt.modifiedFrom = start.plus(2)
        XCTAssertNil(ChallengeRules.needsDecision(attempt, results: results), "Continuing with a modified plan settles it")
        XCTAssertFalse(ChallengeRules.isUninterrupted(attempt, results: results), "A modified plan is never shown as uninterrupted")
    }

    func testRestartKeepsHistoryAndMovesDay75() throws {
        var history = ChallengeHistory()
        history.update(plannedStart: start) { $0.corrections[start.description] = [.photo] }
        history.restart(plannedStart: start, on: start.plus(9), newStart: start.plus(10))
        XCTAssertEqual(history.attempts.count, 2)
        XCTAssertEqual(history.attempts[0].ending, .restarted)
        XCTAssertEqual(history.attempts[0].corrections[start.description], [.photo])
        let current = history.current(plannedStart: start.plus(10))
        XCTAssertEqual(current.start, start.plus(10))
        XCTAssertEqual(current.end, London.day(2027, 4, 26))

        let decoded = try JSONDecoder().decode(ChallengeHistory.self, from: JSONEncoder().encode(history))
        XCTAssertEqual(decoded, history)
        XCTAssertEqual(try JSONDecoder().decode(ChallengeHistory.self, from: Data("{}".utf8)).attempts, [])
    }

    func testCelebrationMealStaysPutWhenTheChallengeMoves() {
        let moved = Timeline(challengeStart: London.day(2027, 2, 8))
        XCTAssertEqual(moved.challengeEnd, London.day(2027, 4, 23))
        XCTAssertEqual(moved.celebration, London.day(2027, 4, 17))
        XCTAssertEqual(moved.maintenanceStart, London.day(2027, 4, 24))
        XCTAssertEqual(moved.mode(on: London.day(2027, 4, 20)), .execute)
    }

    func testMaintenanceUsesItsOwnTargets() {
        let timeline = Timeline()
        let day = London.day(2027, 5, 3)
        var settings = HabitCatalogue.Settings()
        settings.maintenance.steps = 9_000
        settings.maintenance.exerciseMinutes = 30
        let schedule = DaySchedule(day: day, type: .office, commitments: [], projectHours: 1, taskLimit: 1, dry: true, beckyFree: true)
        let habits = HabitCatalogue.occurrences(on: day, schedule: schedule, level: timeline.calendarLevel(on: day),
                                                timeline: timeline, settings: settings)
        XCTAssertEqual(habits.first { $0.id == "steps" }?.target, 9_000)
        let exercise = habits.first { $0.id == "exercise" }
        XCTAssertEqual(exercise?.kind, .minutes, "One workout target, not two")
        XCTAssertEqual(exercise?.target, 30)
        XCTAssertFalse(habits.contains { $0.challenge })
        XCTAssertNil(habits.first { $0.id == "alcohol" })
    }
}

/// The clocks change on the last Sundays of March and October: wall-clock times must stay on the wall clock.
final class ClockChangeTests: XCTestCase {
    func testTimesStayRightWhenTheClocksGoForward() {
        let sunday = London.day(2027, 3, 28)
        let hour = { (date: Date) in London.calendar.component(.hour, from: date) }
        XCTAssertEqual(hour(ChallengeRules.reviewDeadline(for: sunday.plus(-1))), 10)
        let input = ReminderPlanner.Input(
            now: sunday.startDate(calendar: London.calendar),
            preferences: NotificationPreferences(),
            days: [ReminderPlanner.Day(day: sunday, type: .weekend, essentialsLeft: [], essentialsTotal: 7, task: nil,
                                       workoutsLeft: nil, weighInDue: false, challengeDay: nil, reviewDue: false, risk: nil,
                                       daysToPreferredFinish: nil)])
        let morning = ReminderPlanner.plan(input).first { $0.id == "life.morning.\(sunday)" }
        XCTAssertEqual(morning.map { London.calendar.dateComponents([.hour, .minute], from: $0.date) },
                       DateComponents(hour: 8, minute: 30))
    }
}
