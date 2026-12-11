import Foundation
import Observation
import SwiftData
import WidgetKit

/// The single source of truth for the transformation: habits, rings, points, the Life Reset projects and the day's plan.
/// Planning and scoring are pure (Domain/Transformation); this class stores what you do and keeps the plan current.
@Observable
@MainActor
final class LifeModel {
    let now: () -> Date
    private let context: ModelContext
    /// False for the debug date preview, which must never touch real records or the widget.
    let isLive: Bool

    /// Apple Health's numbers for a day (steps, exercise), or nil when Health has nothing for it yet.
    @ObservationIgnored var healthMetrics: (DayKey) -> DailyMetrics? = { _ in nil }
    @ObservationIgnored var kneeStatus: () -> KneeStatus = { .settled }
    @ObservationIgnored var journaled: (DayKey) -> Bool = { _ in false }
    /// Finished gym sessions on a day, from the training log.
    @ObservationIgnored var gymWorkouts: (DayKey) -> [WorkoutEntry] = { _ in [] }
    /// Workouts read from Apple Health, by day.
    private(set) var healthWorkouts: [String: [WorkoutEntry]] = [:]
    /// Days with a finished gym session, for achievements.
    @ObservationIgnored var gymDays: () -> Set<DayKey> = { [] }
    /// Schedules the day's reminders. Nil in tests and the date preview.
    @ObservationIgnored var reminders: ReminderScheduling?
    /// Weight and body fat from Apple Health (smart scales), oldest first.
    private(set) var healthBody: [BodyEntry] = []

    private(set) var state = LifeState()
    private(set) var forecasts: [ProjectForecast] = []
    private(set) var photoDays: Set<String> = []
    /// The last thing you did, for the undo bar.
    private(set) var lastAction: LastAction?
    private var logs: [HabitLogRecord] = []
    private var snapshots: [String: DaySnapshotRecord] = [:]
    private var stateRecord: LifeStateRecord?
    private var started = false
    @ObservationIgnored private var habitCache: [String: [HabitOccurrence]] = [:]

    struct LastAction: Identifiable, Equatable {
        enum Kind: Equatable {
            case habit(recordIDs: [UUID], removed: [RemovedLog])
            case task(id: String, previous: TaskState?)
            case laundry(previous: LaundryState)
        }
        struct RemovedLog: Equatable { var habitID: String; var amount: Double; var createdAt: Date }
        let id = UUID()
        var message: String
        var kind: Kind
    }

    init(container: ModelContainer, now: @escaping () -> Date = { .now }, isLive: Bool = true) {
        self.context = ModelContext(container)
        self.now = now
        self.isLive = isLive
        loadRecords()
    }

    /// Call once the Health, knee and journal closures are wired: creates today's snapshot and plan.
    func start() {
        started = true
        ensureSnapshots()
        recalculate()
    }

    // MARK: Basics

    var today: DayKey { DayKey(now(), calendar: London.calendar) }
    var timeline: Timeline { Timeline(challengeStart: state.challengeStart) }
    var mode: TransformationMode { timeline.mode(on: today) }
    var phase: TransformationPhase { timeline.phase(on: today) }
    var part: DayPart { DayPart.current(at: now()) }

    func schedule(for day: DayKey) -> DaySchedule {
        ScheduleRules.schedule(on: day, commitments: state.commitments, override: state.overrides[day.description],
                               officeWeekdays: state.officeWeekdays)
    }

    var todaySchedule: DaySchedule { schedule(for: today) }

    // MARK: Loading and saving

    private func loadRecords() {
        let records = (try? context.fetch(FetchDescriptor<LifeStateRecord>())) ?? []
        stateRecord = records.first { $0.key == "main" }
        if let data = stateRecord?.data, let decoded = try? JSONDecoder().decode(LifeState.self, from: data) {
            state = decoded
        }
        let cutoff = Timeline.prepStart.plus(-7).description
        logs = (try? context.fetch(FetchDescriptor<HabitLogRecord>(predicate: #Predicate { $0.day >= cutoff }))) ?? []
        let snaps = (try? context.fetch(FetchDescriptor<DaySnapshotRecord>())) ?? []
        snapshots = Dictionary(snaps.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        habitCache = [:]
        refreshPhotos()
    }

    /// Called when the app comes to the front, so a new day gets its plan and late Health data is reflected.
    func refresh() {
        guard started else { return start() }
        reloadLogs()
        ensureSnapshots()
        recalculate()
    }

    /// Picks up anything the widget logged into the shared store while the app was in the background.
    private func reloadLogs() {
        let cutoff = Timeline.prepStart.plus(-7).description
        let fresh = (try? context.fetch(FetchDescriptor<HabitLogRecord>(predicate: #Predicate { $0.day >= cutoff }))) ?? []
        guard fresh.count != logs.count || Set(fresh.map(\.id)) != Set(logs.map(\.id)) else { return }
        logs = fresh
        habitCache = [:]
    }

    private func saveState() {
        guard let data = try? JSONEncoder().encode(state) else { return }
        if let stateRecord {
            stateRecord.data = data
            stateRecord.updatedAt = now()
        } else {
            let record = LifeStateRecord(data: data, updatedAt: now())
            context.insert(record)
            stateRecord = record
        }
        try? context.save()
    }

    func refreshPhotos() {
        guard isLive else { return }
        photoDays = Set(ProgressPhotoStore.all().map { String($0.lastPathComponent.prefix(10)) })
    }

    // MARK: Snapshots (the day's targets, fixed when the day begins)

    /// Creates snapshots for any days since the last one, so days the app wasn't opened are still recorded.
    private func ensureSnapshots() {
        let today = self.today
        let lastKnown = snapshots.keys.compactMap(DayKey.init(string:)).filter { $0 <= today }.max()
        // Nothing is recorded before the plan starts.
        let start = max(lastKnown.map { $0.plus(1) } ?? today, today.plus(-30), Timeline.prepStart)
        for day in start.through(today) where snapshots[day.description] == nil {
            createSnapshot(for: day)
        }
        if snapshots[today.description]?.plan == nil { storePlan(freshPlan(for: today), for: today) }
        try? context.save()
    }

    private func createSnapshot(for day: DayKey) {
        let schedule = schedule(for: day)
        let level = level(for: day)
        let habits = HabitCatalogue.occurrences(on: day, schedule: schedule, level: level, timeline: timeline,
                                                settings: state.habitSettings)
        let record = DaySnapshotRecord(day: day, levelIndex: level.index, dayType: schedule.type,
                                       habits: (try? JSONEncoder().encode(habits)) ?? Data(), createdAt: now())
        context.insert(record)
        snapshots[day.description] = record
    }

    /// The movement level for a day: the calendar's level, held back when last week wasn't consistent or the IT band isn't settled.
    private func level(for day: DayKey) -> ActivityLevel {
        let calendar = timeline.calendarLevel(on: day)
        // The challenge and maintenance rules apply as written; a health interruption is recorded separately.
        if calendar.index >= 6 { return calendar }
        let previous = snapshots[day.plus(-1).description]?.levelIndex
        let lastWeek = (1...7).compactMap { offset -> Double? in
            let past = day.plus(-offset)
            guard snapshots[past.description] != nil else { return nil }
            let rings = Scoring.rings(habits(on: past), progress(on: past))
            let values = [rings[.move], rings[.train]].compactMap { $0 }
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        let completion = lastWeek.count >= 4 ? lastWeek.reduce(0, +) / Double(lastWeek.count) : nil
        let decision = ReadinessGate.decide(calendarIndex: calendar.index, previousIndex: previous, lastWeekCompletion: completion,
                                            knee: kneeStatus(), paused: state.progressionPaused)
        return timeline.levels.first { $0.index == decision.index } ?? calendar
    }

    /// Why today's level is lower than the calendar's, if it is.
    var levelHoldReason: String? {
        let calendar = timeline.calendarLevel(on: today)
        guard let used = snapshots[today.description]?.levelIndex, used < calendar.index else { return nil }
        if state.progressionPaused { return "Progression is paused. Staying at this level." }
        if kneeStatus() == .flare { return "Your IT band flared up, so the targets drop back a level until it settles." }
        if kneeStatus() != .settled { return "Your IT band isn't settled, so the targets stay where they are." }
        return "Last week wasn't consistent enough to step up yet. Same targets for now."
    }

    var todayLevel: ActivityLevel {
        let index = snapshots[today.description]?.levelIndex
        return timeline.levels.first { $0.index == index } ?? timeline.calendarLevel(on: today)
    }

    func habits(on day: DayKey) -> [HabitOccurrence] {
        if let cached = habitCache[day.description] { return cached }
        guard let data = snapshots[day.description]?.habits,
              let habits = try? JSONDecoder().decode([HabitOccurrence].self, from: data) else {
            return HabitCatalogue.occurrences(on: day, schedule: schedule(for: day), level: timeline.calendarLevel(on: day),
                                              timeline: timeline, settings: state.habitSettings)
        }
        habitCache[day.description] = habits
        return habits
    }

    /// False until the plan's first day (Friday 11 December): Today shows tomorrow's list as a preview.
    var hasStarted: Bool { today >= Timeline.prepStart }

    var todayHabits: [HabitOccurrence] { hasStarted ? habits(on: today) : [] }

    // MARK: Progress

    func progress(on day: DayKey) -> [String: HabitProgress] {
        let key = day.description
        var sums: [String: Double] = [:]
        for log in logs where log.day == key { sums[log.habitID, default: 0] += log.amount }
        let metrics = healthMetrics(day)
        var result: [String: HabitProgress] = [:]
        for (id, value) in sums { result[id] = HabitProgress(value: value) }
        // Health and anything typed in are never added together: the larger one counts.
        let manualSteps = sums["steps"] ?? 0
        result["steps"] = HabitProgress(value: max(Double(metrics?.steps ?? 0), manualSteps), hasData: metrics != nil || manualSteps > 0)
        let manualMinutes = sums["exercise"] ?? 0
        let sessions = workouts(on: day)
        if habits(on: day).first(where: { $0.id == "exercise" })?.kind == .workouts {
            result["exercise"] = HabitProgress(value: Double(WorkoutMerge.qualifying(sessions).count))
        } else {
            let logged = WorkoutMerge.activeMinutes(sessions)
            result["exercise"] = HabitProgress(value: max(Double(metrics?.exerciseSeconds ?? 0) / 60, manualMinutes, logged),
                                               hasData: metrics != nil || manualMinutes > 0 || logged > 0)
        }
        if photoDays.contains(key) { result["photo"] = HabitProgress(value: max(1, sums["photo"] ?? 0)) }
        if journaled(day) { result["journal"] = HabitProgress(value: max(1, sums["journal"] ?? 0)) }
        if BodyStats.hasCheckIn(bodyEntries, on: day) { result["weigh-in"] = HabitProgress(value: max(1, sums["weigh-in"] ?? 0)) }
        return result
    }

    var todayProgress: [String: HabitProgress] { progress(on: today) }

    func manualAmount(_ habitID: String, on day: DayKey) -> Double {
        logs.filter { $0.habitID == habitID && $0.day == day.description }.reduce(0) { $0 + $1.amount }
    }

    var rings: [Ring: Double] { Scoring.rings(todayHabits, todayProgress) }
    var points: Scoring.Points { Scoring.points(todayHabits, todayProgress) }
    var completion: Double { Scoring.completion(todayHabits, todayProgress) }

    func points(on day: DayKey) -> Scoring.Points { Scoring.points(habits(on: day), progress(on: day)) }

    /// Points for each day of the week containing `day`, Monday first, up to today.
    func weekPoints(containing day: DayKey) -> [(day: DayKey, points: Double)] {
        let start = day.weekStart
        return (0..<7).map { start.plus($0) }.filter { $0 <= today && snapshots[$0.description] != nil }
            .map { ($0, points(on: $0).total) }
    }

    var weekTotal: Int { Int(weekPoints(containing: today).reduce(0) { $0 + $1.points }.rounded(.down)) }
    var lastWeekTotal: Int? {
        let days = weekPoints(containing: today.weekStart.plus(-1))
        return days.isEmpty ? nil : Int(days.reduce(0) { $0 + $1.points }.rounded(.down))
    }

    /// Weekly totals, most recent first.
    var weeklyHistory: [(week: DayKey, total: Int, days: Int)] {
        let days = snapshots.keys.compactMap(DayKey.init(string:)).filter { $0 <= today }
        let weeks = Set(days.map(\.weekStart)).sorted(by: >)
        return weeks.map { week in
            let list = weekPoints(containing: week)
            return (week, Int(list.reduce(0) { $0 + $1.points }.rounded(.down)), list.count)
        }
    }

    var bestWeek: Int? { weeklyHistory.filter { $0.days == 7 }.map(\.total).max() }

    // MARK: Habit actions (one tap, undoable, idempotent)

    func isDone(_ habit: HabitOccurrence) -> Bool { Scoring.isDone(habit, todayProgress[habit.id]) }

    /// Ticks a habit, or unticks it if it's already done. Tapping twice never double-counts.
    func toggle(_ habit: HabitOccurrence, source: String = "app") {
        let day = today
        let existing = logs.filter { $0.habitID == habit.id && $0.day == day.description }
        if isDone(habit) && !existing.isEmpty {
            let removed = existing.map { LastAction.RemovedLog(habitID: $0.habitID, amount: $0.amount, createdAt: $0.createdAt) }
            for record in existing { context.delete(record) }
            logs.removeAll { record in existing.contains { $0 === record } }
            lastAction = LastAction(message: "\(habit.title) unticked", kind: .habit(recordIDs: [], removed: removed))
        } else {
            let amount = max(0, habit.target - (todayProgress[habit.id]?.value ?? 0))
            guard amount > 0 else { return }
            let record = HabitLogRecord(habitID: habit.id, day: day, amount: habit.kind == .check || habit.kind == .photo ? 1 : amount,
                                        createdAt: now(), source: source)
            context.insert(record)
            logs.append(record)
            lastAction = LastAction(message: "\(habit.title) done", kind: .habit(recordIDs: [record.id], removed: []))
        }
        habitsChanged()
    }

    /// Adds an amount (water, pages, minutes). Going over the target is recorded but earns nothing extra.
    func add(_ amount: Double, to habit: HabitOccurrence, source: String = "app") {
        guard amount > 0 else { return }
        let record = HabitLogRecord(habitID: habit.id, day: today, amount: amount, createdAt: now(), source: source)
        context.insert(record)
        logs.append(record)
        let unit = habit.unit == "ml" ? "ml" : habit.unit
        lastAction = LastAction(message: "+\(Int(amount)) \(unit) \(habit.title.lowercased())", kind: .habit(recordIDs: [record.id], removed: []))
        habitsChanged()
    }

    func undo() {
        guard let action = lastAction else { return }
        lastAction = nil
        switch action.kind {
        case .habit(let ids, let removed):
            for record in logs where ids.contains(record.id) { context.delete(record) }
            logs.removeAll { ids.contains($0.id) }
            for item in removed {
                let record = HabitLogRecord(habitID: item.habitID, day: today, amount: item.amount, createdAt: item.createdAt)
                context.insert(record)
                logs.append(record)
            }
            habitsChanged()
        case .task(let id, let previous):
            state.tasks[id] = previous
            projectsChanged()
        case .laundry(let previous):
            state.laundry = previous
            projectsChanged()
        }
    }

    func clearUndo() { lastAction = nil }

    /// Called after a progress photo is saved.
    func photoTaken() {
        refreshPhotos()
        habitsChanged()
    }

    private func habitsChanged() {
        try? context.save()
        updateAchievements()
        publishWidget()
        scheduleReminders()
    }

    /// Called after a journal entry is saved, edited or deleted: the journal habit and widget follow it.
    func journalChanged() { habitsChanged() }

    // MARK: The day's plan

    private func input(mandatoryOnTrack: Bool? = nil) -> LifePlanner.Input {
        LifePlanner.Input(states: state.tasks, laundry: state.laundry, schedule: { [state] day in
            ScheduleRules.schedule(on: day, commitments: state.commitments, override: state.overrides[day.description],
                                   officeWeekdays: state.officeWeekdays)
        }, mandatoryOnTrack: mandatoryOnTrack ?? self.mandatoryOnTrack)
    }

    /// True when every mandatory project is on track or done (the only time stretch work appears).
    var mandatoryOnTrack: Bool {
        forecasts.filter { ProjectCatalogue.project($0.project).mandatory }
            .allSatisfy { $0.status == .onTrack || $0.status == .done || $0.status == .waiting }
    }

    private func freshPlan(for day: DayKey) -> DayPlan {
        LifePlanner.plan(for: schedule(for: day), input: input())
    }

    private func storePlan(_ plan: DayPlan, for day: DayKey) {
        guard let record = snapshots[day.description] else { return }
        record.plan = try? JSONEncoder().encode(plan)
    }

    var habitSettingsForDisplay: HabitCatalogue.Settings { state.habitSettings }

    /// The plan for any day: today's kept plan, or a fresh one for another day (used for tomorrow's preview).
    /// Today's plan; a past day's saved plan where there is one; otherwise what the planner would pick for that day now.
    func plan(for day: DayKey) -> DayPlan {
        if day == today { return todayPlan }
        if day < today, let data = snapshots[day.description]?.plan,
           let plan = try? JSONDecoder().decode(DayPlan.self, from: data) { return plan }
        return freshPlan(for: day)
    }

    var todayPlan: DayPlan {
        guard hasStarted else { return DayPlan(day: today, items: [], laundry: false, dryOptions: []) }
        if let data = snapshots[today.description]?.plan, let plan = try? JSONDecoder().decode(DayPlan.self, from: data) { return plan }
        return freshPlan(for: today)
    }

    func plannedTasks() -> [(item: PlannedItem, task: ProjectTask)] {
        todayPlan.items.compactMap { item in ProjectCatalogue.task(item.taskID).map { (item, $0) } }
    }

    var nextUp: LifePlanner.NextUp {
        LifePlanner.nextUp(part: part, habits: todayHabits, progress: todayProgress, plan: todayPlan, states: state.tasks)
    }

    private func recalculate() {
        forecasts = LifePlanner.forecasts(today: max(today, Timeline.prepStart), input: input(mandatoryOnTrack: false))
        updateAchievements()
        publishWidget()
        scheduleReminders()
    }

    private func projectsChanged() {
        saveState()
        let replanned = LifePlanner.replan(todayPlan, schedule: todaySchedule, input: input())
        storePlan(replanned, for: today)
        try? context.save()
        recalculate()
    }

    // MARK: Task actions

    func taskState(_ id: String) -> TaskState { state.tasks[id] ?? TaskState() }

    private func updateTask(_ id: String, message: String, _ change: (inout TaskState) -> Void) {
        let previous = state.tasks[id]
        var st = previous ?? TaskState()
        change(&st)
        state.tasks[id] = st
        lastAction = LastAction(message: message, kind: .task(id: id, previous: previous))
        projectsChanged()
    }

    func complete(_ task: ProjectTask) {
        updateTask(task.id, message: "\(task.title): done") {
            $0.status = .done
            $0.completedOn = today
            $0.hoursDone = task.hours
            $0.deferredTo = nil
            if LifePlanner.isDelegated(task, $0) { $0.stage = max($0.stage, .completed) }
        }
    }

    /// Records a session on a big job without finishing it.
    func workedOn(_ task: ProjectTask, hours: Double) {
        updateTask(task.id, message: "\(task.title): \(PlanFormat.hours(hours)) logged") {
            $0.hoursDone = min(task.hours, $0.hoursDone + hours)
            if $0.hoursDone >= task.hours { $0.status = .done; $0.completedOn = today }
        }
    }

    func postpone(_ task: ProjectTask, to day: DayKey) {
        updateTask(task.id, message: "\(task.title) moved to \(day.shortTitle)") {
            $0.deferredTo = day
            $0.deferrals += 1
        }
    }

    /// Keeps it on today's list, at the end.
    func laterToday(_ task: ProjectTask) {
        var plan = todayPlan
        guard let index = plan.items.firstIndex(where: { $0.taskID == task.id }) else { return }
        let item = plan.items.remove(at: index)
        plan.items.append(item)
        storePlan(plan, for: today)
        try? context.save()
    }

    func block(_ task: ProjectTask, reason: String) {
        updateTask(task.id, message: "\(task.title) marked blocked") {
            $0.status = .blocked
            $0.blockedReason = reason.isEmpty ? nil : reason
        }
    }

    func reopen(_ task: ProjectTask) {
        updateTask(task.id, message: "\(task.title) reopened") {
            $0.status = .todo
            $0.blockedReason = nil
            $0.completedOn = nil
            if $0.hoursDone >= task.hours { $0.hoursDone = 0 }
        }
    }

    func skip(_ task: ProjectTask) {
        guard !ProjectCatalogue.project(task.project).mandatory else { return }
        updateTask(task.id, message: "\(task.title) skipped") { $0.status = .skipped }
    }

    func setDelegated(_ task: ProjectTask, _ delegated: Bool) {
        updateTask(task.id, message: delegated ? "\(task.title): getting help" : "\(task.title): doing it yourself") {
            $0.delegated = delegated
        }
    }

    func setStage(_ task: ProjectTask, _ stage: ContractorStage) {
        updateTask(task.id, message: "\(task.title): \(stage.title.lowercased())") {
            $0.stage = stage
            if stage >= .completed && $0.status != .done { $0.status = .done; $0.completedOn = today }
        }
    }

    func setExpected(_ task: ProjectTask, _ day: DayKey?) {
        updateTask(task.id, message: day.map { "\(task.title): expected \($0.shortTitle)" } ?? "\(task.title): date cleared") {
            $0.expectedOn = day
        }
    }

    func setNote(_ task: ProjectTask, _ note: String) {
        var st = taskState(task.id)
        st.note = note.isEmpty ? nil : note
        state.tasks[task.id] = st
        saveState()
    }

    // MARK: Laundry

    func advanceLaundry() {
        let previous = state.laundry
        state.laundry.advance(on: today)
        let message = state.laundry.loadsDone > previous.loadsDone
            ? "Load \(state.laundry.loadsDone) put away" : "Laundry: \((state.laundry.stage ?? .wash).title.lowercased())"
        lastAction = LastAction(message: message, kind: .laundry(previous: previous))
        projectsChanged()
    }

    // MARK: Schedule

    func override(for day: DayKey) -> DayOverride { state.overrides[day.description] ?? DayOverride() }

    func setDayType(_ type: DayType?, on day: DayKey) {
        var override = override(for: day)
        override.type = type
        state.overrides[day.description] = override
        scheduleChanged(day)
    }

    func setDry(_ dry: Bool, on day: DayKey) {
        var override = override(for: day)
        override.dry = dry
        state.overrides[day.description] = override
        scheduleChanged(day)
    }

    func setBeckyFree(_ free: Bool, on day: DayKey) {
        var override = override(for: day)
        override.beckyFree = free
        state.overrides[day.description] = override
        scheduleChanged(day)
    }

    func setOfficeWeekdays(_ days: Set<Int>) {
        state.officeWeekdays = days
        scheduleChanged(today)
    }

    func addCommitment(_ commitment: FixedCommitment) {
        state.commitments.append(commitment)
        scheduleChanged(commitment.day)
    }

    func removeCommitment(_ commitment: FixedCommitment) {
        state.commitments.removeAll { $0.id == commitment.id }
        scheduleChanged(commitment.day)
    }

    private func scheduleChanged(_ day: DayKey) {
        // Today's habits follow its new type (recovery, away…); past days keep their snapshot.
        if day == today, let record = snapshots[today.description] {
            let habits = HabitCatalogue.occurrences(on: today, schedule: todaySchedule, level: todayLevel, timeline: timeline,
                                                    settings: state.habitSettings)
            record.habits = (try? JSONEncoder().encode(habits)) ?? record.habits
            habitCache[today.description] = nil
            record.dayType = todaySchedule.type.rawValue
        }
        projectsChanged()
    }

    // MARK: Settings

    func setWaterTargets(prep: Int, challenge: Int) {
        state.habitSettings.prepWaterMl = prep
        state.habitSettings.challengeWaterMl = challenge
        refreshTodayHabits()
    }

    func setWaterSuspended(_ suspended: Bool) {
        state.habitSettings.waterSuspended = suspended
        refreshTodayHabits()
    }

    func setProgressionPaused(_ paused: Bool) {
        state.progressionPaused = paused
        saveState()
    }

    /// Moves Day 1 before the challenge has begun. Once it's under way, use restart instead.
    func setChallengeStart(_ day: DayKey) {
        state.challengeStart = day
        if let index = state.challenge.attempts.indices.last, state.challenge.attempts[index].ending == nil,
           today < state.challenge.attempts[index].start {
            state.challenge.attempts[index].start = day
        }
        refreshTodayHabits()
    }

    func setMaintenanceTargets(_ targets: MaintenanceTargets) {
        state.habitSettings.maintenance = targets
        refreshTodayHabits()
    }

    /// Settings changes apply from today; earlier days keep the targets they had.
    private func refreshTodayHabits() {
        saveState()
        scheduleChanged(today)
    }

    // MARK: Train

    /// Every workout on a day from Apple Health, the gym log, runs, swims and anything added by hand, with duplicates merged.
    func workouts(on day: DayKey) -> [WorkoutEntry] {
        WorkoutMerge.merge((healthWorkouts[day.description] ?? []) + gymWorkouts(day) + state.train.workouts(on: day))
    }

    func qualifyingWorkouts(on day: DayKey) -> [WorkoutEntry] { WorkoutMerge.qualifying(workouts(on: day)) }

    /// Replaces Apple Health's workouts for the days read.
    func setHealthWorkouts(_ list: [WorkoutEntry], from start: DayKey, through end: DayKey) {
        var updated = healthWorkouts
        for day in start.through(end) { updated[day.description] = [] }
        for entry in list { updated[DayKey(entry.start, calendar: London.calendar).description, default: []].append(entry) }
        guard updated != healthWorkouts else { return }
        healthWorkouts = updated
        if started { publishWidget() }
    }

    /// A gym session finished or was removed.
    func trainingChanged() {
        if started { publishWidget() }
    }

    private func updateTrain(_ change: (inout TrainLog) -> Void) {
        change(&state.train)
        saveState()
        if started { publishWidget() }
    }

    var couchTo5K: CouchTo5KState { state.train.couchTo5K }

    func logRun(_ entry: RunLogEntry) { updateTrain { $0.couchTo5K.log.append(entry) } }
    func advanceCouchTo5K() { updateTrain { CouchTo5KRules.advance(&$0.couchTo5K, now: now()) } }
    func repeatCouchTo5KWeek() { updateTrain { CouchTo5KRules.repeatWeek(&$0.couchTo5K, now: now()) } }
    func goBackCouchTo5KWeek() { updateTrain { CouchTo5KRules.goBack(&$0.couchTo5K, now: now()) } }
    func deleteRun(_ id: UUID) { updateTrain { $0.couchTo5K.log.removeAll { $0.id == id } } }

    var rehabExercises: [RehabExercise] { state.train.rehab.filter { !$0.archived } }
    var rehabDueToday: [RehabExercise] { RehabRules.due(state.train.rehab, on: today, state.train.rehabDone) }
    func rehabDoneToday(_ exercise: RehabExercise) -> Int { RehabRules.doneCount(exercise, on: today, state.train.rehabDone) }

    func saveRehab(_ exercise: RehabExercise) {
        updateTrain { log in
            if let index = log.rehab.firstIndex(where: { $0.id == exercise.id }) { log.rehab[index] = exercise } else { log.rehab.append(exercise) }
        }
    }

    func archiveRehab(_ exercise: RehabExercise) {
        updateTrain { log in
            if let index = log.rehab.firstIndex(where: { $0.id == exercise.id }) { log.rehab[index].archived = true }
        }
    }

    /// Marks one round done, or, if today's rounds are all done, takes the last one back off.
    func toggleRehab(_ exercise: RehabExercise) {
        let day = today
        let due = RehabRules.isDue(exercise, on: day, state.train.rehabDone)
        updateTrain { log in
            if due {
                log.rehabDone.append(RehabCompletion(exerciseID: exercise.id, day: day.description, at: now()))
            } else if let index = log.rehabDone.lastIndex(where: { $0.exerciseID == exercise.id && $0.day == day.description }) {
                log.rehabDone.remove(at: index)
            }
        }
    }

    var swimLog: [SwimLogEntry] { state.train.swims.sorted { $0.date > $1.date } }
    func logSwim(_ swim: SwimLogEntry) { updateTrain { $0.swims.append(swim) } }
    func deleteSwim(_ id: UUID) { updateTrain { $0.swims.removeAll { $0.id == id } } }

    var manualWorkouts: [ManualWorkout] { state.train.manual.sorted { $0.start > $1.start } }
    func addWorkout(_ workout: ManualWorkout) { updateTrain { $0.manual.append(workout) } }
    func deleteWorkout(_ id: UUID) { updateTrain { $0.manual.removeAll { $0.id == id } } }

    // MARK: Body

    var bodySettings: BodySettings { state.bodySettings }
    var bodyEntries: [BodyEntry] { BodyStats.merge(manual: state.body, health: healthBody) }
    var bodySummary: BodyStats.Summary? { BodyStats.summary(bodyEntries, today: today) }
    var latestWeightKg: Double? { BodyStats.dailyWeights(bodyEntries).last?.kg }
    var weighInWeekday: Int { state.habitSettings.weighInWeekday }

    func setHealthBody(_ samples: [BodySample]) {
        let entries = samples.map { BodyEntry(date: $0.date, kilograms: $0.kilograms, bodyFatPercent: $0.bodyFatPercent, source: .health) }
        guard entries != healthBody else { return }
        healthBody = entries
        if started { habitsChanged() }
    }

    /// A weigh-in or a correction. A manual entry on a day replaces Apple Health's reading for that day.
    func logBody(kilograms: Double?, bodyFat: Double?, at date: Date) {
        guard kilograms != nil || bodyFat != nil else { return }
        state.body.append(BodyEntry(date: date, kilograms: kilograms, bodyFatPercent: bodyFat))
        saveState()
        habitsChanged()
    }

    func deleteBody(_ id: UUID) {
        state.body.removeAll { $0.id == id }
        saveState()
        habitsChanged()
    }

    func setBodySettings(_ settings: BodySettings) {
        state.bodySettings = settings
        saveState()
    }

    /// Takes effect from the next day's snapshot; today keeps its habits.
    func setWeighInWeekday(_ weekday: Int) {
        state.habitSettings.weighInWeekday = weekday
        saveState()
    }

    var calorieProfile: CalorieProfile { state.calories }

    func setCalorieProfile(_ profile: CalorieProfile) {
        state.calories = profile
        saveState()
    }

    // MARK: Achievements

    var earnedAchievements: [Achievement: DayKey] {
        var result: [Achievement: DayKey] = [:]
        for (key, value) in state.achievements {
            if let achievement = Achievement(rawValue: key), let day = DayKey(string: value) { result[achievement] = day }
        }
        return result
    }

    /// Days the alcohol-free habit was ticked.
    var alcoholFreeDays: Set<DayKey> {
        Set(logs.filter { $0.habitID == "alcohol" && $0.amount > 0 }.compactMap { DayKey(string: $0.day) })
    }

    var alcoholFreeStreak: Int { AchievementRules.currentStreak(alcoholFreeDays, today: today) }

    private func updateAchievements() {
        guard started else { return }
        var completion: [DayKey: Double] = [:]
        for key in snapshots.keys {
            guard let day = DayKey(string: key), day <= today else { continue }
            completion[day] = Scoring.completion(habits(on: day), progress(on: day))
        }
        let done = Set(forecasts.filter { $0.status == .done }.map(\.project))
        let input = AchievementRules.Input(today: today, completion: completion, alcoholFree: alcoholFreeDays, gymDays: gymDays(),
                                           laundryCleared: state.laundry.isCleared, projectsDone: done,
                                           lifeResetDone: isLifeResetComplete, timeline: timeline)
        let earned = AchievementRules.earned(input)
        let new = earned.filter { state.achievements[$0.rawValue] == nil }
        guard !new.isEmpty else { return }
        for achievement in new { state.achievements[achievement.rawValue] = today.description }
        saveState()
    }

    // MARK: Reminders

    var notificationPreferences: NotificationPreferences { state.notifications }

    func setNotificationPreferences(_ preferences: NotificationPreferences) {
        state.notifications = preferences
        saveState()
        scheduleReminders()
    }

    /// Re-plans today's and tomorrow's reminders from what's actually left. Anything already done drops out.
    func scheduleReminders() {
        guard isLive, started, let reminders else { return }
        reminders.replace(with: plannedReminders())
    }

    func plannedReminders() -> [PlannedNotification] {
        let input = ReminderPlanner.Input(now: now(), preferences: state.notifications,
                                          days: [reminderDay(today, isToday: true), reminderDay(today.plus(1), isToday: false)])
        let planned = ReminderPlanner.plan(input)
        // Before the plan starts there's nothing to remind you about today; tomorrow's morning reminders still go.
        return hasStarted ? planned : planned.filter { !$0.id.hasSuffix(".\(today)") }
    }

    private func reminderDay(_ day: DayKey, isToday: Bool) -> ReminderPlanner.Day {
        let habits = self.habits(on: day).filter(\.isCounted)
        let progress = isToday ? todayProgress : [:]
        let essentials = habits.filter(\.essential)
        let left = essentials.filter { !Scoring.isDone($0, progress[$0.id]) }.map { (title: $0.title, part: $0.part) }
        let plan = isToday ? todayPlan : freshPlan(for: day)
        let task = plan.items.compactMap { ProjectCatalogue.task($0.taskID) }.first { !taskState($0.id).isClosed }
        let workouts = isToday ? habits.first { $0.id == "exercise" }.flatMap { Scoring.remainingText($0, progress[$0.id]) } : nil
        let weighIn = habits.first { $0.id == "weigh-in" }.map { !Scoring.isDone($0, progress[$0.id]) } ?? false
        var risk: (project: ProjectID, message: String)?
        if day <= Timeline.lifeResetDeadline {
            let pressing = forecasts.filter { ProjectCatalogue.project($0.project).mandatory }.sorted { $0.status.severity < $1.status.severity }
            for forecast in pressing {
                if let message = ReminderPlanner.riskMessage(forecast, title: ProjectCatalogue.project(forecast.project).title) {
                    risk = (forecast.project, message)
                    break
                }
            }
        }
        let toPreferred = day <= Timeline.preferredFinish ? day.days(to: Timeline.preferredFinish) : nil
        return ReminderPlanner.Day(day: day, type: schedule(for: day).type, essentialsLeft: left, essentialsTotal: essentials.count,
                                   task: task, workoutsLeft: workouts, weighInDue: weighIn,
                                   challengeDay: timeline.challengeDayNumber(on: day),
                                   reviewDue: review(for: day.weekStart) == nil, risk: risk, daysToPreferredFinish: toPreferred)
    }

    // MARK: Sunday review

    func review(for week: DayKey) -> WeeklyReviewNote? { state.reviews[week.description] }

    var reviewedWeeks: Set<DayKey> { Set(state.reviews.keys.compactMap(DayKey.init(string:))) }

    var weekToReview: DayKey { WeeklyReview.weekToReview(today: today, reviewed: reviewedWeeks) }

    func saveReview(_ note: WeeklyReviewNote, for week: DayKey) {
        state.reviews[week.description] = note
        saveState()
        scheduleReminders()
    }

    /// Last week's "what should change", shown on Today during the following week.
    var weeklyFocus: String? {
        let text = review(for: today.weekStart.plus(-7))?.change.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    /// The week's figures, ready for the summary. Mood comes from the journal and is added by the caller.
    func reviewInput(for week: DayKey) -> WeeklyReview.Input {
        let end = min(week.plus(6), today)
        let days = week.through(end).filter { snapshots[$0.description] != nil }.map { day -> WeeklyReview.DayFigures in
            let habits = self.habits(on: day)
            let progress = self.progress(on: day)
            let essentials = habits.filter { $0.essential && $0.isCounted }
            let exercise = habits.first { $0.id == "exercise" }
            return WeeklyReview.DayFigures(
                day: day, essentials: essentials.count,
                essentialsDone: essentials.filter { Scoring.isDone($0, progress[$0.id]) }.count,
                completion: Scoring.completion(habits, progress), points: Scoring.points(habits, progress).total,
                workouts: qualifyingWorkouts(on: day).count,
                exerciseDone: exercise.map { Scoring.isDone($0, progress[$0.id]) } ?? false)
        }
        let previous = weekPoints(containing: week.plus(-7))
        let completed = ProjectCatalogue.tasks.filter { task in
            guard let done = taskState(task.id).completedOn, taskState(task.id).isClosed else { return false }
            return done >= week && done <= end
        }.map(\.title)
        let trend = BodyStats.trend(BodyStats.dailyWeights(bodyEntries))
        let before = trend.last { $0.day < week } ?? trend.first { $0.day >= week && $0.day <= end }
        let after = trend.last { $0.day <= end }
        let photos = week.through(end).filter { photoDays.contains($0.description) }.count
        return WeeklyReview.Input(
            week: week, days: days,
            previousWeekPoints: previous.isEmpty ? nil : Int(previous.reduce(0) { $0 + $1.points }.rounded(.down)),
            tasksCompleted: completed, risks: forecasts.filter { ProjectCatalogue.project($0.project).mandatory || $0.status != .onTrack },
            weightStartKg: before?.kg, weightEndKg: (after?.day ?? week) >= week ? after?.kg : nil,
            photoDays: photos, moods: [], previousMoods: [])
    }

    // MARK: Widget

    private func publishWidget() {
        guard isLive else { return }
        let habits = todayHabits
        let progress = todayProgress
        let rings = Scoring.rings(habits, progress)
        let remaining = Scoring.remainingEssentials(habits, progress)
        let snapshot = LifeWidgetSnapshot(
            day: today.description, phase: mode == .execute ? "75 Hard" : phase.title, countdown: timeline.countdown(on: today),
            move: rings[.move] ?? 0, train: rings[.train] ?? 0, habits: rings[.habits] ?? 0,
            points: Scoring.points(habits, progress).rounded, weekPoints: weekTotal,
            completion: Scoring.completion(habits, progress), nextUp: nextUpTitle,
            remaining: remaining.prefix(4).map(\.title), remainingCount: remaining.count, updatedAt: now(),
            items: widgetItems(habits, progress), water: amount("water", habits, progress), steps: amount("steps", habits, progress),
            workouts: habits.first { $0.id == "exercise" }.flatMap { habit in
                Scoring.remainingText(habit, progress[habit.id]).map { "\(habit.title): \($0)" }
            },
            nextTask: widgetTaskTitle, challengeDay: timeline.challengeDayNumber(on: today))
        LifeWidgetSnapshot.save(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: LifeWidgetSnapshot.kind)
        WidgetCenter.shared.reloadTimelines(ofKind: LifeWidgetSnapshot.stepsKind)
    }

    /// Today's counted habits for the widget, essentials first. Only one-tap habits and water can be logged there.
    private func widgetItems(_ habits: [HabitOccurrence], _ progress: [String: HabitProgress]) -> [LifeWidgetSnapshot.Item] {
        let counted = habits.filter(\.isCounted)
        let ordered = counted.filter(\.essential) + counted.filter { !$0.essential }
        return ordered.prefix(12).map { habit in
            let kind: LifeWidgetSnapshot.Item.Kind
            if habit.kind == .check && habit.id != "journal" { kind = .check }
            else if habit.id == "water" { kind = .water }
            else { kind = .shown }
            let detail: String?
            switch habit.kind {
            case .amount, .minutes, .steps, .workouts:
                let value = progress[habit.id]?.value ?? 0
                detail = "\(Int(value).formatted()) / \(Int(habit.target).formatted())" + (habit.unit.isEmpty ? "" : " \(habit.unit)")
            case .check, .photo:
                detail = nil
            }
            return LifeWidgetSnapshot.Item(id: habit.id, title: habit.title, symbol: habit.symbol, kind: kind,
                                           done: Scoring.isDone(habit, progress[habit.id]), essential: habit.essential, detail: detail)
        }
    }

    private func amount(_ id: String, _ habits: [HabitOccurrence], _ progress: [String: HabitProgress]) -> LifeWidgetSnapshot.Amount? {
        guard let habit = habits.first(where: { $0.id == id && $0.isCounted }) else { return nil }
        if habit.kind == .steps && progress[id]?.hasData == false { return nil }
        return LifeWidgetSnapshot.Amount(value: progress[id]?.value ?? 0, target: habit.target)
    }

    /// The next planned task, without finance details (widgets can sit on the Lock Screen or be seen by others).
    private var widgetTaskTitle: String? {
        guard let next = plannedTasks().first(where: { !LifePlanner.state($0.task.id, state.tasks).isClosed })?.task else { return nil }
        return next.project == .finances ? "A finances task" : next.title
    }

    var nextUpTitle: String {
        guard hasStarted else { return timeline.countdown(on: today) }
        return switch nextUp {
        case .habit(let id): todayHabits.first { $0.id == id }?.title ?? "Today's habits"
        case .task(let id): ProjectCatalogue.task(id)?.title ?? "Today's task"
        case .laundry: "Laundry: \(state.laundry.nextAction.lowercased())"
        case .allDone: "Everything planned is done"
        }
    }

    // MARK: Life Reset summary

    var overallCompletion: Double { LifePlanner.overallCompletion(states: state.tasks, laundry: state.laundry) }

    func forecast(_ project: ProjectID) -> ProjectForecast? { forecasts.first { $0.project == project } }

    func tasks(in project: ProjectID) -> [ProjectTask] {
        ProjectCatalogue.tasks.filter { $0.project == project }.sorted { $0.order < $1.order }
    }

    /// The next thing you can do on a project, if any.
    func nextTask(in project: ProjectID) -> ProjectTask? {
        let schedule = DaySchedule(day: today, type: .annualLeave, commitments: [], projectHours: 8, taskLimit: 9, dry: true, beckyFree: true)
        return tasks(in: project).first {
            LifePlanner.eligibility($0, on: schedule, state.tasks, mandatoryOnTrack: true) == .eligible
        }
    }

    var isLifeResetComplete: Bool {
        forecasts.filter { ProjectCatalogue.project($0.project).mandatory }.allSatisfy { $0.status == .done }
    }
}

enum PlanFormat {
    static func hours(_ hours: Double) -> String {
        if hours < 1 { return "\(Int((hours * 60).rounded())) min" }
        let rounded = (hours * 2).rounded() / 2
        return rounded == rounded.rounded() ? "\(Int(rounded)) h" : String(format: "%.1f h", rounded)
    }
}

// MARK: - 75 Hard challenge

extension LifeModel {
    var challengeAttempt: ChallengeAttempt { state.challenge.current(plannedStart: state.challengeStart) }
    var challengeAttempts: [ChallengeAttempt] { state.challenge.attempts }

    /// What was recorded for each rule on a day. Water paused on medical advice is recorded as suspended;
    /// nothing else is excused automatically: a health pause is something you choose.
    func requirements(on day: DayKey) -> [ChallengeRule: ChallengeRules.Requirement] {
        let habits = self.habits(on: day)
        let progress = self.progress(on: day)
        var result: [ChallengeRule: ChallengeRules.Requirement] = [:]
        for rule in ChallengeRule.allCases {
            guard let habit = habits.first(where: { $0.id == rule.habitID }) else {
                result[rule] = .notMet
                continue
            }
            if rule == .water && habit.availability == .suspended {
                result[rule] = .suspended
            } else {
                result[rule] = Scoring.isDone(habit, progress[habit.id]) ? .met : .notMet
            }
        }
        return result
    }

    func challengeResult(on day: DayKey) -> ChallengeRules.DayResult? {
        ChallengeRules.evaluate(day: day, attempt: challengeAttempt, requirements: requirements(on: day), now: now())
    }

    /// Every day of the current attempt so far, Day 1 first.
    var challengeResults: [ChallengeRules.DayResult] {
        let attempt = challengeAttempt
        guard today >= attempt.start else { return [] }
        let last = min(today, attempt.endedOn ?? attempt.end, attempt.end)
        return attempt.start.through(last).compactMap { challengeResult(on: $0) }
    }

    var challengeDecision: ChallengeRules.DayResult? {
        ChallengeRules.needsDecision(challengeAttempt, results: challengeResults)
    }

    var isChallengeUninterrupted: Bool {
        ChallengeRules.isUninterrupted(challengeAttempt, results: challengeResults)
    }

    var isChallengeFinished: Bool {
        let attempt = challengeAttempt
        return today > attempt.end || (today == attempt.end && challengeResult(on: today)?.state == .completed)
    }

    /// Finalise a day before 10:00 the next morning, when you know nothing more is coming from Apple Health.
    func confirmChallengeDay(_ day: DayKey) {
        updateChallenge { $0.confirmed.insert(day.description) }
    }

    /// For a logging or sync error only: you did it, and the record is wrong.
    func setCorrection(_ rule: ChallengeRule, on day: DayKey, _ corrected: Bool) {
        updateChallenge {
            var set = $0.corrections[day.description] ?? []
            if corrected { set.insert(rule) } else { set.remove(rule) }
            $0.corrections[day.description] = set.isEmpty ? nil : set
        }
    }

    /// Illness, injury or medical advice. Nothing is erased.
    func setHealthPause(_ paused: Bool, on day: DayKey) {
        updateChallenge {
            if paused { $0.health.insert(day.description) } else { $0.health.remove(day.description) }
        }
    }

    /// Carry on under a personal modified plan from the day after a missed or paused day. Labelled as modified from then on.
    func continueModified(after day: DayKey) {
        updateChallenge { if $0.modifiedFrom == nil { $0.modifiedFrom = day.plus(1) } }
    }

    /// Start again from Day 1. Day 75 is recalculated; every record, photo and point stays.
    func restartChallenge(from start: DayKey) {
        state.challenge.restart(plannedStart: state.challengeStart, on: today, newStart: start)
        state.challengeStart = start
        refreshTodayHabits()
        recalculate()
    }

    private func updateChallenge(_ change: (inout ChallengeAttempt) -> Void) {
        state.challenge.update(plannedStart: state.challengeStart, change)
        saveState()
        publishWidget()
    }

    // MARK: Totals

    /// Totals for a stretch of days, from what was recorded. Days without a snapshot aren't counted.
    func journeyTotals(from start: DayKey, through end: DayKey) -> JourneyTotals {
        var totals = JourneyTotals()
        let last = min(end, today)
        guard start <= last else { return totals }
        var completionSum = 0.0
        for day in start.through(last) where snapshots[day.description] != nil {
            let habits = self.habits(on: day)
            let progress = self.progress(on: day)
            let completion = Scoring.completion(habits, progress)
            totals.days += 1
            completionSum += completion
            if completion >= 0.999 { totals.completeDays += 1 }
            totals.workouts += WorkoutMerge.qualifying(workouts(on: day)).count
            totals.steps += Int(progress["steps"]?.value ?? 0)
            totals.pages += Int(progress["reading"]?.value ?? 0)
            if let metrics = healthMetrics(day) {
                totals.distanceKm += Double(metrics.runningMetres + metrics.swimmingMetres) / 1_000
            }
            if photoDays.contains(day.description) { totals.photos += 1 }
        }
        totals.alcoholFreeDays = alcoholFreeDays.filter { $0 >= start && $0 <= last }.count
        totals.averageCompletion = totals.days > 0 ? completionSum / Double(totals.days) : 0
        let weights = BodyStats.dailyWeights(bodyEntries).filter { $0.day >= start && $0.day <= last }
        if let first = weights.first, let latest = weights.last, first.day != latest.day {
            totals.weightChangeKg = latest.kg - first.kg
        }
        return totals
    }

    /// Essential habits done on at least four days in five over the last fortnight of a period.
    func establishedHabits(through end: DayKey) -> [String] {
        let last = min(end, today)
        let days = last.plus(-13).through(last).filter { snapshots[$0.description] != nil }
        guard days.count >= 7 else { return [] }
        var done: [String: Int] = [:]
        var titles: [String: String] = [:]
        for day in days {
            let progress = self.progress(on: day)
            for habit in habits(on: day) where habit.essential && habit.isCounted {
                titles[habit.id] = habit.title
                if Scoring.isDone(habit, progress[habit.id]) { done[habit.id, default: 0] += 1 }
            }
        }
        return done.filter { Double($0.value) / Double(days.count) >= 0.8 }.keys.sorted().compactMap { titles[$0] }
    }

    func taskCount(_ project: ProjectID) -> (done: Int, total: Int) {
        let list = tasks(in: project).filter { $0.kind != .wait }
        return (list.filter { taskState($0.id).status == .done }.count, list.count)
    }

    var laundryLoadsDone: Int { state.laundry.loadsDone }

    /// Mandatory projects that aren't done, with what's left, for an honest summary.
    var lifeResetOutstanding: [OutstandingProject] {
        ProjectCatalogue.projects.filter(\.mandatory).compactMap { project -> OutstandingProject? in
            guard let forecast = forecast(project.id), forecast.status != .done else { return nil }
            if let waiting = forecast.waitingOn.first { return OutstandingProject(title: project.title, detail: "Waiting on \(waiting.lowercased())") }
            let count = taskCount(project.id)
            return OutstandingProject(title: project.title, detail: "\(count.total - count.done) of \(count.total) tasks left")
        }
    }

    // MARK: Go to market

    var isListed: Bool { taskState("market.live").status == .done }

    func hasViewing(on day: DayKey) -> Bool { state.viewings.contains(day.description) }

    func setViewing(_ booked: Bool, on day: DayKey) {
        if booked { state.viewings.insert(day.description) } else { state.viewings.remove(day.description) }
        saveState()
    }

    func viewingPrepDone(on day: DayKey) -> Set<String> { state.viewingPrep[day.description] ?? [] }

    func toggleViewingPrep(_ id: String, on day: DayKey) {
        var set = state.viewingPrep[day.description] ?? []
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        state.viewingPrep[day.description] = set
        saveState()
    }

    var maintenanceTargets: MaintenanceTargets { state.habitSettings.maintenance }
}
