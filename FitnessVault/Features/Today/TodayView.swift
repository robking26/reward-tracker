import PhotosUI
import SwiftUI

/// Today is a to-do list: what's left, in the order you'd do it, then what's done. One tap does the obvious thing.
struct TodayView: View {
    @Environment(LifeModel.self) private var life
    @Environment(TrainingModel.self) private var training
    @Binding var showingSettings: Bool
    @State private var showingCamera = false
    /// The rehab session, opened from its to-do. Presented here, not from the row: List rows are rebuilt on
    /// every refresh, and a cover hosted by a row tore down anything opened on top of it (the form demo sheet).
    @State private var showingRehab = false
    @State private var rehabStarted = false
    @State private var openTask: ProjectTask?
    @State private var customAmount: HabitOccurrence?
    @State private var dayTypeSheet = false
    @State private var challengeSheet = false
    @State private var showingDone = false
    @State private var showingOptional = false

    var body: some View {
        let items = TodoItem.items(life)
        let essentials = items.filter(\.counts)
        let open = items.filter { !$0.isDone(life) }
        let toDo = open.filter(\.counts)
        let optional = open.filter { !$0.counts }
        let done = items.filter { $0.isDone(life) }
        NavigationStack {
            List {
                if !life.hasStarted {
                    StartsSoonSections()
                } else {
                Section {
                    TodaySummary(done: essentials.count - toDo.count, total: essentials.count)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: Spacing.xxs, bottom: Spacing.xs, trailing: Spacing.xxs))
                    if life.challengeDecision != nil || life.challengeResult(on: life.today.plus(-1))?.state == .awaitingReview {
                        ChallengeAlertRow { challengeSheet = true }
                    }
                }

                Section {
                    if toDo.isEmpty {
                        Label("All done for today", systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(Palette.success)
                            .padding(.vertical, Spacing.xs)
                    }
                    ForEach(toDo) { row($0) }
                } header: {
                    Text("To do")
                }

                if !optional.isEmpty {
                    Section {
                        DisclosureGroup(isExpanded: $showingOptional) {
                            ForEach(optional) { row($0) }
                        } label: {
                            Text("If you have time (\(optional.count))").foregroundStyle(Palette.textSecondary)
                        }
                    }
                }

                if !done.isEmpty {
                    Section {
                        DisclosureGroup(isExpanded: $showingDone) {
                            ForEach(done) { row($0) }
                        } label: {
                            Text("Done (\(done.count))").foregroundStyle(Palette.textSecondary)
                        }
                    }
                }

                if life.today < life.timeline.challengeStart {
                    RoadToDayOneSection(day: life.today)
                }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .animation(.snappy, value: done.map(\.id))
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dayTypeSheet = true } label: {
                        Label(life.todaySchedule.type.title, systemImage: life.todaySchedule.type.symbol)
                    }
                    .accessibilityHint("Change today's type")
                }
                ToolbarItem(placement: .topBarTrailing) { SettingsToolbarButton(isPresented: $showingSettings) }
            }
            .navigationDestination(for: ProjectID.self) { ProjectDetailView(project: $0) }
            .overlay(alignment: .bottom) { UndoBar() }
            .sheet(item: $openTask) { TaskDetailSheet(task: $0) }
            .sheet(item: $customAmount) { CustomAmountSheet(habit: $0) }
            .sheet(isPresented: $dayTypeSheet) { DayEditorSheet(day: life.today) }
            .sheet(isPresented: $challengeSheet) {
                NavigationStack {
                    ScrollView { ChallengeTodayCard().padding(Spacing.page) }
                        .pageBackground()
                        .navigationTitle("75 Hard")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { challengeSheet = false } } }
                }
                .presentationDetents([.medium, .large])
            }
            .fullScreenCover(isPresented: $showingCamera) { PhotoCaptureView() }
            .fullScreenCover(isPresented: $showingRehab, onDismiss: {
                // A rehab session started and finished from here ticks it off.
                if rehabStarted && !training.isActive,
                   let rehab = life.todayHabits.first(where: { $0.id == "rehab" }), !life.isDone(rehab) {
                    life.toggle(rehab)
                }
                rehabStarted = false
            }) {
                WorkoutFlowView(rehabOnly: true)
            }
            .onChange(of: training.isActive) { _, active in
                if active && showingRehab { rehabStarted = true }
            }
        }
    }

    @ViewBuilder private func row(_ item: TodoItem) -> some View {
        switch item {
        case .habit(let habit):
            HabitTodoRow(habit: habit, showingCamera: $showingCamera, showingRehab: $showingRehab, customAmount: $customAmount)
        case .task(let task, let planned):
            TaskTodoRow(task: task, item: planned, openTask: $openTask)
        case .laundry:
            LaundryTodoRow()
        }
    }
}

/// One line on Today's list.
enum TodoItem: Identifiable {
    case habit(HabitOccurrence)
    case task(ProjectTask, PlannedItem)
    case laundry

    var id: String {
        switch self {
        case .habit(let habit): "habit.\(habit.id)"
        case .task(let task, _): "task.\(task.id)"
        case .laundry: "laundry"
        }
    }

    /// Essentials and planned tasks count towards "x of y done"; optional habits don't.
    var counts: Bool {
        if case .habit(let habit) = self { return habit.essential }
        return true
    }

    @MainActor func isDone(_ life: LifeModel) -> Bool {
        switch self {
        case .habit(let habit): life.isDone(habit)
        case .task(let task, _): life.taskState(task.id).isClosed
        case .laundry: false
        }
    }

    /// Morning habits, daytime habits, today's tasks, then the evening. Paused habits are left off.
    @MainActor static func items(_ life: LifeModel) -> [TodoItem] {
        let habits = life.todayHabits.filter(\.isCounted)
        var list = habits.filter { $0.part != .evening }.map(TodoItem.habit)
        list += life.todayPlan.items.compactMap { item in ProjectCatalogue.task(item.taskID).map { TodoItem.task($0, item) } }
        if life.todayPlan.laundry { list.append(.laundry) }
        list += habits.filter { $0.part == .evening }.map(TodoItem.habit)
        return list
    }
}

/// The evening before the plan starts: nothing to do yet, and a look at tomorrow's list.
private struct StartsSoonSections: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let first = Timeline.prepStart
        let habits = life.habits(on: first).filter { $0.isCounted && $0.essential }
        let plan = life.plan(for: first)
        Section {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(life.timeline.countdown(on: life.today))
                    .font(.display(26))
                    .foregroundStyle(Palette.textPrimary)
                Text("Nothing to do today. Your list begins on \(first.longTitle). Here's what it will look like.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: Spacing.xxs, bottom: Spacing.xs, trailing: Spacing.xxs))
        }
        Section {
            ForEach(habits.filter { $0.part != .evening }) { habit in
                Label(habit.todoTitle, systemImage: habit.symbol).foregroundStyle(Palette.textPrimary)
            }
            ForEach(plan.items) { item in
                if let task = ProjectCatalogue.task(item.taskID) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(task.todoTitle(arranging: item.arranging, stage: life.taskState(task.id).stage))
                                .foregroundStyle(Palette.textPrimary)
                            Text(task.todoDetail(item, arranging: item.arranging))
                                .font(.caption).foregroundStyle(Palette.textSecondary)
                        }
                    } icon: {
                        Image(systemName: item.arranging ? "phone" : ProjectCatalogue.project(task.project).symbol)
                    }
                }
            }
            if plan.laundry {
                Label("Laundry: put a load on", systemImage: "washer").foregroundStyle(Palette.textPrimary)
            }
            ForEach(habits.filter { $0.part == .evening }) { habit in
                Label(habit.todoTitle, systemImage: habit.symbol).foregroundStyle(Palette.textPrimary)
            }
        } header: {
            Text(first == life.today.plus(1) ? "Tomorrow's list" : "\(first.longTitle)'s list")
        }
        RoadToDayOneSection(day: first)
    }
}

private struct TodaySummary: View {
    @Environment(LifeModel.self) private var life
    let done: Int
    let total: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(life.timeline.countdown(on: life.today) + "  ·  \(done) of \(total) done")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.textSecondary)
            ThinProgressBar(progress: total > 0 ? Double(done) / Double(total) : 1)
            ForEach(life.todaySchedule.commitments) { commitment in
                Label([commitment.timeText, commitment.title].compactMap { $0 }.joined(separator: "  "),
                      systemImage: commitment.kind.symbol)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ChallengeAlertRow: View {
    @Environment(LifeModel.self) private var life
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.s) {
                Image(systemName: "flag.fill").foregroundStyle(Palette.warning)
                VStack(alignment: .leading, spacing: 2) {
                    if let decision = life.challengeDecision {
                        Text("Day \(decision.number) needs a decision").foregroundStyle(Palette.textPrimary)
                    } else {
                        Text("Yesterday is still open").foregroundStyle(Palette.textPrimary)
                    }
                    Text("Nothing is lost. Tap to choose.").font(.caption).foregroundStyle(Palette.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.textTertiary)
            }
        }
    }
}

// MARK: - Rows

/// A habit: tap once to do it. Water adds a glass, reading and exercise are marked done, the photo opens the camera.
private struct HabitTodoRow: View {
    @Environment(LifeModel.self) private var life
    @Environment(TrainingModel.self) private var training
    let habit: HabitOccurrence
    @Binding var showingCamera: Bool
    @Binding var showingRehab: Bool
    @Binding var customAmount: HabitOccurrence?
    @State private var tick = 0

    var body: some View {
        let progress = life.todayProgress[habit.id]
        let done = Scoring.isDone(habit, progress)
        Button(action: tap) {
            HStack(spacing: Spacing.s) {
                TickCircle(done: done, fraction: Scoring.fraction(habit, progress), symbol: automatic ? habit.symbol : nil)
                VStack(alignment: .leading, spacing: 2) {
                    Text(habit.todoTitle)
                        .foregroundStyle(done ? Palette.textTertiary : Palette.textPrimary)
                        .strikethrough(done, color: Palette.textTertiary)
                    if let detail = detail(progress, done: done) {
                        Text(detail).font(.caption).foregroundStyle(Palette.textSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { menu }
        .accessibilityLabel(habit.todoTitle)
        .accessibilityValue(done ? "Done" : (detail(progress, done: done) ?? "Not done"))
        .accessibilityHint(hint)
        .sensoryFeedback(.impact(weight: .light), trigger: tick)
        .sensoryFeedback(.success, trigger: done) { old, new in !old && new }
    }

    private var isRehab: Bool { habit.id == "rehab" }

    /// Steps and the two challenge workouts are counted for you.
    private var automatic: Bool { habit.kind == .steps || habit.kind == .workouts }

    private var waterStep: Double { habit.quickAdds.dropFirst().first ?? habit.quickAdds.first ?? 250 }

    private func detail(_ progress: HabitProgress?, done: Bool) -> String? {
        let value = progress?.value ?? 0
        switch habit.kind {
        case .steps:
            if progress?.hasData == false { return "Counted by Apple Health" }
            return value > 0 ? "\(Int(value).formatted()) so far · from Apple Health" : "Counted by Apple Health"
        case .workouts:
            return "\(min(Int(value), Int(habit.target))) of \(Int(habit.target)) done · counted from Train and Apple Health"
        case .amount where habit.unit == "ml":
            return done ? nil : "\(Int(value).formatted()) ml so far · tap for +\(Int(waterStep)) ml"
        case .amount, .minutes:
            let note = habit.id == "exercise" ? habit.note : nil
            let parts = [value > 0 ? "\(Int(value)) \(habit.unit) so far" : nil, note].compactMap { $0 }
            return done || parts.isEmpty ? nil : parts.joined(separator: " · ")
        case .photo:
            return done ? nil : "Tap to take it"
        case .check:
            if isRehab && !done {
                return habit.note ?? "Tap to start · \(training.makeRehabPlan().estimatedMinutes) min, your physio routine"
            }
            return nil
        }
    }

    private var hint: String {
        switch habit.kind {
        case .steps: "Counted by Apple Health. Touch and hold to enter steps."
        case .workouts: "Opens Train."
        case .amount where habit.unit == "ml": "Adds \(Int(waterStep)) millilitres."
        case .photo: "Opens the camera."
        case .check where isRehab: "Opens the knee rehab session. Touch and hold to mark it done."
        default: "Marks it done or not done."
        }
    }

    @ViewBuilder private var menu: some View {
        if habit.kind == .amount || habit.kind == .minutes || habit.kind == .steps {
            Button("Enter an amount…", systemImage: "number") { customAmount = habit }
        }
        if isRehab && !life.isDone(habit) {
            Button("Mark done", systemImage: "checkmark") { life.toggle(habit) }
        }
        if life.lastAction != nil {
            Button("Undo last", systemImage: "arrow.uturn.backward") { life.undo() }
        }
    }

    private func tap() {
        tick += 1
        let done = life.isDone(habit)
        switch habit.kind {
        case .photo:
            if done { life.toggle(habit) } else { showingCamera = true }
        case .amount where habit.unit == "ml":
            if done { customAmount = habit } else { life.add(waterStep, to: habit) }
        case .amount, .minutes:
            // Reading and exercise: one tap means "did it". Anything partial goes in with touch and hold.
            if done { customAmount = habit }
            else { life.add(max(0, habit.target - (life.todayProgress[habit.id]?.value ?? 0)), to: habit) }
        case .check:
            if habit.id == "journal" && !done { AppRouter.shared.sheet = .reflection }
            else if isRehab && !done && !training.isActive { showingRehab = true }
            else { life.toggle(habit) }
        case .steps:
            customAmount = habit
        case .workouts:
            AppRouter.shared.tab = .train
        }
    }
}

/// A planned Life Reset task: tap to mark it done (or move an arrangement on). Swipe for later.
private struct TaskTodoRow: View {
    @Environment(LifeModel.self) private var life
    let task: ProjectTask
    let item: PlannedItem
    @Binding var openTask: ProjectTask?
    @State private var tick = 0

    var body: some View {
        let state = life.taskState(task.id)
        let done = state.isClosed
        let arranging = item.arranging && !done
        HStack(spacing: Spacing.s) {
            Button {
                tick += 1
                if done { life.reopen(task) }
                else if arranging, let next = state.stage.next { life.setStage(task, next) }
                else { life.complete(task) }
            } label: {
                HStack(spacing: Spacing.s) {
                    TickCircle(done: done, fraction: 0, symbol: arranging ? "phone" : nil)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.todoTitle(arranging: arranging, stage: state.stage))
                            .foregroundStyle(done ? Palette.textTertiary : Palette.textPrimary)
                            .strikethrough(done, color: Palette.textTertiary)
                            .multilineTextAlignment(.leading)
                        Text(subtitle(state, arranging: arranging)).font(.caption).foregroundStyle(Palette.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(done ? "Marks it not done" : (arranging ? state.stage.nextStep : "Marks it done"))
            Button { openTask = task } label: {
                Image(systemName: "info.circle").foregroundStyle(Palette.textTertiary).frame(width: 36, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Details for \(task.title)")
        }
        .swipeActions(edge: .trailing) {
            if !done {
                Button("Tomorrow", systemImage: "arrow.right") { life.postpone(task, to: life.today.plus(1)) }
                    .tint(Palette.frost)
            }
        }
        .sensoryFeedback(.success, trigger: tick)
    }

    private func subtitle(_ state: TaskState, arranging: Bool) -> String {
        var parts = [task.project == .finances ? "Finances" : ProjectCatalogue.project(task.project).title]
        if arranging { parts.append("a call or email; a professional does the job") } else if item.hours > 0 { parts.append(PlanFormat.hours(item.hours)) }
        if task.needsBecky { parts.append("with Becky") }
        return parts.joined(separator: " · ")
    }
}

private struct LaundryTodoRow: View {
    @Environment(LifeModel.self) private var life
    @State private var tick = 0

    var body: some View {
        let laundry = life.state.laundry
        Button {
            tick += 1
            life.advanceLaundry()
        } label: {
            HStack(spacing: Spacing.s) {
                TickCircle(done: false, fraction: Double(laundry.loadsDone) / Double(LaundryState.backlog), symbol: "washer")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Laundry: \(laundry.nextAction.lowercased())").foregroundStyle(Palette.textPrimary)
                    Text("\(laundry.loadsDone) of \(LaundryState.backlog) loads put away").font(.caption).foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(laundry.nextAction)
        .sensoryFeedback(.success, trigger: tick)
    }
}

/// The round tick: empty, filling as you go, or ticked. A symbol inside for things counted for you.
private struct TickCircle: View {
    let done: Bool
    let fraction: Double
    var symbol: String?

    var body: some View {
        ZStack {
            Circle()
                .stroke(done ? Color.clear : Palette.border, lineWidth: 2)
                .background(Circle().fill(done ? Palette.accent : Color.clear))
            if done {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(Palette.onAccent)
            } else {
                if fraction > 0 {
                    Circle()
                        .trim(from: 0, to: min(1, fraction))
                        .stroke(Palette.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                }
            }
        }
        .frame(width: 30, height: 30)
        .padding(.vertical, Spacing.xxs)
        .accessibilityHidden(true)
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

// MARK: - Rings and points

/// Today's rings and points. Lives on Progress; Today is just the list.
struct RingsCard: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var inspecting: Ring?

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
        .sheet(item: $inspecting) { RingDetailSheet(ring: $0) }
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

// MARK: - Risk and weather

struct RiskBanner: View {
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

struct DryDayPrompt: View {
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
