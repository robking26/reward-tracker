import XCTest
@testable import FitnessVault

final class TimelineTests: XCTestCase {
    let timeline = Timeline()
    func d(_ y: Int, _ m: Int, _ day: Int) -> DayKey { London.day(y, m, day) }

    func testKeyDates() {
        XCTAssertEqual(timeline.preparationDays, 52)
        XCTAssertEqual(timeline.challengeDay(1), d(2027, 2, 1))
        XCTAssertEqual(timeline.challengeDay(25), d(2027, 2, 25))
        XCTAssertEqual(timeline.challengeDay(50), d(2027, 3, 22))
        XCTAssertEqual(timeline.challengeEnd, d(2027, 4, 16))
        XCTAssertEqual(timeline.celebration, d(2027, 4, 17))
        XCTAssertEqual(d(2027, 2, 1).weekday, 2, "Day 1 is a Monday")
        XCTAssertEqual(d(2027, 4, 16).weekday, 6, "Day 75 is a Friday")
    }

    func testModesAndPhasesCoverEveryDay() {
        XCTAssertEqual(timeline.mode(on: d(2026, 12, 10)), .reset)
        XCTAssertEqual(timeline.mode(on: d(2027, 1, 3)), .reset)
        XCTAssertEqual(timeline.mode(on: d(2027, 1, 4)), .build)
        XCTAssertEqual(timeline.mode(on: d(2027, 1, 31)), .build)
        XCTAssertEqual(timeline.mode(on: d(2027, 2, 1)), .execute)
        XCTAssertEqual(timeline.mode(on: d(2027, 4, 16)), .execute)
        XCTAssertEqual(timeline.mode(on: d(2027, 4, 17)), .maintain)
        for day in d(2026, 12, 11).through(d(2027, 6, 30)) {
            XCTAssertEqual(timeline.phases.filter { $0.contains(day) }.count, 1, "\(day) is in exactly one phase")
        }
        XCTAssertEqual(timeline.phase(on: d(2026, 12, 25)).id, "momentum")
        XCTAssertEqual(timeline.phase(on: d(2027, 1, 18)).id, "completion")
        XCTAssertEqual(timeline.phase(on: d(2027, 1, 23)).id, "contingency")
        XCTAssertEqual(timeline.phase(on: d(2027, 1, 25)).id, "transition")
    }

    func testChallengeDayNumbersAndRestart() {
        XCTAssertNil(timeline.challengeDayNumber(on: d(2027, 1, 31)))
        XCTAssertEqual(timeline.challengeDayNumber(on: d(2027, 2, 1)), 1)
        XCTAssertEqual(timeline.challengeDayNumber(on: d(2027, 3, 28)), 56, "Clocks go forward on Day 56")
        XCTAssertEqual(timeline.challengeDayNumber(on: d(2027, 4, 16)), 75)
        XCTAssertNil(timeline.challengeDayNumber(on: d(2027, 4, 17)))
        var restarted = timeline
        restarted.challengeStart = d(2027, 2, 10)
        XCTAssertEqual(restarted.challengeEnd, d(2027, 4, 25))
    }

    func testDayArithmeticAcrossClockChanges() {
        XCTAssertEqual(d(2027, 3, 27).days(to: d(2027, 3, 29)), 2)
        XCTAssertEqual(d(2026, 10, 24).days(to: d(2026, 10, 26)), 2)
        XCTAssertEqual(d(2027, 3, 28).plus(1), d(2027, 3, 29))
        XCTAssertEqual(d(2026, 12, 10).weekStart, d(2026, 12, 7))
        XCTAssertEqual(d(2026, 12, 13).weekStart, d(2026, 12, 7), "Sunday belongs to the week starting Monday")
    }

    func testCountdown() {
        XCTAssertEqual(timeline.countdown(on: d(2026, 12, 10)), "Starts tomorrow")
        XCTAssertEqual(timeline.countdown(on: d(2026, 12, 11)), "44 days to the Life Reset deadline")
        XCTAssertEqual(timeline.countdown(on: d(2027, 1, 24)), "Life Reset deadline today")
        XCTAssertEqual(timeline.countdown(on: d(2027, 1, 25)), "7 days to 75 Hard")
        XCTAssertEqual(timeline.countdown(on: d(2027, 2, 23)), "Day 23 of 75")
    }

    func testLevelsFollowTheProgressionTable() {
        XCTAssertEqual(timeline.calendarLevel(on: d(2026, 12, 10)).steps, 7_000)
        XCTAssertEqual(timeline.calendarLevel(on: d(2027, 1, 2)).steps, 8_000)
        XCTAssertEqual(timeline.calendarLevel(on: d(2027, 1, 12)).steps, 9_500)
        XCTAssertEqual(timeline.calendarLevel(on: d(2027, 1, 20)).steps, 11_000)
        XCTAssertEqual(timeline.calendarLevel(on: d(2027, 1, 27)).steps, 12_500)
        let challenge = timeline.calendarLevel(on: d(2027, 2, 1))
        XCTAssertTrue(challenge.secondRequired)
        XCTAssertEqual(challenge.totalMinutes, 90)
        XCTAssertEqual(timeline.readingPages(on: d(2026, 12, 31)), 5)
        XCTAssertEqual(timeline.readingPages(on: d(2027, 1, 1)), 10)
    }

    func testReadinessHoldsWithoutConsistencyOrWithSymptoms() {
        XCTAssertEqual(ReadinessGate.decide(calendarIndex: 3, previousIndex: 2, lastWeekCompletion: 0.9, knee: .settled, paused: false).index, 3)
        XCTAssertEqual(ReadinessGate.decide(calendarIndex: 3, previousIndex: 2, lastWeekCompletion: 0.6, knee: .settled, paused: false).index, 2)
        XCTAssertEqual(ReadinessGate.decide(calendarIndex: 3, previousIndex: 2, lastWeekCompletion: 0.9, knee: .irritable, paused: false).index, 2)
        XCTAssertEqual(ReadinessGate.decide(calendarIndex: 3, previousIndex: 2, lastWeekCompletion: 0.9, knee: .settled, paused: true).index, 2)
        XCTAssertEqual(ReadinessGate.decide(calendarIndex: 4, previousIndex: 1, lastWeekCompletion: 1, knee: .settled, paused: false).index, 2,
                       "One level at a time")
        XCTAssertEqual(ReadinessGate.decide(calendarIndex: 1, previousIndex: 3, lastWeekCompletion: nil, knee: .settled, paused: false).index, 1)
        XCTAssertNotNil(ReadinessGate.decide(calendarIndex: 3, previousIndex: 2, lastWeekCompletion: 0.5, knee: .settled, paused: false).reason)
    }
}

final class ScheduleTests: XCTestCase {
    func d(_ y: Int, _ m: Int, _ day: Int) -> DayKey { London.day(y, m, day) }

    func testBaseTypes() {
        XCTAssertEqual(ScheduleRules.baseType(on: d(2026, 12, 10), officeWeekdays: []), .annualLeave)
        XCTAssertEqual(ScheduleRules.baseType(on: d(2026, 12, 12), officeWeekdays: []), .weekend)
        XCTAssertEqual(ScheduleRules.baseType(on: d(2026, 12, 22), officeWeekdays: []), .away)
        XCTAssertEqual(ScheduleRules.baseType(on: d(2027, 1, 3), officeWeekdays: []), .away)
        XCTAssertEqual(ScheduleRules.baseType(on: d(2027, 1, 4), officeWeekdays: []), .annualLeave)
        XCTAssertEqual(ScheduleRules.baseType(on: d(2027, 1, 26), officeWeekdays: []), .workFromHome, "No office days assumed")
        XCTAssertEqual(ScheduleRules.baseType(on: d(2027, 1, 26), officeWeekdays: [3]), .office)
    }

    func testCommitmentsReduceCapacityAndOverridesWin() {
        let matchday = ScheduleRules.schedule(on: d(2027, 1, 23), commitments: ScheduleRules.seeded, override: nil, officeWeekdays: [])
        XCTAssertEqual(matchday.commitments.map(\.title), ["Blackburn Rovers"])
        XCTAssertEqual(matchday.projectHours, 0.5, accuracy: 0.01)
        let leave = ScheduleRules.schedule(on: d(2027, 1, 5), commitments: ScheduleRules.seeded, override: nil, officeWeekdays: [])
        XCTAssertEqual(leave.projectHours, 4)
        XCTAssertEqual(leave.taskLimit, 3)
        let ill = ScheduleRules.schedule(on: d(2027, 1, 5), commitments: [], override: DayOverride(type: .illness), officeWeekdays: [])
        XCTAssertEqual(ill.projectHours, 0)
        XCTAssertEqual(ill.taskLimit, 0)
    }
}

final class HabitScoringTests: XCTestCase {
    let timeline = Timeline()
    func d(_ y: Int, _ m: Int, _ day: Int) -> DayKey { London.day(y, m, day) }

    func habits(_ day: DayKey, type: DayType? = nil, settings: HabitCatalogue.Settings = .init()) -> [HabitOccurrence] {
        let schedule = ScheduleRules.schedule(on: day, commitments: [], override: type.map { DayOverride(type: $0) }, officeWeekdays: [])
        return HabitCatalogue.occurrences(on: day, schedule: schedule, level: timeline.calendarLevel(on: day), timeline: timeline,
                                          settings: settings)
    }

    func testDecemberHasNoAlcoholTargetAndJanuaryDoes() {
        XCTAssertNil(habits(d(2026, 12, 10)).first { $0.id == "alcohol" })
        XCTAssertNotNil(habits(d(2027, 1, 1)).first { $0.id == "alcohol" })
    }

    func testChallengeHabitsAreTheSixRules() {
        let rules = Set(habits(d(2027, 2, 1)).filter(\.challenge).map(\.id))
        XCTAssertEqual(rules, ["photo", "steps", "exercise", "water", "reading", "alcohol"])
        let water = habits(d(2027, 2, 1)).first { $0.id == "water" }
        XCTAssertEqual(water?.target, 4_000)
        XCTAssertEqual(habits(d(2026, 12, 10)).first { $0.id == "water" }?.target, 2_500)
    }

    func testAwayDaysDropHomeHabits() {
        let ids = Set(habits(d(2026, 12, 25)).map(\.id))
        XCTAssertFalse(ids.contains("dinner"))
        XCTAssertFalse(ids.contains("reset"))
        XCTAssertTrue(ids.contains("reading"))
    }

    func testRecoveryDaySuspendsTrainingInPreparation() {
        let exercise = habits(d(2027, 1, 5), type: .recovery).first { $0.id == "exercise" }
        XCTAssertEqual(exercise?.availability, .suspended)
        let challenge = habits(d(2027, 2, 5), type: .recovery).first { $0.id == "exercise" }
        XCTAssertEqual(challenge?.availability, .active, "Challenge rules don't pause; a health interruption is recorded separately")
    }

    func testPointsNeverExceedMaximumsAndPartialProgressCounts() {
        let list = habits(d(2027, 2, 1))
        var progress: [String: HabitProgress] = [:]
        for habit in list { progress[habit.id] = HabitProgress(value: habit.target * 3) }
        let full = Scoring.points(list, progress)
        XCTAssertEqual(full.total, 100, accuracy: 0.001)
        for (category, value) in full.byCategory { XCTAssertLessThanOrEqual(value, category.maximum) }

        let half = Scoring.points(list, ["steps": HabitProgress(value: 6_250)])
        XCTAssertEqual(half.byCategory[.steps] ?? 0, 10, accuracy: 0.001)
        XCTAssertEqual(half.total, 10, accuracy: 0.001)
    }

    func testBinaryHabitsScoreOnlyWhenDone() {
        let list = habits(d(2027, 1, 5))
        let points = Scoring.points(list, ["teeth-am": HabitProgress(value: 0.9)])
        XCTAssertEqual(points.byCategory[.personalCare] ?? 0, 0)
        let done = Scoring.points(list, ["teeth-am": HabitProgress(value: 1), "teeth-pm": HabitProgress(value: 1), "groom": HabitProgress(value: 1)])
        XCTAssertEqual(done.byCategory[.personalCare] ?? 0, 5, accuracy: 0.001)
    }

    func testSuspendedTargetsAreNotAvailable() {
        var settings = HabitCatalogue.Settings()
        settings.waterSuspended = true
        let list = habits(d(2027, 1, 5), settings: settings)
        let points = Scoring.points(list, [:])
        XCTAssertNil(points.byCategory[.water])
        XCTAssertEqual(points.available, 90, accuracy: 0.001)
    }

    func testRingsDoNotOverflowAndOneWorkoutDoesNotCloseTwo() {
        let list = habits(d(2027, 2, 1))
        let rings = Scoring.rings(list, ["steps": HabitProgress(value: 30_000), "exercise": HabitProgress(value: 1)])
        XCTAssertEqual(rings[.move], 1)
        XCTAssertEqual(rings[.train] ?? 0, 0.5, accuracy: 0.001)
    }

    func testRemainingText() {
        let steps = habits(d(2026, 12, 10)).first { $0.id == "steps" }!
        XCTAssertEqual(Scoring.remainingText(steps, HabitProgress(value: 3_800)), "3,200 steps to go")
        XCTAssertEqual(Scoring.remainingText(steps, HabitProgress(value: 0, hasData: false)), "No data from Apple Health yet")
        let water = habits(d(2026, 12, 10)).first { $0.id == "water" }!
        XCTAssertEqual(Scoring.remainingText(water, HabitProgress(value: 1_000)), "1.5 l to go")
    }
}

final class LifePlannerTests: XCTestCase {
    func d(_ y: Int, _ m: Int, _ day: Int) -> DayKey { London.day(y, m, day) }

    func input(_ states: [String: TaskState] = [:], laundry: LaundryState = .init(),
               overrides: [DayKey: DayOverride] = [:]) -> LifePlanner.Input {
        LifePlanner.Input(states: states, laundry: laundry) { day in
            ScheduleRules.schedule(on: day, commitments: ScheduleRules.seeded, override: overrides[day], officeWeekdays: [])
        }
    }

    func schedule(_ day: DayKey, _ override: DayOverride? = nil) -> DaySchedule {
        ScheduleRules.schedule(on: day, commitments: ScheduleRules.seeded, override: override, officeWeekdays: [])
    }

    func testCatalogueIsConsistent() {
        let ids = Set(ProjectCatalogue.tasks.map(\.id))
        XCTAssertEqual(ids.count, ProjectCatalogue.tasks.count, "Task IDs are unique")
        for task in ProjectCatalogue.tasks {
            for dep in task.dependsOn { XCTAssertTrue(ids.contains(dep), "\(task.id) depends on unknown \(dep)") }
        }
        let houseJobs = ["house.attic", "house.carpets", "house.bedroom", "house.office.fill", "house.office.paint", "house.boiler",
                         "house.kitchen", "house.dining", "house.silicone", "house.jetwash", "house.mortar", "house.deepclean"]
        XCTAssertEqual(houseJobs.filter(ids.contains).count, 12)
        XCTAssertEqual(ProjectCatalogue.finances.count, 17)
        XCTAssertEqual(ProjectCatalogue.van.count, 15)
    }

    func testFirstDayPlanStartsTheLongLeadItems() {
        let plan = LifePlanner.plan(for: schedule(d(2026, 12, 10)), input: input())
        XCTAssertLessThanOrEqual(plan.items.count, 3)
        XCTAssertGreaterThan(plan.items.count, 0)
        XCTAssertLessThanOrEqual(plan.items.reduce(0) { $0 + $1.hours }, 4.001)
        XCTAssertTrue(plan.laundry)
        let ids = plan.items.map(\.taskID)
        XCTAssertTrue(ids.contains { $0.hasPrefix("van.") }, "The van's lead times start on day one: \(ids)")
    }

    func testDependenciesAndDryingTimesAreRespected() {
        var states: [String: TaskState] = [:]
        XCTAssertNil(LifePlanner.dependenciesClearOn(ProjectCatalogue.task("house.office.paint")!, states))
        states["house.office.fill"] = TaskState(status: .done, completedOn: d(2027, 1, 5))
        XCTAssertEqual(LifePlanner.dependenciesClearOn(ProjectCatalogue.task("house.office.paint")!, states), d(2027, 1, 6),
                       "Filler dries overnight")
        let paint = ProjectCatalogue.task("house.office.paint")!
        XCTAssertEqual(LifePlanner.eligibility(paint, on: schedule(d(2027, 1, 5)), states, mandatoryOnTrack: false), .notToday)
        XCTAssertEqual(LifePlanner.eligibility(paint, on: schedule(d(2027, 1, 6)), states, mandatoryOnTrack: false), .eligible)
    }

    func testOutdoorWorkWaitsForADryDay() {
        let jetwash = ProjectCatalogue.task("house.jetwash")!
        XCTAssertEqual(LifePlanner.eligibility(jetwash, on: schedule(d(2027, 1, 5)), [:], mandatoryOnTrack: false), .needsDryDay)
        XCTAssertEqual(LifePlanner.eligibility(jetwash, on: schedule(d(2027, 1, 5), DayOverride(dry: true)), [:], mandatoryOnTrack: false),
                       .eligible)
        let plan = LifePlanner.plan(for: schedule(d(2027, 1, 5)), input: input())
        XCTAssertTrue(plan.dryOptions.contains("house.jetwash"))
    }

    func testAwayAndOfficeDaysOnlyGetSmallAdmin() {
        let away = LifePlanner.plan(for: schedule(d(2026, 12, 28)), input: input())
        XCTAssertLessThanOrEqual(away.items.count, 1)
        for item in away.items {
            let task = ProjectCatalogue.task(item.taskID)!
            XCTAssertTrue(task.kind == .admin || item.arranging, "\(task.id) isn't portable")
        }
        XCTAssertFalse(away.laundry)
        let office = LifePlanner.plan(for: schedule(d(2027, 1, 26), DayOverride(type: .office)), input: input())
        XCTAssertTrue(office.items.isEmpty)
    }

    func testBeckyTasksOnlyLandOnDaysBeckyIsFree() {
        var states: [String: TaskState] = [:]
        states["fin.subs.review"] = TaskState(status: .done, completedOn: d(2026, 12, 10))
        let agree = ProjectCatalogue.task("fin.subs.agree")!
        XCTAssertEqual(LifePlanner.eligibility(agree, on: schedule(d(2026, 12, 11)), states, mandatoryOnTrack: false), .notToday)
        XCTAssertEqual(LifePlanner.eligibility(agree, on: schedule(d(2026, 12, 12)), states, mandatoryOnTrack: false), .eligible)
    }

    func testDelegatedJobsAreArrangedThenAwaited() {
        let attic = ProjectCatalogue.task("house.attic")!
        var state = TaskState()
        XCTAssertEqual(LifePlanner.remainingHours(attic, state), 0.5, "Arranging cleaners, not cleaning")
        state.stage = .booked
        XCTAssertEqual(LifePlanner.remainingHours(attic, state), 0)
        XCTAssertEqual(LifePlanner.eligibility(attic, on: schedule(d(2026, 12, 10)), ["house.attic": state], mandatoryOnTrack: false), .notToday)
        state.delegated = false
        XCTAssertEqual(LifePlanner.remainingHours(attic, state), 6)
    }

    func testStretchWorkOnlyWhenMandatoryIsOnTrack() {
        let borky = ProjectCatalogue.task("stretch.borky")!
        XCTAssertEqual(LifePlanner.eligibility(borky, on: schedule(d(2027, 1, 5)), [:], mandatoryOnTrack: false), .notToday)
        XCTAssertEqual(LifePlanner.eligibility(borky, on: schedule(d(2027, 1, 5)), [:], mandatoryOnTrack: true), .eligible)
    }

    func testDeferredTasksWaitUntilTheirDay() {
        let states = ["van.assess": TaskState(deferredTo: d(2026, 12, 11), deferrals: 1)]
        let task = ProjectCatalogue.task("van.assess")!
        XCTAssertEqual(LifePlanner.eligibility(task, on: schedule(d(2026, 12, 10)), states, mandatoryOnTrack: false), .notToday)
        XCTAssertEqual(LifePlanner.eligibility(task, on: schedule(d(2026, 12, 11)), states, mandatoryOnTrack: false), .eligible)
    }

    func testFreshStartForecastsEveryMandatoryProjectByTheDeadline() {
        let forecasts = LifePlanner.forecasts(today: d(2026, 12, 10), input: input())
        let summary = forecasts.map { "\($0.project.rawValue): \($0.finish?.description ?? "never") \($0.status.rawValue)" }
            .joined(separator: ", ")
        for forecast in forecasts where ProjectCatalogue.project(forecast.project).mandatory {
            XCTAssertNotNil(forecast.finish, summary)
            if let finish = forecast.finish { XCTAssertLessThanOrEqual(finish, Timeline.lifeResetDeadline, summary) }
        }
    }

    func testDoingEverythingYourselfShowsTheHouseAtRisk() {
        var states: [String: TaskState] = [:]
        for id in ["house.attic", "house.carpets", "house.deepclean"] { states[id] = TaskState(delegated: false) }
        let forecasts = LifePlanner.forecasts(today: d(2026, 12, 10), input: input(states))
        let house = forecasts.first { $0.project == .house }!
        XCTAssertNotEqual(house.status, .onTrack, "Doing it all yourself shouldn't look comfortable")
    }

    func testBlockedAndDoneStatuses() {
        var states: [String: TaskState] = [:]
        states["dig.drive.review"] = TaskState(status: .blocked, blockedReason: "Can't log in")
        var forecasts = LifePlanner.forecasts(today: d(2026, 12, 10), input: input(states))
        XCTAssertEqual(forecasts.first { $0.project == .digital }?.status, .blocked)
        for task in ProjectCatalogue.digital { states[task.id] = TaskState(status: .done, completedOn: d(2026, 12, 20)) }
        forecasts = LifePlanner.forecasts(today: d(2026, 12, 21), input: input(states))
        let digital = forecasts.first { $0.project == .digital }!
        XCTAssertEqual(digital.status, .done)
        XCTAssertEqual(digital.tasksDone, digital.tasksTotal)
    }

    func testAnUnfinishedProjectAfterTheDeadlineIsReportedHonestly() {
        let forecasts = LifePlanner.forecasts(today: d(2027, 1, 25), input: input())
        let house = forecasts.first { $0.project == .house }!
        XCTAssertEqual(house.status, .offTrack)
        XCTAssertNotNil(house.recommendation)
    }

    func testLaundryOnlyCountsWhenPutAway() {
        var laundry = LaundryState()
        laundry.advance(on: d(2026, 12, 10))
        laundry.advance(on: d(2026, 12, 10))
        laundry.advance(on: d(2026, 12, 10))
        XCTAssertEqual(laundry.loadsDone, 0)
        XCTAssertEqual(laundry.stage, .putAway)
        laundry.advance(on: d(2026, 12, 10))
        XCTAssertEqual(laundry.loadsDone, 1)
        XCTAssertNil(laundry.stage)
        laundry.undo()
        XCTAssertEqual(laundry.loadsDone, 0)
        XCTAssertEqual(laundry.stage, .putAway)
        laundry.loadsDone = 12
        XCTAssertTrue(laundry.isCleared)
        XCTAssertFalse(LifePlanner.plan(for: schedule(d(2026, 12, 11)), input: input(laundry: laundry)).laundry)
    }

    func testReplanKeepsFinishedWork() {
        let day = d(2026, 12, 10)
        let first = LifePlanner.plan(for: schedule(day), input: input())
        guard let done = first.items.first else { return XCTFail("Nothing planned") }
        let states = [done.taskID: TaskState(status: .done, completedOn: day)]
        let again = LifePlanner.replan(first, schedule: schedule(day), input: input(states))
        XCTAssertEqual(again.items.first?.taskID, done.taskID)
        XCTAssertLessThanOrEqual(again.items.count, 3)
    }

    func testNextUpPrefersWhatFitsNow() {
        let timeline = Timeline()
        let day = d(2026, 12, 10)
        let sched = schedule(day)
        let habits = HabitCatalogue.occurrences(on: day, schedule: sched, level: timeline.calendarLevel(on: day), timeline: timeline,
                                                settings: .init())
        let plan = LifePlanner.plan(for: sched, input: input())
        XCTAssertEqual(LifePlanner.nextUp(part: .morning, habits: habits, progress: [:], plan: plan, states: [:]), .habit("teeth-am"))
        let firstTask = plan.items.first!.taskID
        XCTAssertEqual(LifePlanner.nextUp(part: .daytime, habits: habits, progress: [:], plan: plan, states: [:]), .task(firstTask))
        XCTAssertEqual(LifePlanner.nextUp(part: .evening, habits: habits, progress: [:], plan: plan, states: [:]), .habit("teeth-pm"))
        var all: [String: HabitProgress] = [:]
        for habit in habits { all[habit.id] = HabitProgress(value: habit.target) }
        let finished = Dictionary(uniqueKeysWithValues: plan.items.map { ($0.taskID, TaskState(status: .done, completedOn: day)) })
        var noLaundry = plan
        noLaundry.laundry = false
        XCTAssertEqual(LifePlanner.nextUp(part: .evening, habits: habits, progress: all, plan: noLaundry, states: finished), .allDone)
    }

    func testOverallCompletionIsByWorkNotTime() {
        XCTAssertEqual(LifePlanner.overallCompletion(states: [:], laundry: .init()), 0)
        var states: [String: TaskState] = [:]
        for task in ProjectCatalogue.tasks { states[task.id] = TaskState(status: .done, completedOn: d(2027, 1, 20)) }
        var laundry = LaundryState()
        laundry.loadsDone = 12
        XCTAssertEqual(LifePlanner.overallCompletion(states: states, laundry: laundry), 1, accuracy: 0.0001)
    }
}
