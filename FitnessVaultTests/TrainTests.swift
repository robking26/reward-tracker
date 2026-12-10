import XCTest
@testable import FitnessVault

final class WorkoutMergeTests: XCTestCase {
    private let base = London.day(2027, 2, 3).startDate(calendar: London.calendar)

    private func workout(_ id: String, _ kind: WorkoutKind = .walk, from start: Double, minutes: Double,
                         source: WorkoutSource = .health) -> WorkoutEntry {
        let begin = base.addingTimeInterval(start * 3_600)
        return WorkoutEntry(id: id, kind: kind, start: begin, end: begin.addingTimeInterval(minutes * 60), source: source, title: id)
    }

    func testTwoSeparateFortyFiveMinuteWorkoutsBothCount() {
        let list = [workout("a", from: 7, minutes: 45), workout("b", .strength, from: 18, minutes: 50)]
        XCTAssertEqual(WorkoutMerge.qualifying(list).count, 2)
    }

    func testOneNinetyMinuteWorkoutCountsOnce() {
        XCTAssertEqual(WorkoutMerge.qualifying([workout("long", .strength, from: 10, minutes: 90)]).count, 1)
    }

    func testShortWorkoutsDoNotCount() {
        let list = [workout("a", from: 7, minutes: 44), workout("b", from: 12, minutes: 30)]
        XCTAssertEqual(WorkoutMerge.qualifying(list).count, 0)
    }

    func testOverlappingWorkoutsCountOnce() {
        // A walk with the dog that overlaps a recorded run.
        let list = [workout("walk", from: 10, minutes: 60), workout("run", .run, from: 10.5, minutes: 60)]
        XCTAssertEqual(WorkoutMerge.qualifying(list).count, 1)
    }

    func testDuplicateFromWatchAndGymLogMergesAndHealthWins() {
        let watch = workout("watch", .strength, from: 18, minutes: 60)
        let gym = workout("gym", .strength, from: 18 + 3.0 / 60, minutes: 58, source: .gym)
        let merged = WorkoutMerge.merge([gym, watch])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.source, .health)
    }

    func testDifferentKindsAtTheSameTimeAreNotDuplicates() {
        let merged = WorkoutMerge.merge([workout("a", from: 9, minutes: 50), workout("b", .swim, from: 9, minutes: 50)])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(WorkoutMerge.qualifying(merged).count, 1, "They overlap, so only one counts")
    }

    func testActiveMinutesCountOverlapOnce() {
        let list = [workout("a", from: 9, minutes: 60), workout("b", .run, from: 9.5, minutes: 60), workout("c", .swim, from: 14, minutes: 30)]
        XCTAssertEqual(WorkoutMerge.activeMinutes(list), 120, accuracy: 0.01)
    }
}

final class CouchTo5KTests: XCTestCase {
    private let today = London.day(2026, 12, 14)

    private func date(_ day: DayKey, hour: Double = 8) -> Date {
        day.startDate(calendar: London.calendar).addingTimeInterval(hour * 3_600)
    }

    private func run(_ day: DayKey, week: Int = 2, run: Int, outcome: RunOutcome = .completed,
                     before: Discomfort = .none, after: Discomfort = .none) -> RunLogEntry {
        RunLogEntry(date: date(day), week: week, run: run, outcome: outcome, before: before, after: after, minutes: 30)
    }

    func testWeekOneIsDoneAndWeekTwoIsNext() {
        let state = CouchTo5KState()
        XCTAssertEqual(state.week, 2)
        XCTAssertEqual(state.completedWeeks, [1])
        XCTAssertEqual(CouchTo5KRules.readiness(state, knee: .settled, today: today), .ready(run: 1))
    }

    func testNineWeekProgrammeShape() {
        XCTAssertEqual(CouchTo5K.intervals(week: 1, run: 1).filter(\.running).count, 8)
        XCTAssertEqual(CouchTo5K.intervals(week: 2, run: 1).filter(\.running).map(\.seconds), Array(repeating: 90, count: 6))
        XCTAssertEqual(CouchTo5K.intervals(week: 5, run: 3), [RunInterval(running: true, seconds: 1_200)])
        XCTAssertEqual(CouchTo5K.intervals(week: 9, run: 2), [RunInterval(running: true, seconds: 1_800)])
        XCTAssertEqual(CouchTo5K.intervals(week: 5, run: 1).last?.running, true, "Finishes on a run, not a walk")
        XCTAssertEqual(CouchTo5K.totalMinutes(week: 9, run: 1), 40)
    }

    func testRestDayBetweenRuns() {
        var state = CouchTo5KState()
        state.log = [run(today.plus(-1), run: 1)]
        XCTAssertEqual(CouchTo5KRules.readiness(state, knee: .settled, today: today), .restDay(next: today.plus(1)))
        XCTAssertEqual(CouchTo5KRules.readiness(state, knee: .settled, today: today.plus(1)), .ready(run: 2))
    }

    func testIrritatedITBandPausesRunning() {
        if case .paused = CouchTo5KRules.readiness(CouchTo5KState(), knee: .irritable, today: today) {} else {
            XCTFail("Running pauses while the IT band isn't settled")
        }
    }

    func testDiscomfortAfterARunPausesTheNext() {
        var state = CouchTo5KState()
        state.log = [run(today.plus(-3), run: 1, after: .moderate)]
        if case .paused = CouchTo5KRules.readiness(state, knee: .settled, today: today) {} else {
            XCTFail("Moderate discomfort after a run means no run next")
        }
    }

    func testNeverAdvancesByItselfAndOnlyAfterComfortableRuns() {
        var state = CouchTo5KState()
        state.log = [run(today.plus(-6), run: 1), run(today.plus(-4), run: 2), run(today.plus(-2), run: 3)]
        XCTAssertEqual(state.week, 2, "Still Week 2 until you choose")
        XCTAssertEqual(CouchTo5KRules.readiness(state, knee: .settled, today: today.plus(30)),
                       .weekComplete(canAdvance: true, reason: CouchTo5KRules.canAdvance(state).1))
        CouchTo5KRules.advance(&state, now: date(today))
        XCTAssertEqual(state.week, 3)
        XCTAssertEqual(state.completedWeeks, [1, 2])
        XCTAssertEqual(state.runsThisWeek.count, 0)

        var sore = CouchTo5KState()
        sore.log = [run(today.plus(-6), run: 1), run(today.plus(-4), run: 2, before: .none, after: .mild), run(today.plus(-2), run: 3)]
        XCTAssertFalse(CouchTo5KRules.canAdvance(sore).0, "A run that made it worse means repeat the week")
    }

    func testPartialAndSubstitutedRunsDoNotCount() {
        var state = CouchTo5KState()
        state.log = [run(today.plus(-6), run: 1, outcome: .partial), run(today.plus(-4), run: 1, outcome: .substituted)]
        XCTAssertEqual(state.runsThisWeek.count, 0)
        XCTAssertEqual(state.nextRun, 1)
    }

    func testRepeatingAWeekStartsItsCountAgain() {
        var state = CouchTo5KState()
        state.log = [run(today.plus(-6), run: 1), run(today.plus(-4), run: 2), run(today.plus(-2), run: 3)]
        CouchTo5KRules.repeatWeek(&state, now: date(today))
        XCTAssertEqual(state.week, 2)
        XCTAssertEqual(state.runsThisWeek.count, 0)
    }
}

final class RehabTests: XCTestCase {
    private let wednesday = London.day(2026, 12, 16)

    func testDailyExerciseIsDueUntilDone() {
        let exercise = RehabExercise(name: "Clamshell", sets: 3, reps: 12)
        XCTAssertTrue(RehabRules.isDue(exercise, on: wednesday, []))
        let done = [RehabCompletion(exerciseID: exercise.id, day: wednesday.description, at: .now)]
        XCTAssertFalse(RehabRules.isDue(exercise, on: wednesday, done))
        XCTAssertTrue(RehabRules.isDue(exercise, on: wednesday.plus(1), done))
    }

    func testTwiceDailyNeedsTwo() {
        let exercise = RehabExercise(name: "Stretch", holdSeconds: 30, timesPerWeek: 14)
        let once = [RehabCompletion(exerciseID: exercise.id, day: wednesday.description, at: .now)]
        XCTAssertTrue(RehabRules.isDue(exercise, on: wednesday, once))
        XCTAssertFalse(RehabRules.isDue(exercise, on: wednesday, once + once))
    }

    func testWeeklyCountResetsOnMonday() {
        let exercise = RehabExercise(name: "Bridge", timesPerWeek: 2)
        let monday = wednesday.weekStart
        let done = [RehabCompletion(exerciseID: exercise.id, day: monday.description, at: .now),
                    RehabCompletion(exerciseID: exercise.id, day: monday.plus(1).description, at: .now)]
        XCTAssertFalse(RehabRules.isDue(exercise, on: wednesday, done), "Twice this week already")
        XCTAssertTrue(RehabRules.isDue(exercise, on: monday.plus(7), done))
    }

    func testDosageText() {
        XCTAssertEqual(RehabExercise(name: "x", sets: 3, reps: 10).dosage, "3 × 10 · daily")
        XCTAssertEqual(RehabExercise(name: "x", holdSeconds: 30, timesPerWeek: 14).dosage, "30 s hold · twice a day")
    }

    func testTrainLogDecodesWithMissingFields() throws {
        let decoded = try JSONDecoder().decode(TrainLog.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded.couchTo5K.week, 2)
        let state = try JSONDecoder().decode(LifeState.self, from: Data("{}".utf8))
        XCTAssertEqual(state.train.couchTo5K.completedWeeks, [1])
    }

    func testTrainLogWorkoutsForADay() {
        var log = TrainLog()
        let end = wednesday.startDate(calendar: London.calendar).addingTimeInterval(19 * 3_600)
        log.swims = [SwimLogEntry(date: end, minutes: 45, lengths: 40)]
        log.manual = [ManualWorkout(kind: .walk, start: end.addingTimeInterval(-10 * 3_600), minutes: 50)]
        let workouts = log.workouts(on: wednesday)
        XCTAssertEqual(workouts.count, 2)
        XCTAssertEqual(WorkoutMerge.qualifying(workouts).count, 2)
        XCTAssertEqual(log.swims.first?.metres, 1_000)
    }
}

final class FullBodyProgrammeTests: XCTestCase {
    private func plan(_ focus: TrainingFocus, level: ReturnLevel, knee: KneeStatus = .settled) -> WorkoutPlan {
        ProgramGenerator.plan(ProgramInput(focus: focus, variant: 0, availableMinutes: 90, rehabFirst: false, knee: knee,
                                           weights: [:], level: level))
    }

    func testYourSessionsAsWritten() {
        let session1 = plan(.session1, level: .full)
        XCTAssertEqual(session1.title, "Session 1")
        XCTAssertEqual(session1.exercises.map(\.exerciseID),
                       ["inclineMachinePress", "inclineFly", "machineRow", "latPulldown", "legExtension", "legPress",
                        "cableCurl", "cablePushdown"])
        XCTAssertEqual(session1.exercises.map(\.sets), [2, 2, 2, 2, 2, 2, 3, 3])
        XCTAssertTrue(session1.exercises[6].supersetWithNext, "Curl and pushdown superset")
        XCTAssertEqual(plan(.session3, level: .full).exercises.first { $0.exerciseID == "gobletSquat" }?.sets, 3)
    }

    func testEveryProgrammeExerciseExistsWithDemoAndSwaps() {
        for focus in TrainingFocus.programme {
            for slot in FullBodyProgramme.slots(focus) {
                let exercise = ExerciseLibrary.exercise(slot.exerciseID)
                XCTAssertNotNil(exercise, slot.exerciseID)
                XCTAssertTrue(FormDemo.hasFrames(slot.exerciseID), "\(slot.exerciseID) demo")
                XCTAssertGreaterThanOrEqual(exercise?.alternatives.count ?? 0, 2, slot.exerciseID)
            }
        }
    }

    func testLevelsCapVolumeAndLightenStartingWeights() {
        XCTAssertTrue(plan(.session2, level: .reintroduce).exercises.allSatisfy { $0.sets == 1 })
        XCTAssertTrue(plan(.session2, level: .rebuild).exercises.allSatisfy { $0.sets <= 2 })
        XCTAssertEqual(ReturnRules.scaled(20, factor: 0.6, increment: 2.5), 10)
        XCTAssertEqual(ReturnRules.scaled(16, factor: 0.8, increment: 2), 12)
        XCTAssertEqual(ReturnRules.scaled(40, factor: 1, increment: 2.5), 40)
        let dips = plan(.session3, level: .volume).exercises.first { $0.exerciseID == "assistedDip" }
        XCTAssertTrue(dips?.note?.contains("Not to failure") == true)
    }

    func testIrritatedITBandSwapsKneeWorkInSessions() {
        let session = plan(.session1, level: .volume, knee: .irritable)
        XCTAssertTrue(session.exercises.allSatisfy { ($0.exercise?.kneeLoad ?? .none) <= .low })
        let ids = session.exercises.map(\.exerciseID)
        XCTAssertEqual(Set(ids).count, ids.count, "No exercise twice")
    }

    func testLevelSuggestions() {
        XCTAssertFalse(ReturnRules.suggestion(level: .reintroduce, sessionsAtLevel: 2, painInRecent: false, knee: .settled).ready)
        XCTAssertTrue(ReturnRules.suggestion(level: .reintroduce, sessionsAtLevel: 3, painInRecent: false, knee: .settled).ready)
        XCTAssertFalse(ReturnRules.suggestion(level: .reintroduce, sessionsAtLevel: 5, painInRecent: true, knee: .settled).ready)
        XCTAssertFalse(ReturnRules.suggestion(level: .reintroduce, sessionsAtLevel: 5, painInRecent: false, knee: .irritable).ready)
        XCTAssertFalse(ReturnRules.suggestion(level: .full, sessionsAtLevel: 50, painInRecent: false, knee: .settled).ready)
    }
}

final class ITBandRulesTests: XCTestCase {
    private let now = London.day(2026, 12, 20).startDate(calendar: London.calendar).addingTimeInterval(9 * 3_600)

    private func entry(daysAgo: Double, pain: Int, after: Bool = false, walking: Bool = false) -> SymptomEntry {
        SymptomEntry(date: now.addingTimeInterval(-daysAgo * 86_400), timing: .general, pain: pain, swelling: false, sharp: false,
                     increasedAfterActivity: after, walkingAffected: walking)
    }

    func testDiscomfortLevels() {
        XCTAssertEqual(Discomfort(score: 0), .none)
        XCTAssertEqual(Discomfort(score: 2), .mild)
        XCTAssertEqual(Discomfort(score: 4), .moderate)
        XCTAssertEqual(Discomfort(score: 8), .significant)
    }

    func testPersistentOrWorseningSymptomsPointToAssessment() {
        XCTAssertNil(KneeRules.persistentConcern([entry(daysAgo: 1, pain: 2)], now: now))
        let persistent = [entry(daysAgo: 10, pain: 4), entry(daysAgo: 6, pain: 3), entry(daysAgo: 1, pain: 4)]
        XCTAssertNotNil(KneeRules.persistentConcern(persistent, now: now))
        let worsening = [entry(daysAgo: 5, pain: 1), entry(daysAgo: 3, pain: 2), entry(daysAgo: 1, pain: 3)]
        XCTAssertTrue(KneeRules.persistentConcern(worsening, now: now)?.contains("physio") == true)
        let old = [entry(daysAgo: 30, pain: 5), entry(daysAgo: 25, pain: 5), entry(daysAgo: 20, pain: 5)]
        XCTAssertNil(KneeRules.persistentConcern(old, now: now), "Only the last fortnight counts")
    }

    func testFlareDropsTargetsBackOnceNotEveryDay() {
        let first = ReadinessGate.decide(calendarIndex: 4, previousIndex: 4, lastWeekCompletion: 1, knee: .flare, paused: false)
        XCTAssertEqual(first.index, 3)
        XCTAssertNotNil(first.reason)
        let next = ReadinessGate.decide(calendarIndex: 4, previousIndex: 3, lastWeekCompletion: 1, knee: .flare, paused: false)
        XCTAssertEqual(next.index, 3, "Stays at the last tolerated level")
        let held = ReadinessGate.decide(calendarIndex: 4, previousIndex: 2, lastWeekCompletion: 1, knee: .flare, paused: false)
        XCTAssertEqual(held.index, 2)
    }
}
