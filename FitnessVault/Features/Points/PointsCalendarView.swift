import SwiftUI

/// The Points tab: a month calendar of Vitality activity points, worked out from Apple Health exactly as the
/// Vitality app scores them (see `VitalityRules`), laid out like Vitality's points statement: a ring per day,
/// filled by points out of 8, and a big ring for the week against the 40-point cap. In 75 Hard's colours.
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
        let lastMonth = max(today.monthKey, life.timeline.challengeEnd.monthKey)
        let scores = scores(through: today)
        let counted = VitalityRules.counted(scores.mapValues(\.points))
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    MonthHeader(month: month, canGoForward: month < lastMonth) { shownMonth = $0; selected = nil }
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
                    if let day = selected ?? (month == today.monthKey ? today : nil) {
                        if let score = scores[day] {
                            DayBreakdown(day: day, input: inputs[day] ?? VitalityDayInput(), score: score,
                                         counted: counted[day] ?? 0, age: age(on: day))
                        }
                        DayTodoPreview(day: day)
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

/// The big ring for the week: points so far against the 40-point cap, with a small ring for each day underneath.
private struct PointsSummary: View {
    let month: MonthKey
    let today: DayKey
    let counted: [DayKey: Int]

    private static let dayNames = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]

    var body: some View {
        let monthTotal = counted.filter { $0.key.monthKey == month }.values.reduce(0, +)
        VStack(spacing: Spacing.m) {
            if month == today.monthKey {
                let week = today.weekStart
                let thisWeek = (0..<7).compactMap { counted[week.plus($0)] }.reduce(0, +)
                ZStack {
                    PointsRing(fraction: Double(thisWeek) / Double(VitalityRules.weeklyCap), lineWidth: 10)
                        .frame(width: 180, height: 180)
                    VStack(spacing: 2) {
                        Text("Activity points\nthis week")
                            .font(.caption)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Palette.textSecondary)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(thisWeek)").font(.display(52)).monospacedDigit().foregroundStyle(Palette.accent)
                            Text("/\(VitalityRules.weeklyCap)").font(.title3).foregroundStyle(Palette.textSecondary)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Activity points this week: \(thisWeek) of \(VitalityRules.weeklyCap)")
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { offset in
                        let day = week.plus(offset)
                        VStack(spacing: 6) {
                            DayRing(points: day <= today ? counted[day] : nil, size: 34)
                            Text(Self.dayNames[offset])
                                .font(.caption2.weight(day == today ? .bold : .regular))
                                .foregroundStyle(day == today ? Palette.accent : Palette.textTertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(day.longTitle)
                        .accessibilityValue(day <= today ? "\(counted[day] ?? 0) points" : "Not yet")
                    }
                }
                Text("\(monthTotal) points in \(month.monthName(calendar: London.calendar))")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            } else {
                Text("\(monthTotal) points in \(month.monthName(calendar: London.calendar))")
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
            }
        }
        .frame(maxWidth: .infinity)
        .surface()
    }
}

/// A grey track with the filled part in the accent colour, starting at the top and going clockwise.
private struct PointsRing: View {
    let fraction: Double
    var lineWidth: CGFloat = 3

    var body: some View {
        ZStack {
            Circle().stroke(Palette.elevated, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(Palette.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// One day's ring: filled by points out of 8, the points in the middle. Eight is a full ring with an inner ring.
/// Nil is a day still to come: an empty ring.
private struct DayRing: View {
    let points: Int?
    let size: CGFloat

    var body: some View {
        let width = max(2, size * 0.08)
        ZStack {
            PointsRing(fraction: Double(points ?? 0) / Double(VitalityRules.dailyCap), lineWidth: width)
            if (points ?? 0) >= VitalityRules.dailyCap {
                Circle().stroke(Palette.accent, lineWidth: width * 0.5).padding(width * 1.6)
            }
            if let points {
                Text("\(points)")
                    .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Palette.accent)
            }
        }
        .frame(width: size, height: size)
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

/// Monday-first weeks: the date, and that day's ring underneath.
private struct MonthGrid: View {
    let month: MonthKey
    let today: DayKey
    let counted: [DayKey: Int]
    @Binding var selected: DayKey?

    private static let weekdays = ["M", "T", "W", "T", "F", "S", "S"]

    var body: some View {
        let days = month.days(calendar: London.calendar)
        let weeks = weekStarts(days)
        VStack(spacing: Spacing.s) {
            HStack(spacing: 0) {
                ForEach(Array(Self.weekdays.enumerated()), id: \.offset) { _, letter in
                    Text(letter).font(.caption2.weight(.semibold)).foregroundStyle(Palette.textTertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(weeks, id: \.self) { start in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { offset in
                        let day = start.plus(offset)
                        if day.monthKey == month {
                            DayCell(day: day, isToday: day == today, isFuture: day > today,
                                    points: counted[day], isSelected: selected == day) { selected = day }
                        } else {
                            Color.clear.frame(maxWidth: .infinity, minHeight: 58)
                        }
                    }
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
    let isToday: Bool
    let isFuture: Bool
    let points: Int?
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(spacing: 4) {
                Text("\(day.day)")
                    .font(.footnote.weight(isToday ? .bold : .regular))
                    .underline(isToday)
                    .foregroundStyle(isToday ? Palette.accent : Palette.textPrimary)
                DayRing(points: isFuture ? nil : (points ?? 0), size: 32)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .padding(.vertical, 2)
            .background(isSelected ? Palette.elevated : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.longTitle)
        .accessibilityValue(isFuture ? "Not yet" : "\(points ?? 0) points")
        .accessibilityHint("Shows that day's points and to-do list")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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

/// The selected day's to-do list: today's as it stands, a past day's as it was, and a future day's as the
/// planner would lay it out now (tasks can still move as jobs get done or postponed).
private struct DayTodoPreview: View {
    @Environment(LifeModel.self) private var life
    let day: DayKey

    var body: some View {
        let today = life.today
        let schedule = life.schedule(for: day)
        let habits = life.habits(on: day).filter(\.isCounted)
        let plan = life.plan(for: day)
        let progress = day <= today ? life.progress(on: day) : [:]
        let tasks = plan.items.compactMap { item in ProjectCatalogue.task(item.taskID).map { (item, $0) } }
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(title(today: today)).font(.headline).foregroundStyle(Palette.textPrimary)
                Spacer()
                Label(schedule.type.title, systemImage: schedule.type.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
            }
            if day > today {
                Text("A forecast: tasks can move as jobs get done or postponed.")
                    .font(.caption).foregroundStyle(Palette.textSecondary)
            }
            ForEach(schedule.commitments) { commitment in
                Label([commitment.timeText, commitment.title].compactMap { $0 }.joined(separator: "  "),
                      systemImage: commitment.kind.symbol)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
            if habits.isEmpty && tasks.isEmpty && !plan.laundry {
                Text(day < Timeline.prepStart ? "Before the plan starts: nothing on the list." : "Nothing on the list.")
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
            }
            ForEach(habits.filter { $0.part != .evening }) { habitRow($0, progress: progress) }
            ForEach(tasks, id: \.0.id) { pair in
                let (item, task) = pair
                line(symbol: item.arranging ? "phone" : ProjectCatalogue.project(task.project).symbol,
                     title: task.todoTitle(arranging: item.arranging, stage: life.taskState(task.id).stage),
                     detail: task.todoDetail(item, arranging: item.arranging), done: nil)
            }
            if plan.laundry {
                line(symbol: "washer", title: "Laundry: put a load on", detail: nil, done: nil)
            }
            ForEach(habits.filter { $0.part == .evening }) { habitRow($0, progress: progress) }
        }
        .surface()
    }

    private func title(today: DayKey) -> String {
        if day == today { return "Today's list" }
        if day == today.plus(1) { return "Tomorrow's likely list" }
        return day > today ? "Likely list" : "That day's list"
    }

    private func habitRow(_ habit: HabitOccurrence, progress: [String: HabitProgress]) -> some View {
        let done: Bool? = day <= life.today ? Scoring.isDone(habit, progress[habit.id]) : nil
        return line(symbol: habit.symbol, title: habit.todoTitle,
                    detail: habit.essential ? nil : "If you have time", done: done)
    }

    /// One item; `done` is nil for days still to come, so there's nothing to tick.
    private func line(symbol: String, title: String, detail: String?, done: Bool?) -> some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            Image(systemName: done == true ? "checkmark.circle.fill" : symbol)
                .foregroundStyle(done == true ? Palette.success : Palette.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(done == true ? Palette.textTertiary : Palette.textPrimary)
                    .strikethrough(done == true, color: Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done == true ? "Done" : done == false ? "Not done" : "")
    }
}
