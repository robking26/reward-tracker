import PhotosUI
import SwiftUI

/// The daily operating screen: where you are, how you're doing, and the one next thing to do.
struct TodayView: View {
    @Environment(LifeModel.self) private var life
    @Binding var showingSettings: Bool
    @State private var inspecting: Ring?
    @State private var showingCamera = false
    @State private var openTask: ProjectTask?
    @State private var customAmount: HabitOccurrence?
    @State private var dayTypeSheet = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    TodayHeader(dayTypeSheet: $dayTypeSheet)
                    RingsCard(inspecting: $inspecting)
                    ChallengeTodayCard()
                    NextUpCard(showingCamera: $showingCamera, openTask: $openTask)
                    ReminderPermissionBanner()
                    WeeklyFocusBanner()
                    if let risk = worstRisk {
                        RiskBanner(forecast: risk)
                    }
                    if !life.todayPlan.dryOptions.isEmpty {
                        DryDayPrompt()
                    }
                    ForEach(DayPart.allCases, id: \.self) { part in
                        let habits = life.todayHabits.filter { $0.part == part }
                        if !habits.isEmpty {
                            ChecklistSection(part: part, habits: habits, showingCamera: $showingCamera, customAmount: $customAmount)
                        }
                    }
                    if !life.plannedTasks().isEmpty || life.todayPlan.laundry {
                        TodayTasksSection(openTask: $openTask)
                    }
                    if life.mode == .reset || life.mode == .build {
                        LifeResetStrip()
                    }
                    LifeResetSummaryLink()
                    UpcomingMilestone()
                }
                .padding(.horizontal, Spacing.page)
                .padding(.bottom, Spacing.xxl * 2)
            }
            .pageBackground()
            .navigationTitle("Today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { SettingsToolbarButton(isPresented: $showingSettings) }
            }
            .navigationDestination(for: ProjectID.self) { ProjectDetailView(project: $0) }
            .overlay(alignment: .bottom) { UndoBar() }
            .sheet(item: $inspecting) { RingDetailSheet(ring: $0) }
            .sheet(item: $openTask) { TaskDetailSheet(task: $0) }
            .sheet(item: $customAmount) { CustomAmountSheet(habit: $0) }
            .sheet(isPresented: $dayTypeSheet) { DayEditorSheet(day: life.today) }
            .fullScreenCover(isPresented: $showingCamera) { PhotoCaptureView() }
        }
    }

    private var worstRisk: ProjectForecast? {
        life.forecasts
            .filter { ProjectCatalogue.project($0.project).mandatory || $0.project == .market }
            .filter { [.offTrack, .atRisk, .blocked].contains($0.status) && $0.recommendation != nil }
            .min { $0.status.severity < $1.status.severity }
    }
}

extension Ring: Identifiable {
    var id: String { rawValue }

    var color: Color {
        switch self {
        case .move: TriRingsView.moveColor
        case .train: TriRingsView.trainColor
        case .habits: TriRingsView.habitsColor
        }
    }
}

// MARK: - Header

private struct TodayHeader: View {
    @Environment(LifeModel.self) private var life
    @Binding var dayTypeSheet: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(life.today.longTitle)
                .font(.display(28))
                .foregroundStyle(Palette.textPrimary)
            HStack(spacing: Spacing.xs) {
                Chip(text: life.mode == .execute ? "75 Hard" : life.phase.title, symbol: "flag.fill", tint: Palette.accent,
                     fill: Palette.accent.opacity(0.14))
                Button {
                    dayTypeSheet = true
                } label: {
                    Chip(text: life.todaySchedule.type.title, symbol: life.todaySchedule.type.symbol)
                }
                .accessibilityHint("Change today's type")
            }
            Text(life.timeline.countdown(on: life.today))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.textSecondary)
            + Text(life.timeline.secondaryCountdown(on: life.today).map { "  ·  \($0)" } ?? "")
                .font(.subheadline)
                .foregroundStyle(Palette.textTertiary)
            ForEach(life.todaySchedule.commitments) { commitment in
                Label {
                    Text([commitment.timeText, commitment.title].compactMap { $0 }.joined(separator: "  "))
                } icon: {
                    Image(systemName: commitment.kind.symbol)
                }
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
            }
        }
        .padding(.top, Spacing.xs)
    }
}

// MARK: - Rings and points

private struct RingsCard: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var inspecting: Ring?

    var body: some View {
        let rings = life.rings
        let points = life.points
        // At the largest text sizes the legend goes under the rings so words aren't broken.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
        layout {
            TriRingsView(move: rings[.move] ?? 0, train: rings[.train] ?? 0, habits: rings[.habits] ?? 0, lineWidth: 15)
                .frame(width: 132, height: 132)
                .animation(.spring(duration: 0.6), value: rings)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                ForEach(Ring.allCases) { ring in
                    Button {
                        inspecting = ring
                    } label: {
                        RingLegend(ring: ring, value: rings[ring])
                    }
                    .buttonStyle(.plain)
                }
                Divider().overlay(Palette.border)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(points.rounded)")
                        .font(.display(26))
                        .foregroundStyle(Palette.textPrimary)
                        .contentTransition(.numericText())
                    Text("points")
                        .font(.footnote)
                        .foregroundStyle(Palette.textTertiary)
                    Spacer(minLength: 0)
                }
                Text("\(life.weekTotal) of 700 this week" + (life.lastWeekTotal.map { " · last week \($0)" } ?? ""))
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .surface()
        .sensoryFeedback(.success, trigger: rings.values.allSatisfy { $0 >= 1 } && rings.count == 3)
    }
}

private struct RingLegend: View {
    @Environment(LifeModel.self) private var life
    let ring: Ring
    let value: Double?

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Circle().fill(ring.color).frame(width: 9, height: 9)
            Text(ring.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
            Spacer(minLength: 4)
            Text(detail)
                .font(.caption.monospacedDigit())
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows what counts towards this ring")
    }

    private var detail: String {
        guard let value else { return "Paused" }
        if value >= 1 { return "Closed" }
        let members = life.todayHabits.filter { $0.ring == ring && $0.isCounted }
        if ring != .habits, let habit = members.first {
            return Scoring.remainingText(habit, life.todayProgress[habit.id]) ?? "\(Int(value * 100))%"
        }
        let done = members.filter { life.isDone($0) }.count
        return "\(done) of \(members.count)"
    }
}

private struct RingDetailSheet: View {
    @Environment(LifeModel.self) private var life
    let ring: Ring

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(life.todayHabits.filter { $0.ring == ring }) { habit in
                        HStack {
                            Image(systemName: life.isDone(habit) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(life.isDone(habit) ? ring.color : Palette.textTertiary)
                            VStack(alignment: .leading) {
                                Text(habit.title)
                                Text(Scoring.remainingText(habit, life.todayProgress[habit.id]) ?? (habit.isCounted ? "Done" : "Paused"))
                                    .font(.caption)
                                    .foregroundStyle(Palette.textSecondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                } footer: {
                    Text(footer)
                }
            }
            .navigationTitle(ring.title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }

    private var footer: String {
        switch ring {
        case .move:
            let level = life.todayLevel
            return "Today's step target is \(level.steps.formatted()). Steps come from Apple Health; if you type some in, the larger number counts, never both."
                + (life.levelHoldReason.map { "\n\n\($0)" } ?? "")
        case .train:
            return "Exercise minutes from Apple Health, or logged here. Apple Health and logged minutes are never added together. Today: \(life.todayLevel.summary)."
        case .habits:
            return "Water, reading, the progress photo and, from January, alcohol-free. House jobs never affect this ring."
        }
    }
}

// MARK: - Next up

private struct NextUpCard: View {
    @Environment(LifeModel.self) private var life
    @Binding var showingCamera: Bool
    @Binding var openTask: ProjectTask?
    @State private var tick = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("NEXT UP")
                .font(.caption.weight(.bold))
                .tracking(1)
                .foregroundStyle(Palette.accent)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .heroCard(tint: Palette.accent)
        .sensoryFeedback(.impact(weight: .medium), trigger: tick)
    }

    @ViewBuilder private var content: some View {
        switch life.nextUp {
        case .habit(let id):
            if let habit = life.todayHabits.first(where: { $0.id == id }) {
                Label(habit.title, systemImage: habit.symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.textPrimary)
                if let text = Scoring.remainingText(habit, life.todayProgress[habit.id]) {
                    Text(text).font(.subheadline).foregroundStyle(Palette.textSecondary)
                }
                Button(actionTitle(habit)) { act(habit) }
                    .buttonStyle(PrimaryButtonStyle())
            }
        case .task(let id):
            if let task = ProjectCatalogue.task(id) {
                let item = life.todayPlan.items.first { $0.taskID == id }
                Label(item?.arranging == true ? "Arrange: \(task.title)" : task.title, systemImage: ProjectCatalogue.project(task.project).symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.textPrimary)
                Text(taskSubtitle(task, item))
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                HStack {
                    Button(item?.arranging == true ? life.taskState(id).stage.nextStep : "Done") {
                        tick += 1
                        if item?.arranging == true, let next = life.taskState(id).stage.next {
                            life.setStage(task, next)
                        } else {
                            life.complete(task)
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button("Details") { openTask = task }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
        case .laundry:
            let laundry = life.state.laundry
            Label("Laundry: \(laundry.nextAction.lowercased())", systemImage: "washer")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
            Text("Load \(laundry.loadsDone + 1) of \(LaundryState.backlog). A load counts once it's put away.")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
            Button(laundry.nextAction) {
                tick += 1
                life.advanceLaundry()
            }
            .buttonStyle(PrimaryButtonStyle())
        case .allDone:
            Label("Everything planned for today is done", systemImage: "checkmark.seal.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
            Text(life.completion >= 1 ? "A complete day. Rest, see Becky, read a little more if you want to."
                 : "The rest can wait for tomorrow.")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private func taskSubtitle(_ task: ProjectTask, _ item: PlannedItem?) -> String {
        var parts = [ProjectCatalogue.project(task.project).title]
        if let item, item.hours > 0 { parts.append(PlanFormat.hours(item.hours)) }
        if task.needsBecky { parts.append("with Becky") }
        if let person = task.withPerson { parts.append("with \(person)") }
        return parts.joined(separator: " · ")
    }

    private func actionTitle(_ habit: HabitOccurrence) -> String {
        switch habit.kind {
        case .photo: "Take photo"
        case .amount: "+\(Int(habit.quickAdds.dropFirst().first ?? habit.quickAdds.first ?? 1)) \(habit.unit)"
        case .minutes: "Log \(Int(habit.quickAdds.dropFirst().first ?? 30)) min"
        case .check, .steps: "Done"
        case .workouts: "Log on the Train tab"
        }
    }

    private func act(_ habit: HabitOccurrence) {
        tick += 1
        switch habit.kind {
        case .photo: showingCamera = true
        case .amount, .minutes: life.add(habit.quickAdds.dropFirst().first ?? habit.quickAdds.first ?? 1, to: habit)
        case .check, .steps: life.toggle(habit)
        case .workouts: break
        }
    }
}

// MARK: - Risk and weather

private struct RiskBanner: View {
    let forecast: ProjectForecast

    var body: some View {
        NavigationLink(value: forecast.project) {
            NoticeBanner(symbol: forecast.status.symbol,
                         title: "\(ProjectCatalogue.project(forecast.project).title): \(forecast.status.title.lowercased())",
                         message: forecast.recommendation ?? "",
                         tint: forecast.status == .offTrack ? Palette.error : Palette.warning)
        }
        .buttonStyle(.plain)
    }
}

private struct DryDayPrompt: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let titles = life.todayPlan.dryOptions.compactMap { ProjectCatalogue.task($0)?.title }
        HStack(spacing: Spacing.s) {
            IconTile(symbol: "sun.max", tint: Palette.kitchen, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("Dry today?")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.textPrimary)
                Text("If so: \(titles.joined(separator: ", ").lowercased()).")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("It's dry") { life.setDry(true, on: life.today) }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.bordered)
                .tint(Palette.kitchen)
        }
        .surface()
    }
}

// MARK: - Checklist

private struct ChecklistSection: View {
    @Environment(LifeModel.self) private var life
    let part: DayPart
    let habits: [HabitOccurrence]
    @Binding var showingCamera: Bool
    @Binding var customAmount: HabitOccurrence?

    var body: some View {
        let progress = life.todayProgress
        let sorted = habits.enumerated().sorted { a, b in
            let doneA = Scoring.isDone(a.element, progress[a.element.id]) || !a.element.isCounted
            let doneB = Scoring.isDone(b.element, progress[b.element.id]) || !b.element.isCounted
            return doneA == doneB ? a.offset < b.offset : !doneA
        }.map(\.element)
        let done = habits.filter { Scoring.isDone($0, progress[$0.id]) }.count
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(part.title)
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(done) of \(habits.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Palette.textTertiary)
            }
            .padding(.bottom, Spacing.xs)
            ForEach(sorted) { habit in
                HabitRow(habit: habit, showingCamera: $showingCamera, customAmount: $customAmount)
                if habit.id != sorted.last?.id { RowDivider() }
            }
        }
        .surface()
        .animation(.snappy, value: progress)
    }
}

private struct HabitRow: View {
    @Environment(LifeModel.self) private var life
    let habit: HabitOccurrence
    @Binding var showingCamera: Bool
    @Binding var customAmount: HabitOccurrence?
    @State private var tick = 0

    var body: some View {
        let progress = life.todayProgress[habit.id]
        let done = Scoring.isDone(habit, progress)
        HStack(spacing: Spacing.s) {
            Button(action: primary) {
                ZStack {
                    Circle()
                        .stroke(done ? Color.clear : Palette.border, lineWidth: 2)
                        .background(Circle().fill(done ? Palette.accent : Color.clear))
                    if done {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(Palette.onAccent)
                    } else if habit.kind == .amount || habit.kind == .minutes || habit.kind == .steps || habit.kind == .workouts {
                        Circle()
                            .trim(from: 0, to: Scoring.fraction(habit, progress))
                            .stroke(Palette.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                }
                .frame(width: 28, height: 28)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!habit.isCounted || habit.kind == .steps || habit.kind == .workouts)
            .accessibilityLabel(habit.title)
            .accessibilityValue(done ? "Done" : (Scoring.remainingText(habit, progress) ?? "Not done"))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(habit.title)
                        .font(.body)
                        .foregroundStyle(done || !habit.isCounted ? Palette.textTertiary : Palette.textPrimary)
                        .strikethrough(done && habit.kind == .check, color: Palette.textTertiary)
                    if habit.challenge {
                        Image(systemName: "flame.fill").font(.caption2).foregroundStyle(Palette.kitchen)
                            .accessibilityLabel("Challenge rule")
                    }
                    if !habit.essential {
                        Text("optional").font(.caption2).foregroundStyle(Palette.textTertiary)
                    }
                }
                if let detail = detail(progress) {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            Spacer(minLength: 0)
            if habit.isCounted && !done && (habit.kind == .amount || habit.kind == .minutes) {
                HStack(spacing: 6) {
                    ForEach(habit.quickAdds.prefix(habit.kind == .amount && habit.unit == "ml" ? 2 : 2), id: \.self) { amount in
                        Button("+\(Int(amount))") {
                            tick += 1
                            life.add(amount, to: habit)
                        }
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                        .fixedSize()
                        .buttonStyle(.bordered)
                        .tint(Palette.accent)
                        .accessibilityLabel("Add \(Int(amount)) \(habit.unit)")
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .contextMenu { menu }
        .sensoryFeedback(.impact(weight: .light), trigger: tick)
        .sensoryFeedback(.success, trigger: done) { old, new in !old && new }
    }

    private func detail(_ progress: HabitProgress?) -> String? {
        if !habit.isCounted { return habit.note }
        switch habit.kind {
        case .workouts:
            let value = Int(progress?.value ?? 0)
            return "\(min(value, Int(habit.target))) / \(Int(habit.target)) workouts" + (habit.note.map { " · \($0)" } ?? "")
        case .amount, .minutes, .steps:
            let value = progress?.value ?? 0
            let shown = habit.unit == "ml" ? "\(Int(value)) / \(Int(habit.target)) ml"
                : "\(Int(value).formatted()) / \(Int(habit.target).formatted()) \(habit.unit)"
            if habit.kind == .steps && progress?.hasData == false { return "No data from Apple Health yet" }
            return shown + (habit.note.map { " · \($0)" } ?? "")
        case .check, .photo:
            return habit.note
        }
    }

    @ViewBuilder private var menu: some View {
        if habit.kind == .amount || habit.kind == .minutes || habit.kind == .steps {
            Button("Enter an amount…", systemImage: "number") { customAmount = habit }
        }
        if habit.kind == .photo {
            Button("Take photo", systemImage: "camera") { showingCamera = true }
        }
        if life.lastAction != nil {
            Button("Undo last", systemImage: "arrow.uturn.backward") { life.undo() }
        }
    }

    private func primary() {
        tick += 1
        switch habit.kind {
        case .photo:
            if life.isDone(habit) { life.toggle(habit) } else { showingCamera = true }
        case .amount, .minutes:
            if life.isDone(habit) { customAmount = habit } else { life.add(habit.quickAdds.first ?? 1, to: habit) }
        case .check:
            // The journal habit opens the reflection; it's ticked by writing one.
            if habit.id == "journal" && !life.isDone(habit) {
                AppRouter.shared.sheet = .reflection
            } else {
                life.toggle(habit)
            }
        case .steps, .workouts:
            break
        }
    }
}

private struct CustomAmountSheet: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    let habit: HabitOccurrence
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Amount in \(habit.unit)", text: $text)
                        .keyboardType(.numberPad)
                } footer: {
                    Text(habit.kind == .steps
                         ? "Only for when Apple Health has nothing. The larger of the two counts, never both."
                         : "Recorded by hand. Going over the target doesn't add points.")
                }
            }
            .navigationTitle(habit.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        if let value = Double(text), value > 0 { life.add(value, to: habit) }
                        dismiss()
                    }
                    .disabled(Double(text) == nil)
                }
            }
        }
        .presentationDetents([.height(240)])
    }
}

// MARK: - Undo

private struct UndoBar: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        if let action = life.lastAction {
            HStack {
                Text(action.message)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)
                Spacer()
                Button("Undo") { life.undo() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.accent)
            }
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .background(Palette.elevated, in: Capsule())
            .padding(.horizontal, Spacing.page)
            .padding(.bottom, Spacing.s)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: action.id) {
                try? await Task.sleep(for: .seconds(5))
                if life.lastAction?.id == action.id { life.clearUndo() }
            }
        }
    }
}

// MARK: - Today's Life Reset work

private struct TodayTasksSection: View {
    @Environment(LifeModel.self) private var life
    @Binding var openTask: ProjectTask?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Life Reset today")
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                let hours = life.todayPlan.items.reduce(0) { $0 + $1.hours }
                if hours > 0 {
                    Text("about \(PlanFormat.hours(hours))")
                        .font(.caption)
                        .foregroundStyle(Palette.textTertiary)
                }
            }
            .padding(.bottom, Spacing.xs)
            let items = life.todayPlan.items
            ForEach(items) { item in
                if let task = ProjectCatalogue.task(item.taskID) {
                    TaskRow(task: task, item: item, openTask: $openTask)
                    RowDivider()
                }
            }
            if life.todayPlan.laundry {
                LaundryRow()
            }
        }
        .surface()
    }
}

struct TaskRow: View {
    @Environment(LifeModel.self) private var life
    let task: ProjectTask
    var item: PlannedItem?
    @Binding var openTask: ProjectTask?
    @State private var tick = 0

    var body: some View {
        let state = life.taskState(task.id)
        let done = state.isClosed
        let arranging = item?.arranging ?? (LifePlanner.isDelegated(task, state) && state.stage < .booked)
        HStack(spacing: Spacing.s) {
            Button {
                tick += 1
                if done { life.reopen(task) }
                else if arranging, let next = state.stage.next { life.setStage(task, next) }
                else { life.complete(task) }
            } label: {
                Image(systemName: done ? "checkmark.circle.fill" : (arranging ? "phone.circle" : "circle"))
                    .font(.system(size: 26))
                    .foregroundStyle(done ? Palette.accent : Palette.textTertiary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(done ? "Reopen" : (arranging ? state.stage.nextStep : "Mark done"))

            Button { openTask = task } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(arranging && !done ? "Arrange: \(task.title)" : task.title)
                        .font(.body)
                        .foregroundStyle(done ? Palette.textTertiary : Palette.textPrimary)
                        .multilineTextAlignment(.leading)
                    Text(subtitle(state, arranging: arranging))
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !done {
                Menu {
                    if !arranging, let item, item.hours < task.hours - state.hoursDone {
                        Button("Did \(PlanFormat.hours(item.hours)) on it", systemImage: "clock") { life.workedOn(task, hours: item.hours) }
                    }
                    Button("Later today", systemImage: "arrow.down") { life.laterToday(task) }
                    Button("Tomorrow", systemImage: "arrow.right") { life.postpone(task, to: life.today.plus(1)) }
                    Button("Blocked…", systemImage: "hand.raised") { openTask = task }
                    if task.delegable {
                        Button(LifePlanner.isDelegated(task, state) ? "Do it myself" : "Get professionals in", systemImage: "person.2") {
                            life.setDelegated(task, !LifePlanner.isDelegated(task, state))
                        }
                    }
                    if !ProjectCatalogue.project(task.project).mandatory {
                        Button("Skip", systemImage: "forward") { life.skip(task) }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(Palette.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("More options")
            }
        }
        .sensoryFeedback(.success, trigger: tick)
    }

    private func subtitle(_ state: TaskState, arranging: Bool) -> String {
        var parts: [String] = [ProjectCatalogue.project(task.project).title]
        if arranging { parts.append(state.stage.nextStep) }
        else if let item, item.hours > 0 { parts.append(PlanFormat.hours(item.hours)) }
        if state.hoursDone > 0 && !state.isClosed { parts.append("\(PlanFormat.hours(task.hours - state.hoursDone)) left") }
        if task.needsBecky { parts.append("with Becky") }
        if let person = task.withPerson { parts.append("with \(person)") }
        if task.needsDry { parts.append("needs a dry day") }
        return parts.joined(separator: " · ")
    }
}

struct LaundryRow: View {
    @Environment(LifeModel.self) private var life
    @State private var tick = 0

    var body: some View {
        let laundry = life.state.laundry
        HStack(spacing: Spacing.s) {
            IconTile(symbol: "washer", tint: Palette.frost, size: 34)
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("Laundry: \(laundry.nextAction.lowercased())")
                    .foregroundStyle(Palette.textPrimary)
                Text("\(laundry.loadsDone) of \(LaundryState.backlog) loads put away")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
            Spacer()
            Button(laundry.stage == .putAway ? "Put away" : "Next") {
                tick += 1
                life.advanceLaundry()
            }
            .font(.footnote.weight(.semibold))
            .buttonStyle(.bordered)
            .tint(Palette.frost)
            .accessibilityLabel(laundry.nextAction)
        }
        .padding(.vertical, Spacing.xxs)
        .sensoryFeedback(.success, trigger: tick)
    }
}

// MARK: - Compact Life Reset

private struct LifeResetStrip: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack {
                Text("Life Reset")
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                Text("\(Int((life.overallCompletion * 100).rounded()))% · \(life.today.days(to: Timeline.lloydsStart)) days to Lloyds")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Palette.textSecondary)
            }
            ForEach(life.forecasts.filter { ProjectCatalogue.project($0.project).mandatory }, id: \.project) { forecast in
                NavigationLink(value: forecast.project) {
                    ProjectProgressLine(forecast: forecast)
                }
                .buttonStyle(.plain)
            }
        }
        .surface()
    }
}

struct ProjectProgressLine: View {
    let forecast: ProjectForecast

    var body: some View {
        let project = ProjectCatalogue.project(forecast.project)
        HStack(spacing: Spacing.s) {
            Image(systemName: project.symbol)
                .frame(width: 22)
                .foregroundStyle(project.id.tint)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(project.title)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textPrimary)
                    Spacer()
                    StatusLabel(status: forecast.status)
                }
                ThinProgressBar(progress: forecast.fraction, tint: project.id.tint)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(forecast.tasksDone) of \(forecast.tasksTotal) done, \(forecast.status.title)")
    }
}

struct StatusLabel: View {
    let status: ProjectStatus

    var body: some View {
        Label(status.title, systemImage: status.symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(status.tint)
            .labelStyle(.titleAndIcon)
    }
}

extension ProjectStatus {
    var tint: Color {
        switch self {
        case .done, .onTrack: Palette.success
        case .atRisk, .waiting: Palette.warning
        case .offTrack, .blocked: Palette.error
        }
    }
}

extension ProjectID {
    var tint: Color {
        switch self {
        case .house: Palette.kitchen
        case .laundry: Palette.frost
        case .finances: Palette.success
        case .digital: Palette.rehab
        case .van: Palette.fresh
        case .health: Palette.rose
        case .market: Palette.accent
        case .stretch: Palette.textSecondary
        }
    }
}

// MARK: - Milestone

private struct UpcomingMilestone: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        if let next = life.timeline.milestones.first(where: { $0.day >= life.today }) {
            let days = life.today.days(to: next.day)
            HStack(spacing: Spacing.s) {
                Image(systemName: next.kind == .challenge ? "flame" : (next.kind == .personal ? "heart" : "flag.checkered"))
                    .foregroundStyle(Palette.textSecondary)
                Text(next.title)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                Text(days == 0 ? "Today" : "\(next.day.shortTitle) · \(days) day\(days == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
            .padding(.horizontal, Spacing.xxs)
        }
    }
}
