import Foundation

// MARK: - Units

enum WeightUnit: String, Codable, CaseIterable, Sendable {
    case stonesPounds, kilograms

    var title: String {
        switch self {
        case .stonesPounds: "Stone and pounds"
        case .kilograms: "Kilograms"
        }
    }

    static let kilogramsPerPound = 0.45359237
    static let poundsPerStone = 14.0

    /// Kilograms are used for every calculation; this is only for display.
    func format(_ kg: Double) -> String {
        switch self {
        case .kilograms:
            return String(format: "%.1f kg", kg)
        case .stonesPounds:
            let pounds = (kg / Self.kilogramsPerPound).rounded()
            let stones = Int(pounds / Self.poundsPerStone)
            let rest = Int(pounds) - stones * Int(Self.poundsPerStone)
            return "\(stones) st \(rest) lb"
        }
    }

    /// A change, signed. Pounds for stone users, as "-1 st 3 lb" reads badly.
    func formatChange(_ kg: Double) -> String {
        switch self {
        case .kilograms:
            return String(format: "%+.1f kg", kg)
        case .stonesPounds:
            let pounds = kg / Self.kilogramsPerPound
            return String(format: "%+.1f lb", pounds)
        }
    }

    static func kilograms(stones: Int, pounds: Double) -> Double {
        (Double(stones) * poundsPerStone + pounds) * kilogramsPerPound
    }

    static func stonesAndPounds(_ kg: Double) -> (stones: Int, pounds: Double) {
        let total = kg / kilogramsPerPound
        let stones = Int(total / poundsPerStone)
        return (stones, total - Double(stones) * poundsPerStone)
    }
}

// MARK: - Weigh-ins

struct BodyEntry: Hashable, Codable, Sendable, Identifiable {
    enum Source: String, Codable, Sendable { case manual, health }

    var id = UUID()
    var date: Date
    var kilograms: Double?
    var bodyFatPercent: Double?
    var source: Source = .manual
    var day: String { DayKey(date, calendar: London.calendar).description }
}

struct BodySettings: Hashable, Codable, Sendable {
    var unit: WeightUnit = .stonesPounds
    var targetLowKg: Double?
    var targetHighKg: Double?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        unit = try c.decodeIfPresent(WeightUnit.self, forKey: .unit) ?? .stonesPounds
        targetLowKg = try c.decodeIfPresent(Double.self, forKey: .targetLowKg)
        targetHighKg = try c.decodeIfPresent(Double.self, forKey: .targetHighKg)
    }
}

enum BodyStats {
    /// Your own entries win over Apple Health's on the same day (manual correction).
    static func merge(manual: [BodyEntry], health: [BodyEntry]) -> [BodyEntry] {
        let corrected = Set(manual.filter { $0.kilograms != nil }.map(\.day))
        let correctedFat = Set(manual.filter { $0.bodyFatPercent != nil }.map(\.day))
        let fromHealth = health.compactMap { entry -> BodyEntry? in
            var copy = entry
            if corrected.contains(entry.day) { copy.kilograms = nil }
            if correctedFat.contains(entry.day) { copy.bodyFatPercent = nil }
            return copy.kilograms == nil && copy.bodyFatPercent == nil ? nil : copy
        }
        return (manual + fromHealth).sorted { $0.date < $1.date }
    }

    /// One weight per day (the last reading), oldest first.
    static func dailyWeights(_ entries: [BodyEntry]) -> [(day: DayKey, kg: Double)] {
        var byDay: [String: (Date, Double)] = [:]
        for entry in entries {
            guard let kg = entry.kilograms else { continue }
            if let existing = byDay[entry.day], existing.0 > entry.date { continue }
            byDay[entry.day] = (entry.date, kg)
        }
        return byDay.compactMap { key, value in DayKey(string: key).map { ($0, value.1) } }.sorted { $0.day < $1.day }
    }

    static func dailyBodyFat(_ entries: [BodyEntry]) -> [(day: DayKey, percent: Double)] {
        var byDay: [String: (Date, Double)] = [:]
        for entry in entries {
            guard let fat = entry.bodyFatPercent else { continue }
            if let existing = byDay[entry.day], existing.0 > entry.date { continue }
            byDay[entry.day] = (entry.date, fat)
        }
        return byDay.compactMap { key, value in DayKey(string: key).map { ($0, value.1) } }.sorted { $0.day < $1.day }
    }

    /// An exponentially smoothed trend that ignores day-to-day water and food swings.
    static func trend(_ weights: [(day: DayKey, kg: Double)], smoothing: Double = 0.3) -> [(day: DayKey, kg: Double)] {
        var result: [(day: DayKey, kg: Double)] = []
        var current: Double?
        for point in weights {
            let next = current.map { $0 + smoothing * (point.kg - $0) } ?? point.kg
            current = next
            result.append((point.day, next))
        }
        return result
    }

    struct Summary: Hashable, Sendable {
        var startKg: Double
        var latestKg: Double
        var trendKg: Double
        var totalChange: Double
        var fourWeekChange: Double?
        /// The latest reading is within normal day-to-day fluctuation of the trend.
        var withinNormalFluctuation: Bool
        var direction: String
    }

    static let normalFluctuationKg = 1.0

    static func summary(_ entries: [BodyEntry], today: DayKey) -> Summary? {
        let weights = dailyWeights(entries)
        guard let first = weights.first, let latest = weights.last else { return nil }
        let smoothed = trend(weights)
        let trendNow = smoothed.last?.kg ?? latest.kg
        let fourWeeksAgo = today.plus(-28)
        let earlier = smoothed.last { $0.day <= fourWeeksAgo }
        let change = earlier.map { trendNow - $0.kg }
        let direction: String = {
            guard let change else { return "Not enough history for a trend yet" }
            if abs(change) < 0.5 { return "Steady over the last four weeks" }
            return change < 0 ? "Trending down over the last four weeks" : "Trending up over the last four weeks"
        }()
        return Summary(startKg: first.kg, latestKg: latest.kg, trendKg: trendNow, totalChange: trendNow - first.kg,
                       fourWeekChange: change, withinNormalFluctuation: abs(latest.kg - trendNow) <= normalFluctuationKg,
                       direction: direction)
    }

    static func hasCheckIn(_ entries: [BodyEntry], on day: DayKey) -> Bool {
        entries.contains { $0.day == day.description && $0.kilograms != nil }
    }
}

// MARK: - Calorie calculator (Mifflin–St Jeor)

enum Sex: String, Codable, CaseIterable, Sendable {
    case male, female

    var title: String { self == .male ? "Male" : "Female" }
}

enum ActivityFactor: String, Codable, CaseIterable, Sendable {
    case sedentary, light, moderate, active, veryActive

    var multiplier: Double {
        switch self {
        case .sedentary: 1.2
        case .light: 1.375
        case .moderate: 1.55
        case .active: 1.725
        case .veryActive: 1.9
        }
    }

    var title: String {
        switch self {
        case .sedentary: "Mostly sitting"
        case .light: "Light (1–3 workouts a week)"
        case .moderate: "Moderate (3–5 a week)"
        case .active: "Active (6–7 a week)"
        case .veryActive: "Very active (twice a day)"
        }
    }
}

struct CalorieProfile: Hashable, Codable, Sendable {
    var age = 32
    var sex: Sex = .male
    var heightCm = 178.0
    /// Used when there's no weigh-in yet.
    var weightKg = 92.5
    var activity: ActivityFactor = .moderate
    /// Desired loss per week in kg (0 = maintain).
    var lossPerWeekKg = 0.5
    /// Your own maintenance figure, if you'd rather use one.
    var manualMaintenance: Int?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        age = try c.decodeIfPresent(Int.self, forKey: .age) ?? 32
        sex = try c.decodeIfPresent(Sex.self, forKey: .sex) ?? .male
        heightCm = try c.decodeIfPresent(Double.self, forKey: .heightCm) ?? 178
        weightKg = try c.decodeIfPresent(Double.self, forKey: .weightKg) ?? 92.5
        activity = try c.decodeIfPresent(ActivityFactor.self, forKey: .activity) ?? .moderate
        lossPerWeekKg = try c.decodeIfPresent(Double.self, forKey: .lossPerWeekKg) ?? 0.5
        manualMaintenance = try c.decodeIfPresent(Int.self, forKey: .manualMaintenance)
    }
}

enum CalorieCalculator {
    /// Energy in a kilogram of body weight, the usual planning figure.
    static let kcalPerKg = 7_700.0
    /// The most the calculator will plan to lose: 1% of body weight a week, and never more than 1 kg.
    static func maximumLossPerWeek(weightKg: Double) -> Double { min(1, weightKg * 0.01) }

    struct Result: Hashable, Sendable {
        var bmr: Int
        var maintenance: Int
        /// A conservative range for the chosen rate, or nil when maintaining.
        var lossRange: ClosedRange<Int>?
        var floor: Int
        var rateUsed: Double
        var assumptions: [String]
    }

    static func bmr(_ profile: CalorieProfile, weightKg: Double) -> Double {
        10 * weightKg + 6.25 * profile.heightCm - 5 * Double(profile.age) + (profile.sex == .male ? 5 : -161)
    }

    static func calculate(_ profile: CalorieProfile, weightKg: Double? = nil) -> Result {
        let weight = weightKg ?? profile.weightKg
        let base = bmr(profile, weightKg: weight)
        let estimated = base * profile.activity.multiplier
        let maintenance = Double(profile.manualMaintenance ?? Int(estimated.rounded()))
        let rate = min(max(0, profile.lossPerWeekKg), maximumLossPerWeek(weightKg: weight))
        // Never plan to eat below your resting energy, or below a sensible minimum.
        let floor = max(base, profile.sex == .male ? 1_500 : 1_200)
        var range: ClosedRange<Int>?
        if rate > 0 {
            let deficit = rate * kcalPerKg / 7
            let low = max(floor, maintenance - deficit - 100)
            let high = max(low, maintenance - deficit + 100)
            range = Int(round50(low))...Int(round50(high))
        }
        var assumptions = [
            "Mifflin–St Jeor: \(Int(weight.rounded())) kg, \(Int(profile.heightCm)) cm, age \(profile.age), \(profile.sex.title.lowercased()).",
            "Activity: \(profile.activity.title.lowercased()) (×\(String(format: "%g", profile.activity.multiplier))).",
            "About 7,700 kcal per kg of body weight.",
            "Never below your resting energy (\(Int(base.rounded())) kcal) or \(profile.sex == .male ? "1,500" : "1,200") kcal.",
        ]
        if profile.manualMaintenance != nil { assumptions.insert("Using your own maintenance figure.", at: 0) }
        if rate < profile.lossPerWeekKg { assumptions.append("Rate capped at \(String(format: "%.2g", rate)) kg a week (1% of body weight, up to 1 kg).") }
        return Result(bmr: Int(base.rounded()), maintenance: Int(maintenance.rounded()), lossRange: range, floor: Int(floor.rounded()),
                      rateUsed: rate, assumptions: assumptions)
    }

    private static func round50(_ value: Double) -> Double { (value / 50).rounded() * 50 }
}

// MARK: - Achievements

enum Achievement: String, Codable, CaseIterable, Sendable, Identifiable {
    case firstCompleteDay, firstConsistentWeek, firstGymWeek, sevenDaysAlcoholFree, dryJanuary, laundryCleared
    case houseDone, financesDone, digitalDone, vanDone, lifeResetDone, day25, day50, day75, firstMaintenanceMonth

    var id: String { rawValue }

    var title: String {
        switch self {
        case .firstCompleteDay: "First complete day"
        case .firstConsistentWeek: "First consistent week"
        case .firstGymWeek: "First week back in the gym"
        case .sevenDaysAlcoholFree: "Seven days alcohol-free"
        case .dryJanuary: "Dry January"
        case .laundryCleared: "Laundry backlog cleared"
        case .houseDone: "House ready"
        case .financesDone: "Finances consolidated"
        case .digitalDone: "Digital sorted"
        case .vanDone: "Van finished"
        case .lifeResetDone: "Life Reset complete"
        case .day25: "75 Hard: Day 25"
        case .day50: "75 Hard: Day 50"
        case .day75: "75 Hard: Day 75"
        case .firstMaintenanceMonth: "First month of maintenance"
        }
    }

    var detail: String {
        switch self {
        case .firstCompleteDay: "Every essential done in one day."
        case .firstConsistentWeek: "Seven days in a row at 80% or more."
        case .firstGymWeek: "Two gym sessions in one week."
        case .sevenDaysAlcoholFree: "A full week without alcohol."
        case .dryJanuary: "No alcohol from 1 to 31 January."
        case .laundryCleared: "All 12 backlog loads done."
        case .houseDone: "The house is ready for market."
        case .financesDone: "Accounts consolidated."
        case .digitalDone: "Phone, email and files in order."
        case .vanDone: "The van is finished."
        case .lifeResetDone: "Every mandatory project done."
        case .day25: "A third of the way."
        case .day50: "Two thirds done."
        case .day75: "The whole challenge."
        case .firstMaintenanceMonth: "A month of keeping it going."
        }
    }

    var symbol: String {
        switch self {
        case .firstCompleteDay: "checkmark.seal.fill"
        case .firstConsistentWeek: "calendar.badge.checkmark"
        case .firstGymWeek: "dumbbell.fill"
        case .sevenDaysAlcoholFree, .dryJanuary: "wineglass"
        case .laundryCleared: "washer.fill"
        case .houseDone: "house.fill"
        case .financesDone: "sterlingsign.circle.fill"
        case .digitalDone: "iphone"
        case .vanDone: "bus.fill"
        case .lifeResetDone: "star.circle.fill"
        case .day25, .day50, .day75: "flame.fill"
        case .firstMaintenanceMonth: "leaf.fill"
        }
    }
}

enum AchievementRules {
    struct Input: Sendable {
        var today: DayKey
        /// Essential completion per finished day (0…1), days up to yesterday plus today.
        var completion: [DayKey: Double]
        /// Days the alcohol-free habit was ticked.
        var alcoholFree: Set<DayKey>
        /// Days with a finished gym session.
        var gymDays: Set<DayKey>
        var laundryCleared: Bool
        var projectsDone: Set<ProjectID>
        var lifeResetDone: Bool
        var timeline: Timeline
    }

    static func earned(_ input: Input) -> Set<Achievement> {
        var result = Set<Achievement>()
        let days = input.completion.keys.sorted()
        if input.completion.values.contains(where: { $0 >= 0.999 }) { result.insert(.firstCompleteDay) }
        if longestRun(days.filter { (input.completion[$0] ?? 0) >= 0.8 }) >= 7 { result.insert(.firstConsistentWeek) }
        let weeks = Dictionary(grouping: input.gymDays, by: \.weekStart)
        if weeks.values.contains(where: { $0.count >= 2 }) { result.insert(.firstGymWeek) }
        if longestRun(Array(input.alcoholFree).sorted()) >= 7 { result.insert(.sevenDaysAlcoholFree) }
        let january = London.day(Timeline.dryJanuary.year, 1, 1).through(London.day(Timeline.dryJanuary.year, 1, 31))
        if input.today > january[january.count - 1], january.allSatisfy(input.alcoholFree.contains) { result.insert(.dryJanuary) }
        if input.laundryCleared { result.insert(.laundryCleared) }
        let projects: [(ProjectID, Achievement)] = [(.house, .houseDone), (.finances, .financesDone), (.digital, .digitalDone), (.van, .vanDone)]
        for (project, achievement) in projects where input.projectsDone.contains(project) { result.insert(achievement) }
        if input.lifeResetDone { result.insert(.lifeResetDone) }
        // Challenge days count only when they were complete, from Day 1 without a gap.
        let challenge = (1...Timeline.challengeLength).map { input.timeline.challengeDay($0) }
        let completeRun = challenge.prefix { (input.completion[$0] ?? 0) >= 0.999 }.count
        if completeRun >= 25 { result.insert(.day25) }
        if completeRun >= 50 { result.insert(.day50) }
        if completeRun >= 75 { result.insert(.day75) }
        if input.timeline.maintenanceStart.days(to: input.today) >= 30 { result.insert(.firstMaintenanceMonth) }
        return result
    }

    /// The longest run of consecutive days in a sorted list.
    static func longestRun(_ sorted: [DayKey]) -> Int {
        var best = 0
        var run = 0
        var previous: DayKey?
        for day in sorted {
            run = (previous.map { $0.plus(1) == day } ?? false) ? run + 1 : 1
            best = max(best, run)
            previous = day
        }
        return best
    }

    /// The current alcohol-free streak, counting today only once it's ticked.
    static func currentStreak(_ days: Set<DayKey>, today: DayKey) -> Int {
        var day = days.contains(today) ? today : today.plus(-1)
        var count = 0
        while days.contains(day) {
            count += 1
            day = day.plus(-1)
        }
        return count
    }
}

// MARK: - Progress photos (organised by date, never analysed)

enum PhotoView: String, Codable, CaseIterable, Sendable {
    case front, side, back

    var title: String { rawValue.capitalized }
}

struct PhotoRef: Hashable, Sendable, Identifiable {
    var url: URL
    var day: DayKey
    var taken: Date
    var view: PhotoView

    var id: URL { url }

    /// Files are named `yyyy-MM-dd-HHmmss.jpg`, with `-side` or `-back` for the optional views.
    static func parse(_ url: URL) -> PhotoRef? {
        let name = url.deletingPathExtension().lastPathComponent
        let parts = name.split(separator: "-")
        guard parts.count >= 4, let day = DayKey(string: String(name.prefix(10))) else { return nil }
        let time = String(parts[3])
        let view = parts.count >= 5 ? PhotoView(rawValue: String(parts[4])) ?? .front : .front
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB_POSIX")
        formatter.timeZone = London.calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let taken = formatter.date(from: "\(name.prefix(10))-\(time)") ?? day.startDate(calendar: London.calendar)
        return PhotoRef(url: url, day: day, taken: taken, view: view)
    }
}

enum PhotoComparison: String, CaseIterable, Sendable, Identifiable {
    case startToLatest, prepToChallenge, day1to25, day1to50, day1to75

    var id: String { rawValue }

    var title: String {
        switch self {
        case .startToLatest: "First and latest"
        case .prepToChallenge: "Start of prep and Day 1"
        case .day1to25: "Day 1 and Day 25"
        case .day1to50: "Day 1 and Day 50"
        case .day1to75: "Day 1 and Day 75"
        }
    }
}

enum PhotoCatalogue {
    /// The main photo for each day: the latest front photo taken that day.
    static func primaries(_ photos: [PhotoRef]) -> [PhotoRef] {
        let fronts = photos.filter { $0.view == .front }
        let byDay = Dictionary(grouping: fronts, by: \.day)
        return byDay.values.compactMap { $0.max { $0.taken < $1.taken } }.sorted { $0.day < $1.day }
    }

    /// The main photo closest to a day, within `tolerance` days either side.
    static func nearest(to day: DayKey, in primaries: [PhotoRef], tolerance: Int = 3) -> PhotoRef? {
        primaries.filter { abs($0.day.days(to: day)) <= tolerance }
            .min { abs($0.day.days(to: day)) < abs($1.day.days(to: day)) }
    }

    static func pair(_ comparison: PhotoComparison, primaries: [PhotoRef], timeline: Timeline) -> (PhotoRef, PhotoRef)? {
        let first: PhotoRef?
        let second: PhotoRef?
        switch comparison {
        case .startToLatest:
            first = primaries.first
            second = primaries.last
        case .prepToChallenge:
            first = nearest(to: Timeline.prepStart, in: primaries, tolerance: 7)
            second = nearest(to: timeline.challengeStart, in: primaries)
        case .day1to25, .day1to50, .day1to75:
            let number = comparison == .day1to25 ? 25 : (comparison == .day1to50 ? 50 : 75)
            first = nearest(to: timeline.challengeStart, in: primaries)
            second = nearest(to: timeline.challengeDay(number), in: primaries)
        }
        guard let first, let second, first.url != second.url else { return nil }
        return (first, second)
    }

    /// Main photos grouped by the phase of the journey they were taken in, in order.
    static func byPhase(_ primaries: [PhotoRef], timeline: Timeline) -> [(phase: String, photos: [PhotoRef])] {
        var order: [String] = []
        var groups: [String: [PhotoRef]] = [:]
        for photo in primaries {
            let title = phaseTitle(photo.day, timeline: timeline)
            if groups[title] == nil { order.append(title) }
            groups[title, default: []].append(photo)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }

    static func phaseTitle(_ day: DayKey, timeline: Timeline) -> String {
        if let number = timeline.challengeDayNumber(on: day) {
            switch number {
            case 1: return "75 Hard: Day 1"
            case 2...25: return "75 Hard: Days 2–25"
            case 26...50: return "75 Hard: Days 26–50"
            default: return "75 Hard: Days 51–75"
            }
        }
        switch timeline.mode(on: day) {
        case .reset: return "December reset"
        case .build: return day > Timeline.lifeResetDeadline ? "Life Reset done, final week" : "January preparation"
        case .execute: return "75 Hard"
        case .maintain: return "Maintenance"
        }
    }

    /// Main photos grouped by week (Monday), newest week first.
    static func byWeek(_ primaries: [PhotoRef]) -> [(week: DayKey, photos: [PhotoRef])] {
        let groups = Dictionary(grouping: primaries, by: \.day.weekStart)
        return groups.keys.sorted(by: >).map { ($0, (groups[$0] ?? []).sorted { $0.day < $1.day }) }
    }
}
