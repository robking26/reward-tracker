import SwiftUI

// MARK: - Today

/// On Today during the challenge: a day that needs a decision, or yesterday waiting for late Health data.
/// Never a telling-off: what was missed, that everything is kept, and the choices.
struct ChallengeTodayCard: View {
    @Environment(LifeModel.self) private var life
    @State private var detail: DayKey?
    @State private var confirmingRestart = false

    var body: some View {
        let yesterday = life.challengeResult(on: life.today.plus(-1))
        Group {
            if let decision = life.challengeDecision {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    CardHeader(title: decision.state == .interrupted ? "Paused for health" : "Day \(decision.number) wasn't complete",
                               symbol: decision.state == .interrupted ? "cross.case" : "flag", tint: Palette.warning,
                               subtitle: decision.state == .interrupted
                               ? "Rest comes first. Every record, photo and point is kept."
                               : "Missed: \(decision.missing.map(\.shortTitle).joined(separator: ", ")). Every record, photo and point is kept.")
                    Button("Check the records (a logging or sync error)") { detail = decision.day }
                        .buttonStyle(SecondaryButtonStyle())
                    Button("Continue with a modified plan") { life.continueModified(after: decision.day) }
                        .buttonStyle(SecondaryButtonStyle())
                    Button("Restart from Day 1") { confirmingRestart = true }
                        .buttonStyle(PrimaryButtonStyle())
                    Text("A modified plan is shown as modified from then on, never as 75 uninterrupted days.")
                        .font(.caption)
                        .foregroundStyle(Palette.textTertiary)
                }
                .surface()
                .confirmationDialog("Restart 75 Hard?", isPresented: $confirmingRestart, titleVisibility: .visible) {
                    Button("Start again today") { life.restartChallenge(from: life.today) }
                    Button("Start again tomorrow") { life.restartChallenge(from: life.today.plus(1)) }
                } message: {
                    Text("Day 75 moves with the new start. The celebration meal stays on 17 April.")
                }
            } else if let yesterday, yesterday.state == .awaitingReview {
                NoticeBanner(symbol: "clock.arrow.circlepath", title: "Yesterday is still open",
                             message: "Waiting for: \(yesterday.missing.map(\.shortTitle).joined(separator: ", ")). Apple Health can be late, so it stays open until 10:00.",
                             tint: Palette.frost, actionTitle: "Review yesterday") { detail = yesterday.day }
            }
        }
        .sheet(item: $detail) { day in
            NavigationStack { ChallengeDayView(day: day) }
        }
    }
}

// MARK: - Progress

/// The challenge so far: a 75-square grid, whether it's still uninterrupted, and earlier attempts.
struct ChallengeCard: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let attempt = life.challengeAttempt
        if life.today >= attempt.start {
            NavigationLink { ChallengeHistoryView() } label: {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    CardHeader(title: "75 Hard", symbol: "flame.fill", tint: Palette.rose,
                               subtitle: subtitle(attempt))
                    ChallengeGrid(results: life.challengeResults, start: attempt.start)
                }
                .surface()
            }
            .buttonStyle(.plain)
        }
    }

    private func subtitle(_ attempt: ChallengeAttempt) -> String {
        let done = life.challengeResults.filter { $0.state == .completed }.count
        let label = attempt.isModified ? "Modified plan" : (life.isChallengeUninterrupted ? "Uninterrupted" : "Needs a decision")
        return "\(done) of 75 complete · \(label)"
    }
}

struct ChallengeGrid: View {
    let results: [ChallengeRules.DayResult]
    let start: DayKey

    var body: some View {
        let byNumber = Dictionary(results.map { ($0.number, $0.state) }, uniquingKeysWith: { a, _ in a })
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 15), spacing: 4) {
            ForEach(1...Timeline.challengeLength, id: \.self) { number in
                let state = byNumber[number] ?? .upcoming
                RoundedRectangle(cornerRadius: 3)
                    .fill(color(state))
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        // A mark as well as a colour, so status never depends on colour alone.
                        if let mark = mark(state) {
                            Image(systemName: mark)
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(Palette.background)
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(results.filter { $0.state == .completed }.count) of 75 days complete")
    }

    private func mark(_ state: ChallengeDayState) -> String? {
        switch state {
        case .completed: "checkmark"
        case .incomplete: "exclamationmark"
        case .interrupted: "pause.fill"
        case .awaitingReview: "ellipsis"
        case .inProgress, .upcoming: nil
        }
    }

    private func color(_ state: ChallengeDayState) -> Color {
        switch state {
        case .completed: Palette.success
        case .inProgress: Palette.accent.opacity(0.5)
        case .awaitingReview: Palette.frost.opacity(0.6)
        case .incomplete: Palette.warning
        case .interrupted: Palette.textTertiary
        case .upcoming: Palette.elevated
        }
    }
}

struct ChallengeHistoryView: View {
    @Environment(LifeModel.self) private var life
    @State private var detail: DayKey?

    var body: some View {
        let attempt = life.challengeAttempt
        List {
            Section {
                LabeledContent("Started", value: attempt.start.longTitle)
                LabeledContent("Day 75", value: attempt.end.longTitle)
                if let from = attempt.modifiedFrom {
                    LabeledContent("Modified plan from", value: from.longTitle)
                }
                LabeledContent("Celebration meal", value: "Sat 17 April, 18:00")
            } footer: {
                Text("Your personal rules: two separate workouts of 45 minutes, water target, ten pages, no alcohol, 12,500 steps and a progress photo.")
            }
            Section("Days") {
                ForEach(Array(life.challengeResults.reversed()), id: \.day) { result in
                    Button { detail = result.day } label: {
                        HStack {
                            Text(ChallengeRules.line(result)).foregroundStyle(Palette.textPrimary)
                            Spacer()
                            Image(systemName: symbol(result.state)).foregroundStyle(tint(result.state))
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
            let earlier = life.challengeAttempts.filter { $0.id != attempt.id }
            if !earlier.isEmpty {
                Section("Earlier attempts") {
                    ForEach(earlier) { old in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("From \(old.start.longTitle)")
                            if let ended = old.endedOn {
                                Text("Restarted on \(ended.longTitle), after \(max(0, old.start.days(to: ended))) days. Everything from it is kept.")
                                    .font(.caption).foregroundStyle(Palette.textSecondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("75 Hard")
        .sheet(item: $detail) { day in
            NavigationStack { ChallengeDayView(day: day) }
        }
    }

    private func symbol(_ state: ChallengeDayState) -> String {
        switch state {
        case .completed: "checkmark.circle.fill"
        case .incomplete: "exclamationmark.circle"
        case .interrupted: "cross.case"
        case .awaitingReview: "clock"
        case .inProgress: "circle.dotted"
        case .upcoming: "circle"
        }
    }

    private func tint(_ state: ChallengeDayState) -> Color {
        switch state {
        case .completed: Palette.success
        case .incomplete: Palette.warning
        default: Palette.textSecondary
        }
    }
}

/// One challenge day: each rule, what was recorded, and corrections for genuine logging or sync errors.
struct ChallengeDayView: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    let day: DayKey

    init(day: DayKey) {
        self.day = day
    }

    var body: some View {
        let requirements = life.requirements(on: day)
        let result = life.challengeResult(on: day)
        let corrections = life.challengeAttempt.corrections[day.description] ?? []
        Form {
            if let result {
                Section {
                    LabeledContent("Day \(result.number)", value: result.state.title)
                }
            }
            Section {
                ForEach(ChallengeRule.allCases) { rule in
                    let requirement = requirements[rule] ?? .notMet
                    let met = requirement != .notMet || corrections.contains(rule)
                    HStack {
                        Image(systemName: requirement == .notMet ? (corrections.contains(rule) ? "pencil.circle.fill" : "circle")
                              : "checkmark.circle.fill")
                            .foregroundStyle(met ? Palette.success : Palette.warning)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(rule.title)
                            if requirement == .suspended {
                                Text("Paused on medical advice").font(.caption).foregroundStyle(Palette.textSecondary)
                            } else if corrections.contains(rule) {
                                Text("Corrected by you").font(.caption).foregroundStyle(Palette.textSecondary)
                            } else if requirement == .notMet {
                                Text("Not recorded").font(.caption).foregroundStyle(Palette.textSecondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        Spacer()
                        if requirement == .notMet {
                            Button(corrections.contains(rule) ? "Undo" : "I did this") {
                                life.setCorrection(rule, on: day, !corrections.contains(rule))
                            }
                            .font(.footnote.weight(.semibold))
                            .buttonStyle(.borderless)
                            .accessibilityLabel(corrections.contains(rule) ? "Undo correction for \(rule.title)" : "I did \(rule.title.lowercased()): it wasn't recorded")
                        }
                    }
                    .sensoryFeedback(.selection, trigger: corrections.contains(rule))
                }
            } header: {
                Text("Rules")
            } footer: {
                Text("Only correct something you actually did that wasn't recorded, such as a watch that didn't sync. It's marked as corrected.")
            }
            Section {
                Toggle("Paused for health", isOn: Binding(get: { life.challengeAttempt.health.contains(day.description) },
                                                          set: { life.setHealthPause($0, on: day) }))
            } footer: {
                Text("For illness, injury or medical advice. Nothing is erased, and you choose afterwards whether to restart or continue with a modified plan.")
            }
            if result?.state == .awaitingReview {
                Section {
                    Button("Nothing more to add: finalise this day") {
                        life.confirmChallengeDay(day)
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(day.longTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}

// MARK: - Day 75

/// Shown on Progress from Day 75: what you did, behaviours first, appearance optional.
struct Day75Card: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        if life.isChallengeFinished {
            NavigationLink { Day75View() } label: {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    CardHeader(title: "75 days", symbol: "trophy.fill", tint: Palette.kitchen,
                               subtitle: life.challengeAttempt.isModified ? "Finished, with a modified plan" : "Finished")
                    Text("See everything you did, from Day 1.")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                }
                .surface()
            }
            .buttonStyle(.plain)
        }
    }
}

struct Day75View: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let attempt = life.challengeAttempt
        let totals = life.journeyTotals(from: attempt.start, through: attempt.end)
        let finishedProjects = ProjectCatalogue.projects.filter { life.forecast($0.id)?.status == .done }
        List {
            Section {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(headline(attempt, totals)).font(.display(26)).foregroundStyle(Palette.textPrimary)
                    Text("\(attempt.start.longTitle) to \(attempt.end.longTitle)")
                        .font(.subheadline).foregroundStyle(Palette.textSecondary)
                }
                .padding(.vertical, Spacing.xs)
            }
            Section("What you did") {
                LabeledContent("Days complete", value: "\(totals.completeDays) of \(Timeline.challengeLength)")
                LabeledContent("Workouts", value: totals.workouts.formatted())
                LabeledContent("Steps", value: totals.steps.formatted())
                if totals.distanceKm > 0 {
                    LabeledContent("Distance (runs and swims)", value: String(format: "%.1f km", totals.distanceKm))
                }
                LabeledContent("Pages read", value: totals.pages.formatted())
                LabeledContent("Alcohol-free days", value: totals.alcoholFreeDays.formatted())
                LabeledContent("Progress photos", value: totals.photos.formatted())
                Text(totals.consistencyLine).font(.footnote).foregroundStyle(Palette.textSecondary)
            }
            if let change = totals.weightChangeKg {
                Section {
                    LabeledContent("Weight trend", value: life.bodySettings.unit.formatChange(change))
                } footer: {
                    Text("The habits are the achievement; the scales are one measure among many.")
                }
            }
            if !finishedProjects.isEmpty {
                Section("Projects finished") {
                    ForEach(finishedProjects) { project in Label(project.title, systemImage: project.symbol) }
                }
            }
            Section("Personal milestones") {
                Label("Celebration meal with Becky · Sat 17 April, 18:00", systemImage: "fork.knife")
                Label("£1,000 on clothes: your own celebration goal", systemImage: "tshirt")
                Label("33rd birthday · 26 April", systemImage: "gift")
            }
            Section {
                ShareLink(item: summaryText(attempt, totals)) {
                    Label("Share a private summary", systemImage: "square.and.arrow.up")
                }
            } footer: {
                Text("Text only: no photos, weight or journal. Nothing is sent unless you choose where it goes.")
            }
        }
        .navigationTitle("75 days")
    }

    private func headline(_ attempt: ChallengeAttempt, _ totals: JourneyTotals) -> String {
        if !attempt.isModified && life.isChallengeUninterrupted { return "75 Hard, done." }
        return attempt.isModified ? "75 days, with a modified plan." : "75 days, done your way."
    }

    private func summaryText(_ attempt: ChallengeAttempt, _ totals: JourneyTotals) -> String {
        var lines = [headline(attempt, totals),
                     "\(attempt.start.longTitle) to \(attempt.end.longTitle).",
                     "\(totals.completeDays) of 75 days complete, \(totals.workouts) workouts, \(totals.steps.formatted()) steps, \(totals.pages) pages, \(totals.alcoholFreeDays) alcohol-free days."]
        if attempt.isModified { lines.append("Continued with a personal modified plan from \(attempt.modifiedFrom?.longTitle ?? "part way").") }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Life Reset completion

/// From 24 January: the preparation period's summary. Honest when something is still outstanding.
struct LifeResetSummaryLink: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        if life.today >= Timeline.lifeResetDeadline && life.today < life.timeline.maintenanceStart {
            NavigationLink { LifeResetSummaryView() } label: {
                TileRow(title: life.isLifeResetComplete ? "Life Reset complete" : "What the Life Reset achieved",
                        subtitle: life.isLifeResetComplete ? "Every definition of done met" : "\(life.lifeResetOutstanding.count) still open",
                        symbol: "checkmark.seal.fill", tint: Palette.success)
                    .surface()
            }
            .buttonStyle(.plain)
        }
    }
}

struct LifeResetSummaryView: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let totals = life.journeyTotals(from: Timeline.prepStart, through: Timeline.lifeResetDeadline)
        let photos = PhotoCatalogue.primaries(ProgressPhotoStore.photos).filter { $0.day <= Timeline.lifeResetDeadline }
        let established = life.establishedHabits(through: Timeline.lifeResetDeadline)
        List {
            Section {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(life.isLifeResetComplete ? "Life Reset complete." : "Look how much is done.")
                        .font(.display(26)).foregroundStyle(Palette.textPrimary)
                    Text(life.isLifeResetComplete
                         ? "Every mandatory definition of done is met. The house, finances, digital life and van are finished."
                         : "Not everything is finished yet, and that's said plainly below. What's done is real.")
                        .font(.subheadline).foregroundStyle(Palette.textSecondary)
                }
                .padding(.vertical, Spacing.xs)
            }
            if !life.lifeResetOutstanding.isEmpty {
                Section("Still open") {
                    ForEach(life.lifeResetOutstanding) { item in
                        LabeledContent(item.title, value: item.detail)
                    }
                }
            }
            Section("Projects") {
                ForEach([ProjectID.house, .finances, .digital, .van], id: \.self) { id in
                    let count = life.taskCount(id)
                    LabeledContent(ProjectCatalogue.project(id).title, value: "\(count.done) of \(count.total)")
                }
                LabeledContent("Loads of washing", value: "\(life.laundryLoadsDone)")
                LabeledContent("Subscriptions cancelled", value: life.taskState("fin.subs.cancel").status == .done ? "Done" : "Not yet")
            }
            Section("You") {
                LabeledContent("Gym sessions", value: "\(life.gymDays().filter { $0 >= Timeline.prepStart && $0 <= Timeline.lifeResetDeadline }.count)")
                LabeledContent("Alcohol-free days", value: "\(totals.alcoholFreeDays)")
                LabeledContent("Pages read", value: totals.pages.formatted())
                LabeledContent("Steps", value: totals.steps.formatted())
                Text(totals.consistencyLine).font(.footnote).foregroundStyle(Palette.textSecondary)
            }
            if !established.isEmpty {
                Section("Habits that stuck") {
                    Text(established.joined(separator: ", ")).font(.subheadline)
                }
            }
            if let first = photos.first, let latest = photos.last, first.day != latest.day {
                Section("Photos") {
                    PhotoLockGate {
                        HStack(spacing: Spacing.s) {
                            SummaryPhoto(photo: first, caption: first.day.longTitle)
                            SummaryPhoto(photo: latest, caption: latest.day.longTitle)
                        }
                    }
                }
            }
        }
        .navigationTitle("Life Reset")
    }
}

private struct SummaryPhoto: View {
    let photo: PhotoRef
    let caption: String

    var body: some View {
        VStack(spacing: 4) {
            if let image = UIImage(contentsOfFile: photo.url.path) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(maxWidth: .infinity).frame(height: 180).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: Radius.control))
            }
            Text(caption).font(.caption).foregroundStyle(Palette.textSecondary)
        }
    }
}

// MARK: - Go to market

/// Once the house is live: a quick checklist for viewing days. House prep tasks are no longer shown.
struct ViewingPrepCard: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        if life.isListed {
            let day = life.today
            let done = life.viewingPrepDone(on: day)
            VStack(alignment: .leading, spacing: Spacing.s) {
                CardHeader(title: "Viewings", symbol: "house.and.flag.fill", tint: Palette.frost,
                           subtitle: life.hasViewing(on: day) ? "Viewing today · \(done.count) of \(ViewingPrep.items.count) ready"
                           : "The house is on the market") {
                    Toggle("Viewing today", isOn: Binding(get: { life.hasViewing(on: day) }, set: { life.setViewing($0, on: day) }))
                        .labelsHidden()
                        .accessibilityLabel("Viewing today")
                }
                if life.hasViewing(on: day) {
                    ForEach(ViewingPrep.items) { item in
                        Button { life.toggleViewingPrep(item.id, on: day) } label: {
                            HStack {
                                Image(systemName: done.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(done.contains(item.id) ? Palette.success : Palette.textTertiary)
                                    .accessibilityHidden(true)
                                Text(item.title).foregroundStyle(Palette.textPrimary)
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(done.contains(item.id) ? "Done" : "Not done")
                    }
                }
            }
            .surface()
            .sensoryFeedback(.impact(weight: .light), trigger: done.count)
        }
    }
}

// MARK: - Maintenance

/// Settings › After Day 75. Sustainable targets, changed whenever life changes.
struct MaintenanceSettingsSection: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let targets = life.maintenanceTargets
        Section {
            Stepper("Steps: \(targets.steps.formatted())", value: binding(\.steps), in: 4_000...20_000, step: 500)
            Stepper("Exercise: \(targets.exerciseMinutes) min a day", value: binding(\.exerciseMinutes), in: 10...120, step: 5)
            Stepper("Water: \(targets.waterMl.formatted()) ml", value: binding(\.waterMl), in: 1_000...4_000, step: 250)
            Stepper("Reading: \(targets.pages) pages", value: binding(\.pages), in: 0...50, step: 5)
            Toggle("Keep tracking alcohol-free days", isOn: Binding(get: { targets.alcoholFree }, set: { value in
                var updated = life.maintenanceTargets
                updated.alcoholFree = value
                life.setMaintenanceTargets(updated)
            }))
        } header: {
            Text("After Day 75")
        } footer: {
            Text("Maintenance starts on \(life.timeline.maintenanceStart.longTitle). One workout a day, not two: the point was a healthier life, not rules forever. Change these whenever your circumstances change.")
        }
    }

    private func binding(_ key: WritableKeyPath<MaintenanceTargets, Int>) -> Binding<Int> {
        Binding(get: { life.maintenanceTargets[keyPath: key] }, set: { value in
            var updated = life.maintenanceTargets
            updated[keyPath: key] = value
            life.setMaintenanceTargets(updated)
        })
    }
}
