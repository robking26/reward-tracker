import SwiftUI

/// The Life Reset overview: every project against the 24 January deadline, worst first.
struct LifeView: View {
    @Environment(LifeModel.self) private var life
    @Binding var showingSettings: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    LifeResetHeader()
                    if let risk = worstRisk { RiskBanner(forecast: risk) }
                    if !life.todayPlan.dryOptions.isEmpty { DryDayPrompt() }
                    LifeResetSummaryLink()
                    ViewingPrepCard()
                    let mandatory = life.forecasts.filter { ProjectCatalogue.project($0.project).mandatory }
                    let open = mandatory.filter { $0.status != .done }.sorted { $0.status.severity < $1.status.severity }
                    ForEach(open, id: \.project) { forecast in
                        NavigationLink(value: forecast.project) { ProjectCard(forecast: forecast) }
                            .buttonStyle(.plain)
                    }
                    if let market = life.forecast(.market), market.status != .done, life.today >= London.day(2027, 1, 1) || market.tasksDone > 0 {
                        SectionTitle(title: "Next: go to market", detail: "February")
                        NavigationLink(value: ProjectID.market) { ProjectCard(forecast: market) }.buttonStyle(.plain)
                    }
                    if life.mandatoryOnTrack, let stretch = life.forecast(.stretch), stretch.status != .done {
                        SectionTitle(title: "Stretch", detail: "Optional")
                        NavigationLink(value: ProjectID.stretch) { ProjectCard(forecast: stretch) }.buttonStyle(.plain)
                    }
                    let finished = life.forecasts.filter { $0.status == .done }
                    if !finished.isEmpty {
                        SectionTitle(title: "Completed")
                        VStack(spacing: Spacing.s) {
                            ForEach(finished, id: \.project) { forecast in
                                NavigationLink(value: forecast.project) { ProjectProgressLine(forecast: forecast) }
                                    .buttonStyle(.plain)
                            }
                        }
                        .surface()
                    }
                    SectionTitle(title: "Schedule")
                    NavigationLink { ScheduleView() } label: {
                        TileRow(title: "Days and commitments", subtitle: "Day types, office days, dry days, football",
                                symbol: "calendar", tint: Palette.frost)
                            .surface()
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, Spacing.page)
                .padding(.bottom, Spacing.xl)
            }
            .pageBackground()
            .navigationTitle("Life")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { SettingsToolbarButton(isPresented: $showingSettings) }
            }
            .navigationDestination(for: ProjectID.self) { ProjectDetailView(project: $0) }
        }
    }

    private var worstRisk: ProjectForecast? {
        life.forecasts
            .filter { ProjectCatalogue.project($0.project).mandatory || $0.project == .market }
            .filter { [.offTrack, .atRisk, .blocked].contains($0.status) && $0.recommendation != nil }
            .min { $0.status.severity < $1.status.severity }
    }
}

private struct LifeResetHeader: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let completion = life.overallCompletion
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(life.isLifeResetComplete ? "Life Reset complete" : "Life Reset")
                .font(.caption.weight(.bold))
                .tracking(1)
                .foregroundStyle(Palette.accent)
            HStack(alignment: .firstTextBaseline) {
                Text("\(Int((completion * 100).rounded()))%")
                    .font(.display(40))
                    .foregroundStyle(Palette.textPrimary)
                Text("of the work done")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
            }
            ThinProgressBar(progress: completion, height: 8)
            let toLloyds = life.today.days(to: Timeline.lloydsStart)
            Text(toLloyds > 0
                 ? "Aim to finish by Fri 22 January. Deadline Sun 24 January. \(toLloyds) days until Lloyds."
                 : "Lloyds has started. Anything left is shown honestly below.")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .heroCard(tint: Palette.accent)
    }
}

struct ProjectCard: View {
    @Environment(LifeModel.self) private var life
    let forecast: ProjectForecast

    var body: some View {
        let project = ProjectCatalogue.project(forecast.project)
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: project.title, symbol: project.symbol, tint: project.id.tint, subtitle: counts) {
                StatusLabel(status: forecast.status)
            }
            ThinProgressBar(progress: forecast.fraction, tint: project.id.tint)
            if forecast.project == .laundry {
                LaundryRow()
            } else if let next = life.nextTask(in: forecast.project) {
                Label("Next: \(next.title)", systemImage: "arrow.right.circle")
                    .font(.footnote)
                    .foregroundStyle(Palette.textPrimary)
            }
            if !forecast.waitingOn.isEmpty {
                Label("Waiting on: \(forecast.waitingOn.joined(separator: ", ").lowercased())", systemImage: "hourglass")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
            if let recommendation = forecast.recommendation {
                Text(recommendation)
                    .font(.caption)
                    .foregroundStyle(forecast.status.tint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .surface()
    }

    private var counts: String {
        var parts = ["\(forecast.tasksDone) of \(forecast.tasksTotal) \(forecast.project == .laundry ? "loads" : "done")"]
        if forecast.hoursLeft > 0 { parts.append("~\(PlanFormat.hours(forecast.hoursLeft)) left") }
        if let finish = forecast.finish, forecast.status != .done { parts.append("forecast \(finish.shortTitle)") }
        else if forecast.finish == nil && forecast.status != .done { parts.append("no finish in sight") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Project detail

struct ProjectDetailView: View {
    @Environment(LifeModel.self) private var life
    let project: ProjectID
    @State private var openTask: ProjectTask?

    var body: some View {
        let info = ProjectCatalogue.project(project)
        let tasks = life.tasks(in: project)
        let open = tasks.filter { !life.taskState($0.id).isClosed }
        let closed = tasks.filter { life.taskState($0.id).isClosed }
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                if let forecast = life.forecast(project) {
                    ProjectCard(forecast: forecast)
                }
                if project == .laundry {
                    LaundryDetail()
                } else {
                    if !open.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("To do").font(.headline).foregroundStyle(Palette.textPrimary).padding(.bottom, Spacing.xs)
                            ForEach(open) { task in
                                TaskListRow(task: task, openTask: $openTask)
                                if task.id != open.last?.id { RowDivider() }
                            }
                        }
                        .surface()
                    }
                    if !closed.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Done").font(.headline).foregroundStyle(Palette.textPrimary).padding(.bottom, Spacing.xs)
                            ForEach(closed) { task in
                                TaskListRow(task: task, openTask: $openTask)
                                if task.id != closed.last?.id { RowDivider() }
                            }
                        }
                        .surface()
                    }
                }
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Definition of done").font(.headline).foregroundStyle(Palette.textPrimary)
                    ForEach(info.definitionOfDone, id: \.self) { line in
                        Label(line, systemImage: life.forecast(project)?.status == .done ? "checkmark.circle.fill" : "circle")
                            .font(.footnote)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    Text(info.mandatory ? "Must be done by \(info.deadline.shortTitle). Aim for \(info.preferred.shortTitle)."
                         : "Target \(info.preferred.shortTitle), latest \(info.deadline.shortTitle).")
                        .font(.caption)
                        .foregroundStyle(Palette.textTertiary)
                        .padding(.top, Spacing.xxs)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .surface()
            }
            .padding(.horizontal, Spacing.page)
            .padding(.bottom, Spacing.xl)
        }
        .pageBackground()
        .navigationTitle(info.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $openTask) { TaskDetailSheet(task: $0) }
    }
}

private struct TaskListRow: View {
    @Environment(LifeModel.self) private var life
    let task: ProjectTask
    @Binding var openTask: ProjectTask?

    var body: some View {
        let state = life.taskState(task.id)
        Button { openTask = task } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: icon(state))
                    .foregroundStyle(state.isClosed ? Palette.accent : (state.status == .blocked ? Palette.error : Palette.textTertiary))
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                        .foregroundStyle(state.isClosed ? Palette.textTertiary : Palette.textPrimary)
                        .multilineTextAlignment(.leading)
                    Text(detail(state))
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Palette.textTertiary)
            }
            .padding(.vertical, Spacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func icon(_ state: TaskState) -> String {
        if state.isClosed { return "checkmark.circle.fill" }
        if state.status == .blocked { return "hand.raised.fill" }
        if task.kind == .wait { return "hourglass" }
        if LifePlanner.isDelegated(task, state) { return "person.2" }
        return "circle"
    }

    private func detail(_ state: TaskState) -> String {
        if let done = state.completedOn, state.isClosed { return "Done \(done.shortTitle)" }
        if state.status == .blocked { return "Blocked" + (state.blockedReason.map { ": \($0)" } ?? "") }
        var parts: [String] = []
        if task.kind == .wait {
            parts.append(state.expectedOn.map { "Expected \($0.shortTitle)" } ?? "No date yet")
        } else if LifePlanner.isDelegated(task, state) {
            parts.append("Professionals · \(state.stage.title.lowercased())")
            if let date = state.expectedOn { parts.append(date.shortTitle) }
        } else {
            parts.append(PlanFormat.hours(max(0, task.hours - state.hoursDone)))
        }
        if let latest = task.latest { parts.append("by \(latest.shortTitle)") }
        if task.needsBecky { parts.append("with Becky") }
        if task.needsDry { parts.append("dry day") }
        if let deferred = state.deferredTo, deferred > life.today { parts.append("moved to \(deferred.shortTitle)") }
        return parts.joined(separator: " · ")
    }
}

private struct LaundryDetail: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let laundry = life.state.laundry
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("\(laundry.loadsDone) of \(LaundryState.backlog) loads put away")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
            HStack(spacing: 4) {
                ForEach(0..<LaundryState.backlog, id: \.self) { index in
                    Capsule()
                        .fill(index < laundry.loadsDone ? Palette.frost : (index == laundry.loadsDone && laundry.stage != nil
                                                                           ? Palette.frost.opacity(0.45) : Palette.elevated))
                        .frame(height: 10)
                }
            }
            .accessibilityHidden(true)
            HStack {
                ForEach(LaundryState.Stage.allCases, id: \.self) { stage in
                    Text(stage.title)
                        .font(.caption2.weight(stage == laundry.stage ? .bold : .regular))
                        .foregroundStyle(stage == laundry.stage ? Palette.frost : Palette.textTertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            if !laundry.isCleared {
                Button(laundry.nextAction) { life.advanceLaundry() }
                    .buttonStyle(PrimaryButtonStyle(tint: Palette.frost))
            } else {
                Label("Backlog cleared. From here it's the evening reset: put clean washing away the same day.",
                      systemImage: "checkmark.seal.fill")
                    .font(.footnote)
                    .foregroundStyle(Palette.success)
            }
            Text("One load a day clears it by 21 December. Two on a dry day if the first is already drying.")
                .font(.caption)
                .foregroundStyle(Palette.textTertiary)
        }
        .surface()
    }
}

// MARK: - Task detail

struct TaskDetailSheet: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    let task: ProjectTask
    @State private var blockReason = ""
    @State private var showingBlock = false
    @State private var moveDate = Date.now
    @State private var expectedDate = Date.now
    @State private var note = ""
    @State private var sessionHours = 1.0

    var body: some View {
        let state = life.taskState(task.id)
        let delegated = LifePlanner.isDelegated(task, state)
        NavigationStack {
            Form {
                Section {
                    Label(ProjectCatalogue.project(task.project).title, systemImage: ProjectCatalogue.project(task.project).symbol)
                        .foregroundStyle(task.project.tint)
                    if !task.detail.isEmpty { Text(task.detail) }
                    if let safety = task.safety {
                        Label(safety, systemImage: "exclamationmark.shield")
                            .font(.footnote)
                            .foregroundStyle(Palette.warning)
                    }
                    LabeledContent("Status", value: statusText(state))
                    if task.kind != .wait {
                        LabeledContent("Estimate", value: PlanFormat.hours(task.hours))
                    }
                    if let latest = task.latest { LabeledContent("Aim to finish by", value: latest.shortTitle) }
                    if task.needsBecky { Label("Needs Becky", systemImage: "heart") }
                    if let person = task.withPerson { Label("With \(person)", systemImage: "person") }
                    if task.needsDry { Label("Needs a dry day", systemImage: "sun.max") }
                }

                if !task.dependsOn.isEmpty {
                    Section("Comes after") {
                        ForEach(task.dependsOn, id: \.self) { id in
                            if let dep = ProjectCatalogue.task(id) {
                                Label(dep.title, systemImage: life.taskState(id).isClosed ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(life.taskState(id).isClosed ? Palette.textSecondary : Palette.textPrimary)
                            }
                        }
                    }
                }

                if !task.materials.isEmpty {
                    Section("Materials") {
                        ForEach(task.materials, id: \.self) { Text($0) }
                    }
                }

                if task.delegable && !state.isClosed {
                    Section {
                        Toggle("Get professionals in", isOn: Binding(get: { delegated }, set: { life.setDelegated(task, $0) }))
                        if delegated {
                            Picker("Stage", selection: Binding(get: { state.stage }, set: { life.setStage(task, $0) })) {
                                ForEach(ContractorStage.allCases, id: \.self) { Text($0.title).tag($0) }
                            }
                            DatePicker("Booked for", selection: $expectedDate, displayedComponents: .date)
                                .onChange(of: expectedDate) { _, date in life.setExpected(task, DayKey(date, calendar: London.calendar)) }
                        }
                    } header: {
                        Text("Help")
                    } footer: {
                        Text("The app never contacts anyone or spends money. Track each step here.")
                    }
                }

                if task.kind == .wait && !state.isClosed {
                    Section {
                        DatePicker("Expected", selection: $expectedDate, displayedComponents: .date)
                            .onChange(of: expectedDate) { _, date in life.setExpected(task, DayKey(date, calendar: London.calendar)) }
                        Button("It's happened") { life.complete(task); dismiss() }
                    } footer: {
                        Text(expectedFooter(state))
                    }
                }

                Section {
                    if state.isClosed || state.status == .blocked {
                        Button("Reopen") { life.reopen(task) }
                    } else if task.kind != .wait {
                        Button("Done") { life.complete(task); dismiss() }
                            .fontWeight(.semibold)
                        if !delegated && task.hours > 1 {
                            Stepper("Did \(PlanFormat.hours(sessionHours)) on it", value: $sessionHours, in: 0.5...max(0.5, task.hours), step: 0.5)
                            Button("Log that session") { life.workedOn(task, hours: sessionHours) }
                        }
                        DatePicker("Move to", selection: $moveDate, in: Date.now..., displayedComponents: .date)
                        Button("Move") { life.postpone(task, to: DayKey(moveDate, calendar: London.calendar)); dismiss() }
                        Button("Blocked…") { showingBlock = true }
                        if !ProjectCatalogue.project(task.project).mandatory {
                            Button("Skip", role: .destructive) { life.skip(task); dismiss() }
                        }
                    }
                } footer: {
                    if ProjectCatalogue.project(task.project).mandatory {
                        Text("Mandatory work can be moved, but never quietly past 24 January.")
                    }
                }

                Section("Notes") {
                    TextField("Notes", text: $note, axis: .vertical)
                        .onSubmit { life.setNote(task, note) }
                }
            }
            .navigationTitle(task.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") {
                        if note != (state.note ?? "") { life.setNote(task, note) }
                        dismiss()
                    }
                }
            }
            .alert("What's blocking it?", isPresented: $showingBlock) {
                TextField("Reason", text: $blockReason)
                Button("Mark blocked") { life.block(task, reason: blockReason) }
                Button("Cancel", role: .cancel) {}
            }
            .onAppear {
                note = state.note ?? ""
                if let expected = state.expectedOn { expectedDate = expected.startDate(calendar: London.calendar) }
                sessionHours = min(2, task.hours)
            }
        }
    }

    private func statusText(_ state: TaskState) -> String {
        switch state.status {
        case .done: state.completedOn.map { "Done \($0.shortTitle)" } ?? "Done"
        case .skipped: "Skipped"
        case .blocked: "Blocked" + (state.blockedReason.map { ": \($0)" } ?? "")
        case .todo:
            state.hoursDone > 0 ? "\(PlanFormat.hours(task.hours - state.hoursDone)) left" : "To do"
        }
    }

    private func expectedFooter(_ state: TaskState) -> String {
        if task.id == "van.mattress.arrive", let date = state.expectedOn, date > Timeline.preferredFinish {
            return "That's after 22 January. Look at a faster supplier or ask about an earlier slot now."
        }
        return state.expectedOn == nil ? "Enter the date when you know it. Until then the forecast assumes about \(task.leadDays) days."
            : "The forecast uses this date."
    }
}

// MARK: - Schedule

struct DayEditorSheet: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    let day: DayKey

    var body: some View {
        let schedule = life.schedule(for: day)
        let override = life.override(for: day)
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: Binding(get: { override.type }, set: { life.setDayType($0, on: day) })) {
                        Text("Automatic (\(ScheduleRules.baseType(on: day, officeWeekdays: life.state.officeWeekdays).title))")
                            .tag(DayType?.none)
                        ForEach(DayType.allCases) { Text($0.title).tag(DayType?.some($0)) }
                    }
                    Toggle("Dry enough for outdoor jobs", isOn: Binding(get: { schedule.dry }, set: { life.setDry($0, on: day) }))
                    Toggle("Becky's free for a joint task", isOn: Binding(get: { schedule.beckyFree }, set: { life.setBeckyFree($0, on: day) }))
                } footer: {
                    Text("Recovery and illness days pause training targets and lighten the plan. Project time: \(PlanFormat.hours(schedule.projectHours)), up to \(schedule.taskLimit) tasks.")
                }
                if !schedule.commitments.isEmpty {
                    Section("Commitments") {
                        ForEach(schedule.commitments) { item in
                            Label([item.timeText, item.title].compactMap { $0 }.joined(separator: "  "), systemImage: item.kind.symbol)
                        }
                    }
                }
            }
            .navigationTitle(day.longTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ScheduleView: View {
    @Environment(LifeModel.self) private var life
    @State private var editing: DayKey?
    @State private var adding = false

    private let weekdays: [(number: Int, name: String)] = [(2, "Mon"), (3, "Tue"), (4, "Wed"), (5, "Thu"), (6, "Fri")]

    var body: some View {
        List {
            Section {
                HStack {
                    ForEach(weekdays.indices, id: \.self) { index in
                        let day = weekdays[index]
                        let on = life.state.officeWeekdays.contains(day.number)
                        Button(day.name) {
                            var days = life.state.officeWeekdays
                            if on { days.remove(day.number) } else { days.insert(day.number) }
                            life.setOfficeWeekdays(days)
                        }
                        .buttonStyle(.bordered)
                        .tint(on ? Palette.accent : Palette.textTertiary)
                        .accessibilityValue(on ? "Office day" : "Not an office day")
                    }
                }
            } header: {
                Text("Office days from 25 January")
            } footer: {
                Text("Pick your two once they're confirmed. Until then, work days are treated as working from home.")
            }
            Section("Next three weeks") {
                ForEach(life.today.through(life.today.plus(20)), id: \.self) { day in
                    let schedule = life.schedule(for: day)
                    Button { editing = day } label: {
                        HStack {
                            Image(systemName: schedule.type.symbol).frame(width: 24).foregroundStyle(Palette.textSecondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(day.shortTitle).foregroundStyle(Palette.textPrimary)
                                Text(([schedule.type.title] + schedule.commitments.map(\.title)).joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(Palette.textSecondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            if schedule.dry { Image(systemName: "sun.max").foregroundStyle(Palette.kitchen) }
                        }
                    }
                }
            }
            Section("Commitments") {
                ForEach(life.state.commitments.filter { $0.day >= life.today }.sorted { $0.day < $1.day }) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                        Text([item.day.shortTitle, item.timeText].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .swipeActions { Button("Remove", role: .destructive) { life.removeCommitment(item) } }
                }
                Button("Add a commitment", systemImage: "plus") { adding = true }
            }
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle("Schedule")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { DayEditorSheet(day: $0) }
        .sheet(isPresented: $adding) { AddCommitmentSheet() }
    }
}

extension DayKey: Identifiable {
    var id: String { description }
}

private struct AddCommitmentSheet: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var date = Date.now
    @State private var hasTime = true
    @State private var kind: FixedCommitment.Kind = .other
    @State private var hours = 1.0

    var body: some View {
        NavigationStack {
            Form {
                TextField("What", text: $title)
                DatePicker("When", selection: $date, displayedComponents: hasTime ? [.date, .hourAndMinute] : [.date])
                Toggle("Has a start time", isOn: $hasTime)
                Picker("Kind", selection: $kind) {
                    ForEach(FixedCommitment.Kind.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                Stepper("Takes \(PlanFormat.hours(hours)) of project time", value: $hours, in: 0...8, step: 0.5)
            }
            .navigationTitle("Commitment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let day = DayKey(date, calendar: London.calendar)
                        let parts = London.calendar.dateComponents([.hour, .minute], from: date)
                        life.addCommitment(FixedCommitment(id: UUID().uuidString, day: day,
                                                           minute: hasTime ? (parts.hour ?? 0) * 60 + (parts.minute ?? 0) : nil,
                                                           title: title, kind: kind, hours: hours))
                        dismiss()
                    }
                    .disabled(title.isEmpty)
                }
            }
        }
    }
}
