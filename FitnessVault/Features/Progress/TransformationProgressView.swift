import SwiftUI

/// The Progress tab: points, photos, weight, achievements, calories and the journey's milestones.
struct TransformationProgressView: View {
    @Environment(LifeModel.self) private var life
    @Binding var showingSettings: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    RingsCard()
                    ReminderPermissionBanner()
                    WeeklyFocusBanner()
                    Day75Card()
                    ChallengeCard()
                    WeekPointsCard()
                    WeeklyReviewCard()
                    JournalCard()
                    PhotoJourneyCard()
                    WeightCard()
                    AlcoholFreeCard()
                    AchievementsCard()
                    CalorieCard()
                    WeeklyHistoryCard()
                    JourneyCard()
                }
                .padding(.horizontal, Spacing.page)
                .padding(.bottom, Spacing.xl)
            }
            .pageBackground()
            .navigationTitle("Progress")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { SettingsToolbarButton(isPresented: $showingSettings) }
            }
        }
    }
}

private struct WeekPointsCard: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let days = life.weekPoints(containing: life.today)
        let byDay = Dictionary(days.map { ($0.day, $0.points) }, uniquingKeysWith: { a, _ in a })
        let start = life.today.weekStart
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: "This week", symbol: "star.circle.fill", tint: Palette.accent,
                       subtitle: "Points are for motivation only. They have no money value.")
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(life.weekTotal)")
                    .font(.display(40))
                    .foregroundStyle(Palette.textPrimary)
                    .contentTransition(.numericText())
                Text("of 700")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
            }
            ThinProgressBar(progress: Double(life.weekTotal) / 700, height: 8)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<7, id: \.self) { offset in
                    let day = start.plus(offset)
                    let value = byDay[day] ?? 0
                    VStack(spacing: 4) {
                        Capsule()
                            .fill(day == life.today ? Palette.accent : Palette.accent.opacity(0.55))
                            .frame(height: max(4, CGFloat(value) * 0.8))
                        Text(String(day.shortTitle.prefix(1)))
                            .font(.caption2)
                            .foregroundStyle(Palette.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.shortTitle): \(Int(value)) points")
                }
            }
            .frame(height: 100, alignment: .bottom)
            HStack {
                if let last = life.lastWeekTotal { Text("Last week \(last)") }
                Spacer()
                if let best = life.bestWeek { Text("Best full week \(best)") }
            }
            .font(.caption)
            .foregroundStyle(Palette.textSecondary)
        }
        .surface()
    }
}

private struct WeeklyHistoryCard: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let history = life.weeklyHistory
        if history.count > 1 {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Weeks").font(.headline).foregroundStyle(Palette.textPrimary)
                ForEach(Array(history.prefix(12).enumerated()), id: \.offset) { _, entry in
                    HStack {
                        Text("Week of \(entry.week.shortTitle)")
                            .font(.subheadline)
                            .foregroundStyle(Palette.textPrimary)
                        Spacer()
                        Text("\(entry.total)")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(Palette.textPrimary)
                        Text(entry.days < 7 ? "/ \(entry.days * 100)" : "/ 700")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Palette.textTertiary)
                    }
                }
            }
            .surface()
        }
    }
}

private struct JourneyCard: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: "The journey", symbol: "map", tint: Palette.frost,
                       subtitle: "\(life.timeline.phase(on: life.today).title) · \(life.todayLevel.summary)")
            ForEach(life.timeline.milestones) { milestone in
                let past = milestone.day < life.today
                HStack(spacing: Spacing.s) {
                    Image(systemName: past ? "checkmark.circle.fill" : (milestone.day == life.today ? "smallcircle.filled.circle" : "circle"))
                        .foregroundStyle(past ? Palette.accent : Palette.textTertiary)
                    Text(milestone.title)
                        .font(.subheadline)
                        .foregroundStyle(past ? Palette.textSecondary : Palette.textPrimary)
                    Spacer()
                    Text(milestone.day.shortTitle)
                        .font(.caption)
                        .foregroundStyle(Palette.textTertiary)
                }
                .accessibilityElement(children: .combine)
            }
            if life.mode != .execute {
                Text("Personal goal for finishing 75 Hard: £1,000 on clothes and a meal with Becky. Not tracked or paid by the app.")
                    .font(.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .surface()
    }
}
