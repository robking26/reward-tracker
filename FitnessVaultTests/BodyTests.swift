import XCTest
@testable import FitnessVault

final class BodyStatsTests: XCTestCase {
    private func at(_ day: DayKey, hour: Double = 8) -> Date {
        day.startDate(calendar: London.calendar).addingTimeInterval(hour * 3_600)
    }

    func testUnitsFormatAndConvert() {
        let kg = WeightUnit.kilograms(stones: 14, pounds: 7)
        XCTAssertEqual(kg, 92.08, accuracy: 0.01)
        XCTAssertEqual(WeightUnit.stonesPounds.format(kg), "14 st 7 lb")
        XCTAssertEqual(WeightUnit.kilograms.format(92.5), "92.5 kg")
        XCTAssertEqual(WeightUnit.kilograms.formatChange(-1.24), "-1.2 kg")
        let split = WeightUnit.stonesAndPounds(kg)
        XCTAssertEqual(split.stones, 14)
        XCTAssertEqual(split.pounds, 7, accuracy: 0.01)
    }

    func testYourEntryReplacesHealthOnTheSameDay() {
        let day = London.day(2026, 12, 13)
        let health = [BodyEntry(date: at(day, hour: 7), kilograms: 93, bodyFatPercent: 24, source: .health),
                      BodyEntry(date: at(day.plus(7)), kilograms: 92.4, source: .health)]
        let manual = [BodyEntry(date: at(day, hour: 9), kilograms: 92.6)]
        let merged = BodyStats.merge(manual: manual, health: health)
        let weights = BodyStats.dailyWeights(merged)
        XCTAssertEqual(weights.count, 2)
        XCTAssertEqual(weights[0].kg, 92.6, "Your correction wins")
        XCTAssertEqual(BodyStats.dailyBodyFat(merged).first?.percent, 24, "Health's body fat stays when you only corrected weight")
        XCTAssertTrue(BodyStats.hasCheckIn(merged, on: day))
        XCTAssertFalse(BodyStats.hasCheckIn(merged, on: day.plus(1)))
    }

    func testTrendSmoothsAndSummaryIsHonest() {
        let start = London.day(2026, 12, 6)
        let readings = [93.0, 92.6, 92.9, 92.0, 91.8, 91.9, 91.2]
        let entries = readings.enumerated().map { BodyEntry(date: at(start.plus($0.offset * 7)), kilograms: $0.element) }
        let summary = BodyStats.summary(entries, today: start.plus(42))!
        XCTAssertEqual(summary.startKg, 93)
        XCTAssertEqual(summary.latestKg, 91.2)
        XCTAssertGreaterThan(summary.trendKg, 91.2, "The trend lags a single low reading")
        XCTAssertLessThan(summary.totalChange, 0)
        XCTAssertNotNil(summary.fourWeekChange)
        XCTAssertTrue(summary.withinNormalFluctuation)
        XCTAssertTrue(summary.direction.contains("down"))
        XCTAssertNil(BodyStats.summary([], today: start))
    }

    func testCaloriesAreConservative() {
        var profile = CalorieProfile()
        profile.age = 32
        profile.heightCm = 178
        profile.activity = .moderate
        profile.lossPerWeekKg = 0.5
        let result = CalorieCalculator.calculate(profile, weightKg: 92.5)
        // 10×92.5 + 6.25×178 − 5×32 + 5 = 1882.5
        XCTAssertEqual(result.bmr, 1_883)
        XCTAssertEqual(result.maintenance, 2_918)
        XCTAssertNotNil(result.lossRange)
        XCTAssertGreaterThanOrEqual(result.lossRange!.lowerBound, result.floor)
        XCTAssertEqual(result.lossRange!.lowerBound % 50, 0)

        profile.lossPerWeekKg = 2
        let capped = CalorieCalculator.calculate(profile, weightKg: 70)
        XCTAssertEqual(capped.rateUsed, 0.7, accuracy: 0.001, "Capped at 1% of body weight")
        XCTAssertTrue(capped.assumptions.contains { $0.contains("capped") })

        profile.lossPerWeekKg = 0
        XCTAssertNil(CalorieCalculator.calculate(profile).lossRange)

        profile.manualMaintenance = 2_500
        XCTAssertEqual(CalorieCalculator.calculate(profile).maintenance, 2_500)
    }

    func testOldSavedStateStillDecodes() throws {
        let data = Data("{}".utf8)
        let profile = try JSONDecoder().decode(CalorieProfile.self, from: data)
        XCTAssertEqual(profile.age, 32)
        let settings = try JSONDecoder().decode(BodySettings.self, from: data)
        XCTAssertEqual(settings.unit, .stonesPounds)
        let state = try JSONDecoder().decode(LifeState.self, from: data)
        XCTAssertTrue(state.body.isEmpty)
        XCTAssertTrue(state.achievements.isEmpty)
    }
}

final class AchievementTests: XCTestCase {
    private let timeline = Timeline()

    private func input(today: DayKey, completion: [DayKey: Double] = [:], alcoholFree: Set<DayKey> = [],
                       gymDays: Set<DayKey> = []) -> AchievementRules.Input {
        AchievementRules.Input(today: today, completion: completion, alcoholFree: alcoholFree, gymDays: gymDays,
                               laundryCleared: false, projectsDone: [], lifeResetDone: false, timeline: timeline)
    }

    func testDaysAndWeeks() {
        let start = London.day(2026, 12, 10)
        var completion: [DayKey: Double] = [:]
        for offset in 0..<7 { completion[start.plus(offset)] = 0.85 }
        var earned = AchievementRules.earned(input(today: start.plus(7), completion: completion))
        XCTAssertTrue(earned.contains(.firstConsistentWeek))
        XCTAssertFalse(earned.contains(.firstCompleteDay))
        completion[start.plus(3)] = 1
        earned = AchievementRules.earned(input(today: start.plus(7), completion: completion))
        XCTAssertTrue(earned.contains(.firstCompleteDay))
        completion[start.plus(4)] = 0.5
        earned = AchievementRules.earned(input(today: start.plus(7), completion: completion))
        XCTAssertFalse(earned.contains(.firstConsistentWeek), "A gap breaks the run")
    }

    func testGymWeekNeedsTwoSessionsInOneWeek() {
        let monday = London.day(2027, 1, 4)
        XCTAssertFalse(AchievementRules.earned(input(today: monday.plus(14), gymDays: [monday.plus(6), monday.plus(7)]))
            .contains(.firstGymWeek), "Sunday and the next Monday are different weeks")
        XCTAssertTrue(AchievementRules.earned(input(today: monday.plus(14), gymDays: [monday, monday.plus(2)])).contains(.firstGymWeek))
    }

    func testAlcoholFreeAndDryJanuary() {
        let year = Timeline.dryJanuary.year
        let january = Set(London.day(year, 1, 1).through(London.day(year, 1, 31)))
        XCTAssertTrue(AchievementRules.earned(input(today: London.day(year, 1, 10), alcoholFree: january)).contains(.sevenDaysAlcoholFree))
        XCTAssertFalse(AchievementRules.earned(input(today: London.day(year, 1, 31), alcoholFree: january)).contains(.dryJanuary),
                       "Only once January is over")
        XCTAssertTrue(AchievementRules.earned(input(today: London.day(year, 2, 1), alcoholFree: january)).contains(.dryJanuary))
        var missed = january
        missed.remove(London.day(year, 1, 15))
        XCTAssertFalse(AchievementRules.earned(input(today: London.day(year, 2, 1), alcoholFree: missed)).contains(.dryJanuary))
        XCTAssertEqual(AchievementRules.currentStreak(january, today: London.day(year, 1, 31)), 31)
        XCTAssertEqual(AchievementRules.currentStreak(missed, today: London.day(year, 1, 31)), 16)
    }

    func testChallengeMilestonesCountFromDayOneWithoutGaps() {
        var completion: [DayKey: Double] = [:]
        for number in 1...30 { completion[timeline.challengeDay(number)] = 1 }
        var earned = AchievementRules.earned(input(today: timeline.challengeDay(31), completion: completion))
        XCTAssertTrue(earned.contains(.day25))
        XCTAssertFalse(earned.contains(.day50))
        completion[timeline.challengeDay(10)] = 0.9
        earned = AchievementRules.earned(input(today: timeline.challengeDay(31), completion: completion))
        XCTAssertFalse(earned.contains(.day25))
    }
}

final class PhotoCatalogueTests: XCTestCase {
    private let folder = URL(fileURLWithPath: "/tmp/photos", isDirectory: true)

    private func ref(_ name: String) -> PhotoRef? { PhotoRef.parse(folder.appendingPathComponent(name)) }

    func testParsesFileNames() {
        let front = ref("2026-12-10-071500.jpg")
        XCTAssertEqual(front?.day, London.day(2026, 12, 10))
        XCTAssertEqual(front?.view, .front)
        XCTAssertEqual(ref("2026-12-10-071530-side.jpg")?.view, .side)
        XCTAssertEqual(ref("2026-12-10-071545-back.jpg")?.view, .back)
        XCTAssertNil(ref("holiday.jpg"))
        let hour = London.calendar.component(.hour, from: front!.taken)
        XCTAssertEqual(hour, 7, "Times are UK time")
    }

    func testPrimariesPairsAndGroups() {
        let timeline = Timeline()
        let names = ["2026-12-10-070000.jpg", "2026-12-10-080000.jpg", "2026-12-10-080500-side.jpg",
                     "2026-12-17-070000.jpg", "2027-01-05-070000.jpg"]
        let photos = names.compactMap(ref)
        let primaries = PhotoCatalogue.primaries(photos)
        XCTAssertEqual(primaries.count, 3, "One front photo per day")
        XCTAssertEqual(primaries.first?.url.lastPathComponent, "2026-12-10-080000.jpg", "The latest front photo of the day")
        let pair = PhotoCatalogue.pair(.startToLatest, primaries: primaries, timeline: timeline)
        XCTAssertEqual(pair?.0.day, London.day(2026, 12, 10))
        XCTAssertEqual(pair?.1.day, London.day(2027, 1, 5))
        XCTAssertNil(PhotoCatalogue.pair(.day1to75, primaries: primaries, timeline: timeline))
        XCTAssertEqual(PhotoCatalogue.nearest(to: London.day(2026, 12, 15), in: primaries)?.day, London.day(2026, 12, 17))
        XCTAssertNil(PhotoCatalogue.nearest(to: London.day(2026, 12, 25), in: primaries))
        let phases = PhotoCatalogue.byPhase(primaries, timeline: timeline)
        XCTAssertEqual(phases.first?.phase, "December reset")
        XCTAssertEqual(phases.count, 2)
        let weeks = PhotoCatalogue.byWeek(primaries)
        XCTAssertEqual(weeks.count, 3)
        XCTAssertEqual(weeks.first?.week, London.day(2027, 1, 4), "Newest week first")
    }
}
