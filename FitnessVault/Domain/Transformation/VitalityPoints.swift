import Foundation

/// One workout as Vitality sees it: how long it lasted and its average heart rate.
struct VitalityWorkout: Hashable, Sendable {
    var start: Date
    var minutes: Double
    /// Average beats per minute across the workout, when the Watch recorded heart rate.
    var averageHeartRate: Double?
    var title: String
}

/// What one day's Vitality activity points are worked out from.
struct VitalityDayInput: Hashable, Sendable {
    var steps = 0
    var workouts: [VitalityWorkout] = []
}

/// Why a day scored what it did.
struct VitalityDayScore: Hashable, Sendable {
    /// Points from steps alone.
    var stepPoints: Int
    /// The best single workout's points, and that workout.
    var workoutPoints: Int
    var bestWorkout: VitalityWorkout?
    /// The day's points before the weekly cap: the highest-scoring activity, never more than 8.
    var points: Int { min(VitalityRules.dailyCap, max(stepPoints, workoutPoints)) }
}

/// Vitality UK's activity points, as the Vitality app awards them:
///
/// - **Steps**: 7,000 → 3 points, 10,000 → 5, 12,500 → 8.
/// - **Heart rate**, per workout, against your age-related maximum (220 − age):
///   30 minutes averaging 60% → 5 points; 30 minutes averaging 70% → 8; 60 minutes averaging 60% → 8.
/// - Only the **highest-scoring activity** of the day counts: activities don't add up.
/// - At most **8 points a day** and **40 a week** (Monday to Sunday).
///
/// Gym check-ins and parkrun need Vitality's own partner records, so they aren't counted here.
enum VitalityRules {
    static let dailyCap = 8
    static let weeklyCap = 40

    static func stepPoints(_ steps: Int) -> Int {
        switch steps {
        case 12_500...: 8
        case 10_000...: 5
        case 7_000...: 3
        default: 0
        }
    }

    static func maximumHeartRate(age: Int) -> Double { Double(220 - age) }

    /// Points for one workout, or 0 without heart rate or a known age.
    static func workoutPoints(_ workout: VitalityWorkout, age: Int?) -> Int {
        guard let age, age > 0, let average = workout.averageHeartRate, average > 0 else { return 0 }
        let share = average / maximumHeartRate(age: age)
        if workout.minutes >= 60 && share >= 0.6 { return 8 }
        if workout.minutes >= 30 && share >= 0.7 { return 8 }
        if workout.minutes >= 30 && share >= 0.6 { return 5 }
        return 0
    }

    static func score(_ input: VitalityDayInput, age: Int?) -> VitalityDayScore {
        let scored = input.workouts.map { ($0, workoutPoints($0, age: age)) }
        let best = scored.max { $0.1 < $1.1 }
        return VitalityDayScore(stepPoints: stepPoints(input.steps), workoutPoints: best?.1 ?? 0,
                                bestWorkout: (best?.1 ?? 0) > 0 ? best?.0 : nil)
    }

    /// The points each day actually counts for once the 40-a-week cap is applied, Monday first.
    /// A day after the cap is reached counts 0 even if it scored.
    static func counted(_ points: [DayKey: Int]) -> [DayKey: Int] {
        var result: [DayKey: Int] = [:]
        var used: [DayKey: Int] = [:]
        for day in points.keys.sorted() {
            let week = day.weekStart
            let room = max(0, weeklyCap - used[week, default: 0])
            let counted = min(room, min(dailyCap, points[day] ?? 0))
            result[day] = counted
            used[week, default: 0] += counted
        }
        return result
    }

    /// Age in whole years on `day`.
    static func age(born: DateComponents, on day: DayKey) -> Int? {
        guard let year = born.year, let month = born.month, let date = born.day else { return nil }
        var age = day.year - year
        if (day.month, day.day) < (month, date) { age -= 1 }
        return age > 0 && age < 130 ? age : nil
    }
}
