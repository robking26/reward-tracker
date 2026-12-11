import SwiftUI

/// The Points tab: a month calendar of Vitality activity points, worked out from Apple Health exactly as the
/// Vitality app scores them (see `VitalityRules`). Each week shows its total against the 40-point cap.
struct PointsCalendarView: View {
    @Environment(AppModel.self) private var model
    @Environment(LifeModel.self) private var life
    @Binding var showingSettings: Bool
    @State private var shownMonth: MonthKey?
    @State private var inputs: [DayKey: VitalityDayInput] = [:]
    @State private var born: DateComponents?
    @State private var selected: DayKey?
    @State private var loading = false
    @State private var loadFailed = false

    var body: some View {
        let month = shownMonth ?? life.today.monthKey
        let today = life.today
        let scores = scores(through: today)
        let counted = VitalityRules.counted(scores.mapValues(\.points))
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    MonthHeader(month: month, canGoForward: month < today.monthKey) { shownMonth = $0; selected = nil }
                    PointsSummary(month: month, today: today, counted: counted)
                    if born == nil && !loading {
                        NoticeRow(symbol: "heart.text.square",
                                  text: "Add your date of birth in the Health app (your picture → Health Details) so workouts can earn heart-rate points. Steps count already.")
                    }
                    if loadFailed {
                        NoticeRow(symbol: "exclamationmark.triangle",
                                  text: "Couldn't read Apple Health. Pull down to try again.")
                    }
                    MonthGrid(month: month, today: today, counted: counted, selected: $selected)
                    if let day = selected ?? (month == today.monthKey ? today : nil), let score = scores[day] {
                        DayBreakdown(day: day, input: inputs[day] ?? VitalityDayInput(), score: score,
                                     counted: counted[day] ?? 0, age: age(on: day))
                    }
                    RulesCard()
                }
                .padding(.horizontal, Spacing.page)
                .padding(.bottom, Spacing.xl)
            }
            .pageBackground()
            .navigationTitle("Points")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { SettingsToolbarButton(isPresented: $showingSettings) }
            }
            .task(id: month) { await load(month) }
            .refreshable { await load(month) }
        }
    }

    private func age(on day: DayKey) -> Int? { born.flatMap { VitalityRules.age(born: $0, on: day) } }

    private func scores(through today: DayKey) -> [DayKey: VitalityDayScore] {
        var result: [DayKey: VitalityDayScore] = [:]
        for (day, input) in inputs where day <= today {
            result[day] = VitalityRules.score(input, age: age(on: day))
        }
        return result
    }

    /// Loads whole Monday-to-Sunday weeks around the month, so weekly totals and the cap are right.
    private func load(_ month: MonthKey) async {
        loading = true
        defer { loading = false }
        let days = month.days(calendar: London.calendar)
        guard let first = days.first?.weekStart, let last = days.last?.weekStart.plus(6) else { return }
        let end = min(last, life.today)
        guard first <= end else { inputs = [:]; return }
        born = await model.health.dateOfBirth()
        do {
            inputs = try await model.health.vitalityInputs(from: first, through: end)
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }
}

// MARK: - Pieces

private struct MonthHeader: View {
    let month: MonthKey
    let canGoForward: Bool
    let change: (MonthKey) -> Void

    var body: some View {
        HStack {
            Button { change(month.previous) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .accessibilityLabel("Previous month")
            Spacer()
            Text(month.title(calendar: London.calendar))
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
            Spacer()
            Button { change(month.next) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .disabled(!canGoForward)
                .accessibilityLabel("Next month")
        }
        .foregroundStyle(Palette.accent)
    }
}

private struct PointsSummary: View {
    let month: MonthKey
    let today: DayKey
    let counted: [DayKey: Int]

    var body: some View {
        let monthTotal = counted.filter { $0.key.monthKey == month }.values.reduce(0, +)
        let thisWeek = counted.filter { $0.key.weekStart == today.weekStart }.values.reduce(0, +)
        HStack(spacing: Spacing.m) {
            Stat(value: "\(monthTotal)", label: month == today.monthKey ? "this month" : "in \(month.monthName(calendar: London.calendar))")
            if month == today.monthKey {
                Divider().frame(height: 36)
                Stat(value: "\(thisWeek) / \(VitalityRules.weeklyCap)", label: "this week")
                Divider().frame(height: 36)
                Stat(value: "\(counted[today] ?? 0) / \(VitalityRules.dailyCap)", label: "today")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    private struct Stat: View {
        let value: String
        let label: String

        var body: some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.display(24)).monospacedDigit().foregroundStyle(Palette.textPrimary)
                Text(label).font(.caption).foregroundStyle(Palette.textSecondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private struct NoticeRow: View {
    let symbol: String
    let text: String

    var body: some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: symbol) }
            .font(.footnote)
            .foregroundStyle(Palette.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(fill: Palette.elevated, padding: Spacing.s)
    }
}

/// Monday-first weeks, each with its total against the 40-point cap at the end of the row.
private struct MonthGrid: View {
    let month: MonthKey
    let today: DayKey
    let counted: [DayKey: Int]
    @Binding var selected: DayKey?

    private static let weekdays = ["M", "T", "W", "T", "F", "S", "S"]

    var body: some View {
        let days = month.days(calendar: London.calendar)
        let weeks = weekStarts(days)
        VStack(spacing: Spacing.xs) {
            HStack(spacing: 4) {
                ForEach(Array(Self.weekdays.enumerated()), id: \.offset) { _, letter in
                    Text(letter).font(.caption2.weight(.semibold)).foregroundStyle(Palette.textTertiary)
                        .frame(maxWidth: .infinity)
                }
                Text("Week").font(.caption2.weight(.semibold)).foregroundStyle(Palette.textTertiary)
                    .frame(width: 48)
            }
            .accessibilityHidden(true)
            ForEach(weeks, id: \.self) { start in
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { offset in
                        let day = start.plus(offset)
                        DayCell(day: day, inMonth: day.monthKey == month, isToday: day == today, isFuture: day > today,
                                points: counted[day], isSelected: selected == day) { selected = day }
                    }
                    WeekTotal(total: (0..<7).compactMap { counted[start.plus($0)] }.reduce(0, +),
                              started: start <= today)
                }
            }
        }
        .surface(padding: Spacing.s)
    }

    private func weekStarts(_ days: [DayKey]) -> [DayKey] {
        guard let first = days.first?.weekStart, let last = days.last else { return [] }
        var result: [DayKey] = []
        var start = first
        while start <= last { result.append(start); start = start.plus(7) }
        return result
    }
}

private struct DayCell: View {
    let day: DayKey
    let inMonth: Bool
    let isToday: Bool
    let isFuture: Bool
    let points: Int?
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(spacing: 2) {
                Text("\(day.day)")
                    .font(.caption2.weight(isToday ? .bold : .regular))
                    .foregroundStyle(dateColour)
                Text(isFuture || points == nil ? " " : "\(points ?? 0)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle((points ?? 0) >= 8 ? Palette.onAccent : Palette.textPrimary)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(fill, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isSelected ? Palette.textPrimary : (isToday ? Palette.accent : .clear), lineWidth: isSelected ? 2 : 1)
            }
            .opacity(inMonth ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(day.longTitle)
        .accessibilityValue(isFuture ? "Not yet" : "\(points ?? 0) points")
    }

    /// Readable on every fill: dark text on the brightest days, secondary text on lighter ones.
    private var dateColour: Color {
        let scored = !isFuture && (points ?? 0) > 0
        if scored { return (points ?? 0) >= 8 ? Palette.onAccent.opacity(0.75) : Palette.textPrimary.opacity(0.7) }
        return isToday ? Palette.accent : Palette.textTertiary
    }

    private var fill: Color {
        guard !isFuture, let points else { return Palette.elevated.opacity(0.5) }
        switch points {
        case 8...: return Palette.accent
        case 5...: return Palette.accent.opacity(0.55)
        case 1...: return Palette.accent.opacity(0.28)
        default: return Palette.elevated
        }
    }
}

private struct WeekTotal: View {
    let total: Int
    let started: Bool

    var body: some View {
        VStack(spacing: 2) {
            Text(started ? "\(total)" : "–")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(total >= VitalityRules.weeklyCap ? Palette.accent : Palette.textPrimary)
            Text("/ \(VitalityRules.weeklyCap)").font(.caption2).foregroundStyle(Palette.textTertiary)
        }
        .frame(width: 48, height: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(started ? "Week total \(total) of \(VitalityRules.weeklyCap)" : "Week not started")
    }
}

/// How the selected day earned its points.
private struct DayBreakdown: View {
    let day: DayKey
    let input: VitalityDayInput
    let score: VitalityDayScore
    let counted: Int
    let age: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(day.longTitle).font(.headline).foregroundStyle(Palette.textPrimary)
                Spacer()
                Text("\(counted) pts").font(.headline.monospacedDigit()).foregroundStyle(Palette.accent)
            }
            Row(symbol: "figure.walk", title: "\(input.steps.formatted()) steps", detail: stepsDetail, points: score.stepPoints)
            ForEach(input.workouts, id: \.self) { workout in
                Row(symbol: "heart.fill", title: "\(workout.title) · \(Int(workout.minutes)) min",
                    detail: heartDetail(workout), points: VitalityRules.workoutPoints(workout, age: age))
            }
            if counted < score.points {
                Text("The week had already reached \(VitalityRules.weeklyCap) points, so this day adds \(counted).")
                    .font(.caption).foregroundStyle(Palette.textSecondary)
            } else if score.stepPoints > 0 && score.workoutPoints > 0 {
                Text("Only the best activity counts each day, up to \(VitalityRules.dailyCap).")
                    .font(.caption).foregroundStyle(Palette.textSecondary)
            }
        }
        .surface()
    }

    private var stepsDetail: String {
        switch input.steps {
        case 12_500...: "Top step level"
        case 10_000...: "\((12_500 - input.steps).formatted()) more for 8"
        case 7_000...: "\((10_000 - input.steps).formatted()) more for 5"
        default: "\((7_000 - input.steps).formatted()) more for 3"
        }
    }

    private func heartDetail(_ workout: VitalityWorkout) -> String {
        guard let average = workout.averageHeartRate else { return "No heart rate recorded" }
        guard let age else { return "Average \(Int(average)) bpm · needs your date of birth" }
        let share = Int((average / VitalityRules.maximumHeartRate(age: age) * 100).rounded())
        return "Average \(Int(average)) bpm, \(share)% of your maximum (\(Int(VitalityRules.maximumHeartRate(age: age))))"
    }

    private struct Row: View {
        let symbol: String
        let title: String
        let detail: String
        let points: Int

        var body: some View {
            HStack(spacing: Spacing.s) {
                Image(systemName: symbol).foregroundStyle(Palette.textSecondary).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline).foregroundStyle(Palette.textPrimary)
                    Text(detail).font(.caption).foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: 0)
                Text("\(points)").font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(points > 0 ? Palette.textPrimary : Palette.textTertiary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private struct RulesCard: View {
    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                rule("7,000 steps", 3)
                rule("10,000 steps", 5)
                rule("12,500 steps", 8)
                rule("30 min workout averaging 60% of max heart rate", 5)
                rule("30 min workout averaging 70% of max heart rate", 8)
                rule("60 min workout averaging 60% of max heart rate", 8)
                Text("Max heart rate is 220 minus your age. Only your best activity counts each day: up to \(VitalityRules.dailyCap) a day and \(VitalityRules.weeklyCap) a week, Monday to Sunday. Gym check-ins and parkrun are recorded by Vitality itself, so they won't show here.")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Spacing.xxs)
            }
            .padding(.top, Spacing.xs)
        } label: {
            Text("How points work").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.textPrimary)
        }
        .tint(Palette.textSecondary)
        .surface()
    }

    private func rule(_ text: String, _ points: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.footnote).foregroundStyle(Palette.textSecondary)
            Spacer()
            Text("\(points)").font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(Palette.textPrimary)
        }
    }
}
