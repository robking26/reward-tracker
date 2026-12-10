import SwiftUI

// MARK: - Today's workouts (merged from every source)

/// Everything recorded today, merged so a Watch workout and the same gym log count once.
/// During 75 Hard it shows which two count: 45 minutes or more each, not overlapping.
struct TodayWorkoutsCard: View {
    @Environment(LifeModel.self) private var life
    @State private var adding = false

    var body: some View {
        let day = life.today
        let list = life.workouts(on: day)
        let counted = Set(life.qualifyingWorkouts(on: day).map(\.id))
        let challenge = life.mode == .execute
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: "Today's workouts", symbol: "figure.mixed.cardio", tint: Palette.accent,
                       subtitle: subtitle(list: list, counted: counted.count, challenge: challenge)) {
                Button { adding = true } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                    .accessibilityLabel("Add a workout")
            }
            if list.isEmpty {
                Text("Nothing recorded yet. Workouts from your Apple Watch appear here, along with gym sessions, runs and swims you log.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
            ForEach(list) { entry in
                WorkoutEntryRow(entry: entry, counts: counted.contains(entry.id), challenge: challenge)
                    .contextMenu {
                        if entry.source == .manual, let id = UUID(uuidString: String(entry.id.dropFirst("manual-".count))) {
                            Button("Remove", systemImage: "trash", role: .destructive) { life.deleteWorkout(id) }
                        }
                    }
            }
            if challenge {
                Text("Two separate workouts of 45 minutes or more. One long workout counts once; overlapping ones count once.")
                    .font(.caption)
                    .foregroundStyle(Palette.textTertiary)
            }
        }
        .surface()
        .sheet(isPresented: $adding) {
            NavigationStack { ManualWorkoutSheet() }
                .presentationDetents([.medium, .large])
                .presentationBackground(Palette.background)
        }
    }

    private func subtitle(list: [WorkoutEntry], counted: Int, challenge: Bool) -> String {
        if challenge { return "\(min(counted, 2)) of 2 counted" }
        let minutes = Int(WorkoutMerge.activeMinutes(list).rounded())
        return list.isEmpty ? "None yet" : "\(minutes) min in \(list.count) \(list.count == 1 ? "workout" : "workouts")"
    }
}

private struct WorkoutEntryRow: View {
    let entry: WorkoutEntry
    let counts: Bool
    let challenge: Bool

    var body: some View {
        HStack(spacing: Spacing.s) {
            IconTile(symbol: entry.kind.symbol, tint: counts ? Palette.accent : Palette.textSecondary, size: 34, filled: counts && challenge)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)
                Text("\(entry.start.formatted(date: .omitted, time: .shortened))–\(entry.end.formatted(date: .omitted, time: .shortened)) · \(entry.source.title)")
                    .font(.caption)
                    .foregroundStyle(Palette.textTertiary)
            }
            Spacer(minLength: 0)
            Text("\(Int(entry.minutes.rounded())) min")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(counts && challenge ? Palette.accent : Palette.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(challenge ? (counts ? "Counts towards today" : "Doesn't count: under 45 minutes or overlapping") : "")
    }
}

struct ManualWorkoutSheet: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    @State private var kind: WorkoutKind = .walk
    @State private var start = Date.now.addingTimeInterval(-3_600)
    @State private var minutes = 45
    @State private var note = ""

    var body: some View {
        Form {
            Picker("Type", selection: $kind) {
                ForEach(WorkoutKind.allCases, id: \.self) { kind in
                    Label(kind.title, systemImage: kind.symbol).tag(kind)
                }
            }
            DatePicker("Started", selection: $start, in: ...Date.now)
            Stepper("\(minutes) minutes", value: $minutes, in: 5...240, step: 5)
            TextField("Note (optional)", text: $note)
            Section {
                Text("Use this for a workout your Watch didn't record. Anything that overlaps a recorded workout counts once.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("Add a workout")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    life.addWorkout(ManualWorkout(kind: kind, start: start, minutes: minutes, note: note))
                    dismiss()
                }
            }
        }
    }
}

// MARK: - Return-to-gym level

struct ReturnLevelCard: View {
    @Environment(TrainingModel.self) private var training

    var body: some View {
        let level = training.returnLevel
        let suggestion = training.levelSuggestion
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: level.title, symbol: "arrow.up.forward.circle", tint: Palette.frost, subtitle: "Back to the gym gradually") {
                Menu {
                    ForEach(ReturnLevel.allCases, id: \.self) { option in
                        Button {
                            training.setReturnLevel(option)
                        } label: {
                            if option == level { Label(option.title, systemImage: "checkmark") } else { Text(option.title) }
                        }
                    }
                } label: {
                    Text("Change").font(.subheadline.weight(.semibold))
                }
            }
            Text(level.detail)
                .font(.footnote)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(suggestion.message)
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
            if suggestion.ready, let next = level.next {
                Button("Move up to \(next.shortTitle)") { training.setReturnLevel(next) }
                    .buttonStyle(SecondaryButtonStyle(tint: Palette.frost))
            }
        }
        .surface()
    }
}

// MARK: - IT band

struct ITBandCard: View {
    @Environment(TrainingModel.self) private var training
    @State private var checkingIn = false

    var body: some View {
        let status = training.kneeStatus
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: "IT band", symbol: "waveform.path.ecg", tint: Palette.rehab, subtitle: lastCheckIn) {
                Chip(text: statusTitle(status), tint: tint(status), fill: tint(status).opacity(0.15))
            }
            if let concern = training.persistentConcern {
                NoticeBanner(symbol: "cross.case.fill", title: "Get it looked at", message: concern, tint: Palette.warning)
            }
            Text(advice(status))
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Check in") { checkingIn = true }
                .buttonStyle(SecondaryButtonStyle(tint: Palette.rehab))
            Text("This tracks how it feels. It isn't a diagnosis or medical clearance.")
                .font(.caption2)
                .foregroundStyle(Palette.textTertiary)
        }
        .surface()
        .sheet(isPresented: $checkingIn) {
            NavigationStack { ITBandCheckInView() }
                .presentationDetents([.large])
                .presentationBackground(Palette.background)
        }
    }

    private var lastCheckIn: String {
        guard let log = training.lastCheckIn else { return "No check-ins yet" }
        let level = Discomfort(score: log.pain).title
        return "Last: \(level.lowercased()), \(log.date.formatted(.relative(presentation: .named)))"
    }

    private func statusTitle(_ status: KneeStatus) -> String {
        switch status {
        case .settled: "Settled"
        case .irritable: "Irritated"
        case .flare: "Flared up"
        }
    }

    private func tint(_ status: KneeStatus) -> Color {
        switch status {
        case .settled: Palette.success
        case .irritable: Palette.warning
        case .flare: Palette.error
        }
    }

    private func advice(_ status: KneeStatus) -> String {
        switch status {
        case .settled: "Targets can step up when the rest of the week allows. Running is fine if it stays comfortable."
        case .irritable: "Targets hold where they are, leg work is lighter, and runs are swapped for low-impact sessions."
        case .flare: "Targets drop back a level. Upper body, swimming and gentle walking only, and see your physio if it doesn't settle."
        }
    }
}

struct ITBandCheckInView: View {
    @Environment(TrainingModel.self) private var training
    @Environment(\.dismiss) private var dismiss
    @State private var level: Discomfort = .none
    @State private var score = 0.0
    @State private var location = "Outside of the knee"
    @State private var swelling = false
    @State private var sharp = false
    @State private var worseAfter = false
    @State private var walking = false
    @State private var note = ""
    @State private var advice: String?

    private static let locations = ["Outside of the knee", "Outside of the thigh", "Hip", "Other"]

    var body: some View {
        Form {
            Section("How does it feel?") {
                Picker("Discomfort", selection: $level) {
                    ForEach(Discomfort.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: level) { _, new in
                    if Discomfort(score: Int(score)) != new { score = Double(new.typicalScore) }
                }
                VStack(alignment: .leading) {
                    Text("Pain score: \(Int(score)) / 10")
                        .font(.subheadline.monospacedDigit())
                    Slider(value: $score, in: 0...10, step: 1)
                        .onChange(of: score) { _, new in level = Discomfort(score: Int(new)) }
                        .accessibilityLabel("Pain score")
                        .accessibilityValue("\(Int(score)) out of 10")
                }
            }
            Section("Details") {
                Picker("Where", selection: $location) {
                    ForEach(Self.locations, id: \.self) { Text($0).tag($0) }
                }
                Toggle("Swelling", isOn: $swelling)
                Toggle("Sharp pain", isOn: $sharp)
                Toggle("Worse after activity", isOn: $worseAfter)
                Toggle("Normal walking is affected", isOn: $walking)
                TextField("Notes", text: $note, axis: .vertical)
            }
            if let advice {
                Section { Text(advice).font(.subheadline) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("IT band check-in")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(advice == nil ? "Cancel" : "Done") { dismiss() } }
            if advice == nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        advice = training.logSymptom(timing: .general, pain: Int(score), swelling: swelling, sharp: sharp,
                                                     note: note.isEmpty ? nil : note, location: location,
                                                     increasedAfterActivity: worseAfter, walkingAffected: walking)
                    }
                }
            }
        }
    }
}

// MARK: - Couch to 5K

struct CouchTo5KCard: View {
    @Environment(LifeModel.self) private var life
    @Environment(TrainingModel.self) private var training
    @State private var logging: RunSheetMode?

    var body: some View {
        let state = life.couchTo5K
        let readiness = CouchTo5KRules.readiness(state, knee: training.kneeStatus, today: life.today)
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: "Couch to 5K", symbol: "figure.run", tint: Palette.kitchen,
                       subtitle: "Week \(state.week) of \(CouchTo5K.weeks) · \(state.runsThisWeek.count) of 3 runs") {
                Menu {
                    Button("Repeat this week", systemImage: "arrow.counterclockwise") { life.repeatCouchTo5KWeek() }
                    if state.week > 1 {
                        Button("Go back a week", systemImage: "arrow.uturn.backward") { life.goBackCouchTo5KWeek() }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3)
                }
                .accessibilityLabel("Couch to 5K options")
            }
            content(readiness, state: state)
            Text("Recovery comes first. The plan never moves on just because a week has passed.")
                .font(.caption2)
                .foregroundStyle(Palette.textTertiary)
        }
        .surface()
        .sheet(item: $logging) { mode in
            NavigationStack { RunLogSheet(mode: mode) }
                .presentationDetents([.large])
                .presentationBackground(Palette.background)
        }
    }

    @ViewBuilder
    private func content(_ readiness: CouchTo5KRules.Readiness, state: CouchTo5KState) -> some View {
        switch readiness {
        case .ready(let run):
            runSummary(week: state.week, run: run)
            HStack(spacing: Spacing.s) {
                Button("Log run \(run)") { logging = .run(week: state.week, run: run) }
                    .buttonStyle(PrimaryButtonStyle(tint: Palette.kitchen))
                Button("Low-impact instead") { logging = .substitute(week: state.week, run: run) }
                    .buttonStyle(SecondaryButtonStyle())
            }
        case .restDay(let next):
            Text("Rest day between runs. Next run from \(next.shortTitle). A walk or swim is fine today.")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
        case .paused(let reason):
            NoticeBanner(symbol: "pause.circle.fill", title: "Running paused", message: reason, tint: Palette.warning)
            Button("Log a low-impact session") { logging = .substitute(week: state.week, run: state.nextRun) }
                .buttonStyle(SecondaryButtonStyle())
        case .weekComplete(let canAdvance, let reason):
            Text(reason)
                .font(.footnote)
                .foregroundStyle(Palette.textPrimary)
            HStack(spacing: Spacing.s) {
                if canAdvance {
                    Button("Start Week \(state.week + 1)") { life.advanceCouchTo5K() }
                        .buttonStyle(PrimaryButtonStyle(tint: Palette.kitchen))
                }
                Button("Repeat Week \(state.week)") { life.repeatCouchTo5KWeek() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        case .finished:
            Text("All nine weeks done. Keep running if it stays comfortable.")
                .font(.footnote)
                .foregroundStyle(Palette.textPrimary)
        }
    }

    private func runSummary(week: Int, run: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Week \(week), Run \(run)")
                .font(.headline)
                .foregroundStyle(Palette.textPrimary)
            Text("\(CouchTo5K.summary(week: week, run: run)) · about \(CouchTo5K.totalMinutes(week: week, run: run)) min with the 5-minute warm-up and cool-down walks")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

enum RunSheetMode: Identifiable, Hashable {
    case run(week: Int, run: Int)
    case substitute(week: Int, run: Int)

    var id: String {
        switch self {
        case .run(let week, let run): "run-\(week)-\(run)"
        case .substitute(let week, let run): "sub-\(week)-\(run)"
        }
    }
}

struct RunLogSheet: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    let mode: RunSheetMode
    @State private var finished = true
    @State private var minutes = 0
    @State private var before: Discomfort = .none
    @State private var after: Discomfort = .none
    @State private var substitute: WorkoutKind = .swim
    @State private var note = ""

    private var week: Int {
        switch mode { case .run(let week, _), .substitute(let week, _): week }
    }
    private var run: Int {
        switch mode { case .run(_, let run), .substitute(_, let run): run }
    }
    private var isSubstitute: Bool {
        if case .substitute = mode { return true }
        return false
    }

    var body: some View {
        Form {
            if isSubstitute {
                Picker("Instead", selection: $substitute) {
                    ForEach([WorkoutKind.swim, .cycle, .walk, .other], id: \.self) { Text($0.title).tag($0) }
                }
            } else {
                Toggle("Finished the whole run", isOn: $finished)
            }
            Stepper("\(minutes) minutes", value: $minutes, in: 0...120, step: 1)
            Section("IT band") {
                Picker("Before", selection: $before) {
                    ForEach(Discomfort.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("After", selection: $after) {
                    ForEach(Discomfort.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            TextField("Notes", text: $note, axis: .vertical)
            if after >= .moderate {
                Section {
                    Text("Stop running for now and rest it. If it doesn't settle, get it assessed. Don't run through pain to keep a streak.")
                        .font(.footnote)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle(isSubstitute ? "Low-impact session" : "Week \(week), Run \(run)")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if minutes == 0 { minutes = isSubstitute ? 30 : CouchTo5K.totalMinutes(week: week, run: run) } }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    let outcome: RunOutcome = isSubstitute ? .substituted : (finished ? .completed : .partial)
                    life.logRun(RunLogEntry(date: .now, week: week, run: run, outcome: outcome, before: before, after: after,
                                            minutes: minutes, substitute: isSubstitute ? substitute : nil,
                                            note: note.isEmpty ? nil : note))
                    dismiss()
                }
            }
        }
    }
}

// MARK: - Rehabilitation

struct RehabCard: View {
    @Environment(LifeModel.self) private var life
    @State private var editing: RehabExercise?

    var body: some View {
        let exercises = life.rehabExercises
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: "Rehab", symbol: "figure.cooldown", tint: Palette.rehab,
                       subtitle: exercises.isEmpty ? "From your physio" : "\(life.rehabDueToday.count) to do today") {
                Button { editing = RehabExercise(name: "") } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                    .accessibilityLabel("Add a rehab exercise")
            }
            if exercises.isEmpty {
                Text("Add the exercises your physio gives you after your assessment. Nothing here is prescribed by the app.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(exercises) { exercise in
                RehabRow(exercise: exercise) { editing = exercise }
            }
        }
        .surface()
        .sheet(item: $editing) { exercise in
            NavigationStack { RehabEditorSheet(exercise: exercise) }
                .presentationDetents([.large])
                .presentationBackground(Palette.background)
        }
    }
}

private struct RehabRow: View {
    @Environment(LifeModel.self) private var life
    let exercise: RehabExercise
    let edit: () -> Void

    var body: some View {
        let due = RehabRules.isDue(exercise, on: life.today, life.state.train.rehabDone)
        let done = life.rehabDoneToday(exercise)
        HStack(spacing: Spacing.s) {
            Button { life.toggleRehab(exercise) } label: {
                Image(systemName: due ? "circle" : "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(due ? Palette.border : Palette.accent)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(due ? "Mark \(exercise.name) done" : "\(exercise.name) done")
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.textPrimary)
                    Text(exercise.dosage + (done > 1 ? " · done \(done)× today" : ""))
                        .font(.caption)
                        .foregroundStyle(Palette.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

struct RehabEditorSheet: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    @State var exercise: RehabExercise
    @State private var setsText = ""
    @State private var repsText = ""
    @State private var holdText = ""
    @State private var media = ""
    @State private var loaded = false

    private static let frequencies = [1, 2, 3, 4, 5, 7, 14]

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $exercise.name)
                TextField("Instructions", text: $exercise.instructions, axis: .vertical)
            }
            Section("Dose") {
                TextField("Sets", text: $setsText).keyboardType(.numberPad)
                TextField("Reps", text: $repsText).keyboardType(.numberPad)
                TextField("Hold (seconds)", text: $holdText).keyboardType(.numberPad)
                Picker("How often", selection: $exercise.timesPerWeek) {
                    ForEach(Self.frequencies, id: \.self) { Text(RehabRules.frequencyText($0)).tag($0) }
                }
            }
            Section("Extras") {
                TextField("Video or photo link (optional)", text: $media)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                if let url = URL(string: media), url.scheme?.hasPrefix("http") == true {
                    Link("Open demonstration", destination: url)
                }
                TextField("Notes", text: $exercise.notes, axis: .vertical)
            }
            if life.rehabExercises.contains(where: { $0.id == exercise.id }) {
                Section {
                    Button("Remove exercise", role: .destructive) {
                        life.archiveRehab(exercise)
                        dismiss()
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle(exercise.name.isEmpty ? "New exercise" : exercise.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            setsText = exercise.sets.map(String.init) ?? ""
            repsText = exercise.reps.map(String.init) ?? ""
            holdText = exercise.holdSeconds.map(String.init) ?? ""
            media = exercise.mediaURL ?? ""
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var saved = exercise
                    saved.name = saved.name.trimmingCharacters(in: .whitespaces)
                    saved.sets = Int(setsText)
                    saved.reps = Int(repsText)
                    saved.holdSeconds = Int(holdText)
                    saved.mediaURL = media.isEmpty ? nil : media
                    life.saveRehab(saved)
                    dismiss()
                }
                .disabled(exercise.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

// MARK: - Swimming

struct SwimLogCard: View {
    @Environment(LifeModel.self) private var life
    @State private var logging = false

    var body: some View {
        let swims = life.swimLog
        let next = SwimPlan.next(swims.map { SwimRecord(date: $0.date, minutes: $0.minutes, metres: $0.metres) })
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: "Swim", symbol: "figure.pool.swim", tint: Palette.frost, subtitle: "Next: about \(next.minutes) min") {
                Button { logging = true } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                    .accessibilityLabel("Log a swim")
            }
            Text(next.note)
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
            ForEach(swims.prefix(3)) { swim in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(swim.metres) m in \(swim.minutes) min")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.textPrimary)
                        Text(detail(swim))
                            .font(.caption)
                            .foregroundStyle(Palette.textTertiary)
                    }
                    Spacer()
                }
                .contextMenu {
                    Button("Remove", systemImage: "trash", role: .destructive) { life.deleteSwim(swim.id) }
                }
            }
            Text("Swims your Watch records come in from Apple Health. Log one here if it didn't, so rests and effort are kept too.")
                .font(.caption2)
                .foregroundStyle(Palette.textTertiary)
        }
        .surface()
        .sheet(isPresented: $logging) {
            NavigationStack { SwimLogSheet() }
                .presentationDetents([.large])
                .presentationBackground(Palette.background)
        }
    }

    private func detail(_ swim: SwimLogEntry) -> String {
        var parts = [swim.date.formatted(date: .abbreviated, time: .omitted), "\(swim.lengths) × \(swim.poolLength) m",
                     "effort \(swim.effort)/10"]
        if swim.restCount > 0 { parts.append("\(swim.restCount) rests") }
        if swim.pullBuoy { parts.append("pull buoy") }
        return parts.joined(separator: " · ")
    }
}

struct SwimLogSheet: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    @State private var finished = Date.now
    @State private var minutes = 30
    @State private var poolLength = 25
    @State private var lengths = 20
    @State private var rests = 0
    @State private var pullBuoy = false
    @State private var effort = 5.0
    @State private var note = ""

    var body: some View {
        Form {
            DatePicker("Finished", selection: $finished, in: ...Date.now)
            Stepper("\(minutes) minutes in the pool", value: $minutes, in: 5...120, step: 5)
            Picker("Pool length", selection: $poolLength) {
                ForEach([20, 25, 33, 50], id: \.self) { Text("\($0) m").tag($0) }
            }
            Stepper("\(lengths) lengths · \(lengths * poolLength) m", value: $lengths, in: 0...200)
            Stepper("\(rests) rests", value: $rests, in: 0...50)
            Toggle("Pull buoy", isOn: $pullBuoy)
            VStack(alignment: .leading) {
                Text("Effort: \(Int(effort)) / 10").font(.subheadline.monospacedDigit())
                Slider(value: $effort, in: 1...10, step: 1)
                    .accessibilityLabel("Effort")
                    .accessibilityValue("\(Int(effort)) out of 10")
            }
            TextField("Notes", text: $note, axis: .vertical)
            Section {
                Text("Rests are fine. Elapsed time counts as the workout, so stopping at the wall doesn't break it.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("Log a swim")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    life.logSwim(SwimLogEntry(date: finished, minutes: minutes, poolLength: poolLength, lengths: lengths,
                                              restCount: rests, pullBuoy: pullBuoy, effort: Int(effort), note: note))
                    dismiss()
                }
            }
        }
    }
}
