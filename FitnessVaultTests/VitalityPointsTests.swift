import XCTest
@testable import FitnessVault

final class VitalityPointsTests: XCTestCase {
    private func workout(_ minutes: Double, bpm: Double?) -> VitalityWorkout {
        VitalityWorkout(start: .now, minutes: minutes, averageHeartRate: bpm, title: "Strength")
    }

    func testStepLevels() {
        XCTAssertEqual(VitalityRules.stepPoints(6_999), 0)
        XCTAssertEqual(VitalityRules.stepPoints(7_000), 3)
        XCTAssertEqual(VitalityRules.stepPoints(9_999), 3)
        XCTAssertEqual(VitalityRules.stepPoints(10_000), 5)
        XCTAssertEqual(VitalityRules.stepPoints(12_499), 5)
        XCTAssertEqual(VitalityRules.stepPoints(12_500), 8)
        XCTAssertEqual(VitalityRules.stepPoints(30_000), 8)
    }

    /// Age 40: maximum 180 bpm, so 60% is 108 and 70% is 126.
    func testHeartRateWorkouts() {
        XCTAssertEqual(VitalityRules.workoutPoints(workout(30, bpm: 108), age: 40), 5)
        XCTAssertEqual(VitalityRules.workoutPoints(workout(30, bpm: 126), age: 40), 8)
        XCTAssertEqual(VitalityRules.workoutPoints(workout(60, bpm: 108), age: 40), 8)
        XCTAssertEqual(VitalityRules.workoutPoints(workout(29, bpm: 150), age: 40), 0)
        XCTAssertEqual(VitalityRules.workoutPoints(workout(45, bpm: 107), age: 40), 0)
        XCTAssertEqual(VitalityRules.workoutPoints(workout(45, bpm: nil), age: 40), 0)
        XCTAssertEqual(VitalityRules.workoutPoints(workout(45, bpm: 150), age: nil), 0)
    }

    func testOnlyTheBestActivityCountsAndTheDayIsCappedAtEight() {
        let input = VitalityDayInput(steps: 10_500, workouts: [workout(30, bpm: 110), workout(40, bpm: 130)])
        let score = VitalityRules.score(input, age: 40)
        XCTAssertEqual(score.stepPoints, 5)
        XCTAssertEqual(score.workoutPoints, 8)
        XCTAssertEqual(score.points, 8)
        XCTAssertEqual(score.bestWorkout?.minutes, 40)
    }

    func testWeekIsCappedAtFortyMondayToSunday() {
        let monday = London.day(2026, 12, 7)
        var points: [DayKey: Int] = [:]
        for offset in 0..<7 { points[monday.plus(offset)] = 8 }
        points[monday.plus(7)] = 8 // the next Monday starts a new week
        let counted = VitalityRules.counted(points)
        XCTAssertEqual((0..<7).compactMap { counted[monday.plus($0)] }.reduce(0, +), 40)
        XCTAssertEqual(counted[monday.plus(4)], 8)
        XCTAssertEqual(counted[monday.plus(5)], 0)
        XCTAssertEqual(counted[monday.plus(6)], 0)
        XCTAssertEqual(counted[monday.plus(7)], 8)
    }

    func testAgeOnADay() {
        let born = DateComponents(year: 1988, month: 6, day: 14)
        XCTAssertEqual(VitalityRules.age(born: born, on: London.day(2026, 6, 13)), 37)
        XCTAssertEqual(VitalityRules.age(born: born, on: London.day(2026, 6, 14)), 38)
    }
}
