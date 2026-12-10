import SwiftUI

extension HabitOccurrence {
    /// The to-do wording, with the number in it: "Walk 7,000 steps", "Read 5 pages".
    var todoTitle: String {
        switch id {
        case "steps": return "Walk \(Int(target).formatted()) steps"
        case "exercise":
            if kind == .workouts { return "Two workouts of 45 minutes" }
            return "Exercise for \(Int(target)) minutes"
        case "water": return "Drink \(Self.litres(target)) litres of water"
        case "reading": return "Read \(Int(target)) pages"
        case "rehab": return "Knee rehab session"
        default: return title
        }
    }

    static func litres(_ ml: Double) -> String {
        let value = ml / 1_000
        return value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value)
    }
}

extension ProjectTask {
    /// The to-do wording. A job handed to a professional reads as the small step due today,
    /// "Get quotes: tidy the attic…", never as the whole job.
    func todoTitle(arranging: Bool, stage: ContractorStage) -> String {
        guard arranging else { return title }
        return "\(stage.nextStep): \(title.prefix(1).lowercased())\(title.dropFirst())"
    }

    /// The line under it: which project, and how long today's piece takes.
    func todoDetail(_ item: PlannedItem, arranging: Bool) -> String {
        let projectTitle = project == .finances ? "Finances" : ProjectCatalogue.project(project).title
        if arranging { return "\(projectTitle) · a phone call or email, then a professional does the job" }
        return item.hours > 0 ? "\(projectTitle) · about \(PlanFormat.hours(item.hours))" : projectTitle
    }
}

/// On Today, every day until 1 February: where each target is now against where it needs to be on Day 1,
/// and how far each Life Reset goal has got. Everything in one place, no tab-hopping.
struct RoadToDayOneSection: View {
    @Environment(LifeModel.self) private var life
    /// The day whose targets are shown (today, or the first day when previewing).
    let day: DayKey

    var body: some View {
        let timeline = life.timeline
        let level = day == life.today && life.hasStarted ? life.todayLevel : timeline.calendarLevel(on: day)
        let goal = timeline.calendarLevel(on: timeline.challengeStart)
        let settings = life.habitSettingsForDisplay
        let days = day.days(to: timeline.challengeStart)
        Section {
            GoalLine(title: "Steps", now: "\(level.steps.formatted()) a day", target: "\(goal.steps.formatted())",
                     fraction: Double(level.steps) / Double(goal.steps))
            GoalLine(title: "Exercise", now: "\(level.activityMinutes) min a day", target: "2 × 45 min",
                     fraction: Double(level.activityMinutes) / Double(goal.totalMinutes))
            GoalLine(title: "Reading", now: "\(timeline.readingPages(on: day)) pages", target: "10 pages",
                     fraction: Double(timeline.readingPages(on: day)) / 10)
            GoalLine(title: "Water", now: "\(HabitOccurrence.litres(Double(settings.prepWaterMl))) l",
                     target: "\(HabitOccurrence.litres(Double(settings.challengeWaterMl))) l",
                     fraction: Double(settings.prepWaterMl) / Double(max(settings.challengeWaterMl, 1)))
            if day >= Timeline.dryJanuary {
                GoalLine(title: "Alcohol-free", now: "\(life.alcoholFreeStreak) days in a row", target: "every day",
                         fraction: min(1, Double(life.alcoholFreeStreak) / Double(max(1, Timeline.dryJanuary.days(to: day) + 1))))
            }
            ForEach(life.forecasts.filter { ProjectCatalogue.project($0.project).mandatory }, id: \.project) { forecast in
                ProjectGoalLine(forecast: forecast)
            }
        } header: {
            Text(days > 0 ? "Road to 1 February · \(days) days" : "Road to 1 February")
        } footer: {
            Text("Targets step up gradually so Day 1 isn't a shock. Projects must be done by 24 January.")
        }
    }
}

private struct GoalLine: View {
    let title: String
    let now: String
    let target: String
    let fraction: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                Text("\(now) → \(target)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Palette.textSecondary)
            }
            ThinProgressBar(progress: min(1, max(0, fraction)))
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): now \(now), Day 1 target \(target)")
    }
}

private struct ProjectGoalLine: View {
    let forecast: ProjectForecast

    var body: some View {
        let project = ProjectCatalogue.project(forecast.project)
        NavigationLink(value: forecast.project) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Label(project.title, systemImage: project.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.textPrimary)
                    Spacer()
                    Text(forecast.project == .laundry ? "\(forecast.tasksDone) of \(forecast.tasksTotal) loads"
                         : "\(forecast.tasksDone) of \(forecast.tasksTotal)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Palette.textSecondary)
                }
                ThinProgressBar(progress: forecast.fraction, tint: forecast.project.tint)
                if forecast.status != .onTrack {
                    StatusLabel(status: forecast.status)
                }
            }
            .padding(.vertical, 2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(forecast.tasksDone) of \(forecast.tasksTotal) done, \(forecast.status.title)")
    }
}
