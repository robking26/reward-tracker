import SwiftUI

/// On Progress: the Sunday review, and last week's "what to change" during the week.
struct WeeklyReviewCard: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let week = life.weekToReview
        let note = life.review(for: week)
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: "Sunday review", symbol: "calendar.badge.checkmark", tint: Palette.frost,
                       subtitle: note == nil ? "Five minutes: how the week went, and what to change" : "Week of \(week.shortTitle) reviewed")
            if let focus = life.weeklyFocus {
                Text("This week's focus: \(focus)")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(note == nil ? "Review the week" : "Open the review") { AppRouter.shared.sheet = .weeklyReview }
                .buttonStyle(SecondaryButtonStyle(tint: Palette.frost))
        }
        .surface()
    }
}

/// On Today: the change you chose in last Sunday's review.
struct WeeklyFocusBanner: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        if let focus = life.weeklyFocus {
            HStack(alignment: .top, spacing: Spacing.s) {
                Image(systemName: "scope").foregroundStyle(Palette.frost)
                VStack(alignment: .leading, spacing: 2) {
                    Text("This week's focus").font(.caption.weight(.semibold)).foregroundStyle(Palette.textSecondary)
                    Text(focus).font(.subheadline).foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .surface()
            .accessibilityElement(children: .combine)
        }
    }
}

struct WeeklyReviewView: View {
    @Environment(LifeModel.self) private var life
    @Environment(JournalModel.self) private var journal
    @Environment(\.dismiss) private var dismiss
    @State private var worked = ""
    @State private var change = ""
    @State private var loaded = false

    private var week: DayKey { life.weekToReview }

    private var summary: WeeklyReview.Summary {
        var input = life.reviewInput(for: week)
        let end = min(week.plus(6), life.today)
        input.moods = journal.dailyMoodAndEnergy(from: week, through: end).map { WeeklyReview.Mood(day: $0.day, mood: $0.mood, energy: $0.energy) }
        input.previousMoods = journal.dailyMoodAndEnergy(from: week.plus(-7), through: week.plus(-1))
            .map { WeeklyReview.Mood(day: $0.day, mood: $0.mood, energy: $0.energy) }
        return WeeklyReview.summarise(input)
    }

    var body: some View {
        let summary = self.summary
        let unit = life.bodySettings.unit
        Form {
            Section {
                ForEach(WeeklyReview.observations(summary), id: \.self) { line in
                    Text(line).font(.subheadline)
                }
            } header: {
                Text("Week of \(week.longTitle)")
            }
            Section("Habits") {
                LabeledContent("Essentials done", value: "\(summary.essentialsDone) of \(summary.essentialsTotal)")
                LabeledContent("Complete days", value: "\(summary.completeDays) of \(summary.daysCounted)")
                LabeledContent("Points", value: "\(summary.points)" + (summary.previousWeekPoints.map { " (last week \($0))" } ?? ""))
            }
            Section("Exercise") {
                LabeledContent("Workouts of 45 min+", value: "\(summary.workouts)")
                LabeledContent("Days the exercise target was met", value: "\(summary.exerciseDays)")
            }
            Section("Projects") {
                if summary.tasksCompleted.isEmpty {
                    Text("No project tasks finished this week.").foregroundStyle(Palette.textSecondary)
                }
                ForEach(summary.tasksCompleted, id: \.self) { title in
                    Label(title, systemImage: "checkmark.circle.fill").font(.subheadline)
                }
                ForEach(summary.risks, id: \.project) { risk in
                    VStack(alignment: .leading, spacing: 2) {
                        Label("\(ProjectCatalogue.project(risk.project).title): \(risk.status.title.lowercased())", systemImage: risk.status.symbol)
                            .font(.subheadline.weight(.semibold))
                        if let recommendation = risk.recommendation {
                            Text(recommendation).font(.footnote).foregroundStyle(Palette.textSecondary)
                        }
                    }
                }
            }
            Section("Body") {
                if let change = summary.weightChangeKg {
                    LabeledContent("Weight trend", value: unit.formatChange(change))
                } else {
                    Text("No weigh-ins this week.").foregroundStyle(Palette.textSecondary)
                }
                LabeledContent("Days with a progress photo", value: "\(summary.photoDays)")
            }
            Section {
                if let mood = summary.moodAverage {
                    LabeledContent("Mood", value: String(format: "%.1f / 5", mood))
                }
                if let energy = summary.energyAverage {
                    LabeledContent("Energy", value: String(format: "%.1f / 5", energy))
                }
                if summary.moodAverage == nil {
                    Text("No journal entries this week.").foregroundStyle(Palette.textSecondary)
                }
            } header: {
                Text("Mood and energy")
            } footer: {
                Text("These are averages side by side. They don't show what caused what.")
            }
            Section("What worked") {
                TextField("Keep doing…", text: $worked, axis: .vertical).lineLimit(2...6)
            }
            Section {
                TextField("Next week I'll…", text: $change, axis: .vertical).lineLimit(2...6)
                Button("Adjust next week's schedule") {
                    save()
                    AppRouter.shared.tab = .life
                }
            } header: {
                Text("What should change next week")
            } footer: {
                Text("This shows on Today all next week. Mark days off, away days or busy days in Life › Schedule and the plan moves round them.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("Sunday review")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let note = life.review(for: week) {
                worked = note.worked
                change = note.change
            }
        }
    }

    private func save() {
        life.saveReview(WeeklyReviewNote(worked: worked.trimmingCharacters(in: .whitespacesAndNewlines),
                                         change: change.trimmingCharacters(in: .whitespacesAndNewlines),
                                         completedAt: life.now()), for: week)
        dismiss()
    }
}
