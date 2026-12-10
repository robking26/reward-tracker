import XCTest
import SwiftData
@testable import FitnessVault

final class ReminderPlannerTests: XCTestCase {
    private let sunday = London.day(2026, 12, 13)

    private func at(_ day: DayKey, hour: Double) -> Date {
        day.startDate(calendar: London.calendar).addingTimeInterval(hour * 3_600)
    }

    private func day(_ key: DayKey, type: DayType = .weekend, left: [(title: String, part: DayPart)] = [],
                     task: ProjectTask? = nil, reviewDue: Bool = false, challengeDay: Int? = nil) -> ReminderPlanner.Day {
        ReminderPlanner.Day(day: key, type: type, essentialsLeft: left, essentialsTotal: 7, task: task,
                            workoutsLeft: nil, weighInDue: false, challengeDay: challengeDay, reviewDue: reviewDue,
                            risk: nil, daysToPreferredFinish: nil)
    }

    private func plan(_ days: [ReminderPlanner.Day], now: Date, prefs: NotificationPreferences = NotificationPreferences()) -> [PlannedNotification] {
        ReminderPlanner.plan(.init(now: now, preferences: prefs, days: days))
    }

    private func kinds(_ planned: [PlannedNotification]) -> [String] { planned.map(\.id) }

    func testNothingWhenTurnedOff() {
        var prefs = NotificationPreferences()
        prefs.enabled = false
        XCTAssertTrue(plan([day(sunday, left: [("Read", .evening)])], now: at(sunday, hour: 6), prefs: prefs).isEmpty)
    }

    func testNothingInThePast() {
        let planned = plan([day(sunday, left: [("Read", .evening)])], now: at(sunday, hour: 20))
        XCTAssertTrue(planned.allSatisfy { $0.date > at(sunday, hour: 20) })
        XCTAssertFalse(kinds(planned).contains("life.morning.\(sunday)"))
        XCTAssertTrue(kinds(planned).contains("life.evening.\(sunday)"))
    }

    func testNoEveningOrAfternoonOnceEverythingIsDone() {
        let ids = kinds(plan([day(sunday)], now: at(sunday, hour: 6)))
        XCTAssertTrue(ids.contains("life.morning.\(sunday)"))
        XCTAssertFalse(ids.contains("life.evening.\(sunday)"))
        XCTAssertFalse(ids.contains("life.afternoon.\(sunday)"))
    }

    func testAfternoonOnlyCountsThingsBeforeTheEvening() {
        let planned = plan([day(sunday, left: [("Water", .daytime), ("Brush teeth", .evening)])], now: at(sunday, hour: 6))
        let afternoon = planned.first { $0.id == "life.afternoon.\(sunday)" }
        XCTAssertEqual(afternoon?.body, "One thing left before this evening: water.")
        XCTAssertEqual(planned.first { $0.id == "life.evening.\(sunday)" }?.body, "Two things left today: water, brush teeth.")
    }

    func testNoNudgesWhenIll() {
        let planned = plan([day(sunday, type: .illness, left: [("Read", .evening)], challengeDay: 25)], now: at(sunday, hour: 6))
        XCTAssertEqual(kinds(planned), ["life.milestone.\(sunday)"])
    }

    func testFinanceTitlesStayOffTheLockScreen() {
        let task = ProjectTask(id: "fin.budget", project: .finances, order: 1, title: "Set the monthly budget", hours: 1)
        let planned = plan([day(sunday, task: task)], now: at(sunday, hour: 6))
        XCTAssertFalse(planned.contains { $0.body.lowercased().contains("budget") })
        XCTAssertEqual(planned.first { $0.id == "life.task.\(sunday)" }?.userInfo["task"], "fin.budget")
    }

    func testSundayReviewAndTimesClamped() {
        var prefs = NotificationPreferences()
        prefs.dayOffMorningMinute = 5 * 60
        let planned = plan([day(sunday, reviewDue: true), day(sunday.plus(1), type: .office, reviewDue: true)],
                           now: at(sunday, hour: 6), prefs: prefs)
        XCTAssertNotNil(planned.first { $0.id == "life.review.\(sunday)" })
        XCTAssertNil(planned.first { $0.id == "life.review.\(sunday.plus(1))" }, "Review only on the Sunday itself")
        XCTAssertEqual(planned.first { $0.id == "life.morning.\(sunday)" }?.date, at(sunday, hour: 7))
        XCTAssertEqual(planned.first { $0.id == "life.morning.\(sunday.plus(1))" }?.date, at(sunday.plus(1), hour: 7.5))
    }

    func testPreferencesDecodeTolerantly() throws {
        let prefs = try JSONDecoder().decode(NotificationPreferences.self, from: Data(#"{"evening":false}"#.utf8))
        XCTAssertFalse(prefs.evening)
        XCTAssertTrue(prefs.enabled)
        XCTAssertEqual(prefs.eveningMinute, 20 * 60 + 30)
    }
}

final class WeeklyReviewTests: XCTestCase {
    private let monday = London.day(2026, 12, 7)

    func testSummaryAndObservations() {
        let days = (0..<7).map { offset in
            WeeklyReview.DayFigures(day: monday.plus(offset), essentials: 7, essentialsDone: offset == 2 ? 4 : 7,
                                    completion: offset == 2 ? 0.6 : 1, points: 50, workouts: offset % 2 == 0 ? 1 : 0,
                                    exerciseDone: offset != 2)
        }
        let input = WeeklyReview.Input(week: monday, days: days, previousWeekPoints: 320, tasksCompleted: ["Sort the loft"],
                                       risks: [], weightStartKg: 92.4, weightEndKg: 91.9, photoDays: 7,
                                       moods: [.init(day: monday, mood: 4, energy: 3), .init(day: monday.plus(1), mood: 3, energy: nil)],
                                       previousMoods: [.init(day: monday.plus(-7), mood: 3, energy: 2)])
        let summary = WeeklyReview.summarise(input)
        XCTAssertEqual(summary.completeDays, 6)
        XCTAssertEqual(summary.essentialsDone, 46)
        XCTAssertEqual(summary.points, 350)
        XCTAssertEqual(summary.workouts, 4)
        XCTAssertEqual(summary.exerciseDays, 6)
        XCTAssertEqual(summary.weightChangeKg ?? 0, -0.5, accuracy: 0.001)
        XCTAssertEqual(summary.moodAverage, 3.5)
        XCTAssertEqual(summary.energyAverage, 3)
        XCTAssertEqual(summary.bestDay, monday, "Ties go to the earliest day")

        let lines = WeeklyReview.observations(summary)
        XCTAssertEqual(lines.first, "6 of 7 days had every essential done.")
        XCTAssertTrue(lines.contains("Points up 30 on last week."))
        XCTAssertTrue(lines.contains("Mood averaged 3.5 out of 5 (+0.5 on last week)."))
        XCTAssertFalse(lines.joined().contains("because"))
    }

    func testWhichWeekToReview() {
        let sunday = monday.plus(6)
        XCTAssertEqual(WeeklyReview.weekToReview(today: sunday, reviewed: []), monday)
        let nextMonday = monday.plus(7)
        XCTAssertEqual(WeeklyReview.weekToReview(today: nextMonday, reviewed: []), monday)
        XCTAssertEqual(WeeklyReview.weekToReview(today: nextMonday, reviewed: [monday]), nextMonday)
        XCTAssertEqual(WeeklyReview.weekToReview(today: nextMonday.plus(2), reviewed: []), nextMonday)
    }
}

@MainActor
final class LifeWidgetActionTests: XCTestCase {
    func testTickIsIdempotentAndWaterAdds() throws {
        let container = LifePersistence.makeContainer(inMemory: true)
        let date = London.day(2026, 12, 13).startDate(calendar: London.calendar).addingTimeInterval(9 * 3_600)
        XCTAssertTrue(LifeWidgetActions.complete("alcohol", in: container, at: date))
        XCTAssertFalse(LifeWidgetActions.complete("alcohol", in: container, at: date), "A double tap never double-counts")
        XCTAssertTrue(LifeWidgetActions.addWater(250, in: container, at: date))
        XCTAssertTrue(LifeWidgetActions.addWater(250, in: container, at: date))
        XCTAssertFalse(LifeWidgetActions.addWater(0, in: container, at: date))

        let logs = try ModelContext(container).fetch(FetchDescriptor<HabitLogRecord>())
        XCTAssertEqual(logs.filter { $0.habitID == "alcohol" }.count, 1)
        XCTAssertEqual(logs.filter { $0.habitID == "water" }.reduce(0) { $0 + $1.amount }, 500)
        XCTAssertTrue(logs.allSatisfy { $0.day == "2026-12-13" && $0.source == "widget" })
    }

    func testLondonDayAroundMidnight() {
        // 23:30 UTC on 30 June is 00:30 on 1 July in London.
        let date = Date(timeIntervalSince1970: 1_782_862_200)
        XCTAssertEqual(LifeWidgetActions.londonDay(date), "2026-07-01")
    }

    func testSnapshotUpdatesOptimistically() {
        var snapshot = LifeWidgetSnapshot.placeholder
        let before = snapshot.remainingCount
        snapshot.markDone("alcohol")
        XCTAssertEqual(snapshot.items?.first { $0.id == "alcohol" }?.done, true)
        XCTAssertEqual(snapshot.remainingCount, before - 1)
        snapshot.markDone("alcohol")
        XCTAssertEqual(snapshot.remainingCount, before - 1, "Ticking twice changes nothing")
        snapshot.addWater(1_000)
        XCTAssertEqual(snapshot.water?.value, 2_500)
        XCTAssertEqual(snapshot.items?.first { $0.id == "water" }?.done, true)
    }
}
