import Foundation

/// One piece of project work planned for a day.
struct PlannedItem: Codable, Hashable, Sendable, Identifiable {
    var taskID: String
    var hours: Double
    /// True when the job is delegated and today's step is arranging it (quotes, booking).
    var arranging = false

    var id: String { taskID }
}

/// A day's project plan. Generated once, then kept: only unfinished items are re-planned when something changes.
struct DayPlan: Codable, Hashable, Sendable {
    var day: DayKey
    var items: [PlannedItem]
    var laundry: Bool
    /// Outdoor jobs that would go in today if it's dry.
    var dryOptions: [String]
}

enum ProjectStatus: String, Codable, Sendable {
    case done, onTrack, atRisk, offTrack, blocked, waiting

    var title: String {
        switch self {
        case .done: "Done"
        case .onTrack: "On track"
        case .atRisk: "At risk"
        case .offTrack: "Off track"
        case .blocked: "Blocked"
        case .waiting: "Waiting"
        }
    }

    var symbol: String {
        switch self {
        case .done: "checkmark.circle.fill"
        case .onTrack: "circle.dashed.inset.filled"
        case .atRisk: "exclamationmark.triangle.fill"
        case .offTrack: "xmark.octagon.fill"
        case .blocked: "hand.raised.fill"
        case .waiting: "hourglass"
        }
    }

    /// Worse statuses sort first.
    var severity: Int {
        switch self {
        case .offTrack: 0
        case .blocked: 1
        case .atRisk: 2
        case .waiting: 3
        case .onTrack: 4
        case .done: 5
        }
    }
}

/// Where a project stands, with an honest forecast.
struct ProjectForecast: Hashable, Sendable {
    var project: ProjectID
    var status: ProjectStatus
    /// Nil when it can't finish within the planning horizon at the current rate.
    var finish: DayKey?
    var tasksDone: Int
    var tasksTotal: Int
    var hoursLeft: Double
    var waitingOn: [String]
    var recommendation: String?

    var fraction: Double { tasksTotal > 0 ? Double(tasksDone) / Double(tasksTotal) : 1 }
}

/// Deterministic planning: the same inputs always give the same plan. No AI, no network.
enum LifePlanner {
    /// What the planner works from.
    struct Input {
        var tasks: [ProjectTask] = ProjectCatalogue.tasks
        var states: [String: TaskState]
        var laundry: LaundryState
        var schedule: (DayKey) -> DaySchedule
        /// Stretch work only appears when every mandatory project is on track.
        var mandatoryOnTrack = false
    }

    /// Typical wait for a contractor slot once booked (January books up), if you haven't entered a date.
    static let contractorLeadDays = 21
    /// The longest single stretch of one task in a day.
    static let maxChunk = 2.5
    static let laundryHours = 0.5

    // MARK: Task helpers

    static func state(_ id: String, _ states: [String: TaskState]) -> TaskState { states[id] ?? TaskState() }

    static func isDelegated(_ task: ProjectTask, _ state: TaskState) -> Bool {
        task.delegable && (state.delegated ?? true)
    }

    static func remainingHours(_ task: ProjectTask, _ state: TaskState) -> Double {
        if state.isClosed || task.kind == .wait { return 0 }
        if isDelegated(task, state) { return state.stage >= .booked ? 0 : 0.5 }
        return max(0, task.hours - state.hoursDone)
    }

    /// The day the task's dependencies (and their drying or processing time) are all out of the way, if they are.
    static func dependenciesClearOn(_ task: ProjectTask, _ states: [String: TaskState]) -> DayKey? {
        var latest = DayKey(year: 2000, month: 1, day: 1)
        for id in task.dependsOn {
            let dep = state(id, states)
            guard dep.isClosed else { return nil }
            guard let done = dep.completedOn else { continue }
            let wait = ProjectCatalogue.task(id)?.waitDays ?? 0
            latest = max(latest, done.plus(wait))
        }
        return latest
    }

    enum Eligibility: Equatable {
        case eligible
        case needsDryDay
        case notToday
    }

    static func eligibility(_ task: ProjectTask, on schedule: DaySchedule, _ states: [String: TaskState],
                            mandatoryOnTrack: Bool) -> Eligibility {
        let st = state(task.id, states)
        guard !st.isClosed, st.status != .blocked, task.kind != .wait else { return .notToday }
        if task.project == .stretch && !mandatoryOnTrack { return .notToday }
        if let deferred = st.deferredTo, deferred > schedule.day { return .notToday }
        if isDelegated(task, st) {
            // Arranging is a phone call, booked ahead of the work it follows: fine anywhere, any time.
            // Once booked, it's the contractor's job.
            return st.stage >= .booked || schedule.type == .illness ? .notToday : .eligible
        }
        if let earliest = task.earliest, earliest > schedule.day { return .notToday }
        guard let clear = dependenciesClearOn(task, states), clear <= schedule.day else { return .notToday }
        if task.needsBecky && !schedule.beckyFree { return .notToday }
        if task.kind == .physical && !schedule.type.allowsPhysicalWork { return .notToday }
        if task.needsDry && !schedule.dry { return .needsDryDay }
        return .eligible
    }

    // MARK: Backward planning

    /// The latest day each open task can start and still let everything after it finish by its target.
    /// With a schedule, a start that falls on a day the task can't happen (Becky busy, away from home, too little time)
    /// moves back to the last day it can.
    static func latestStarts(_ tasks: [ProjectTask], _ states: [String: TaskState],
                             schedule: ((DayKey) -> DaySchedule)? = nil) -> [String: DayKey] {
        var dependents: [String: [ProjectTask]] = [:]
        for task in tasks { for dep in task.dependsOn { dependents[dep, default: []].append(task) } }
        var memo: [String: DayKey] = [:]

        func duration(_ task: ProjectTask) -> Int {
            let st = state(task.id, states)
            if task.kind == .wait { return max(1, task.leadDays) }
            // Once booked, the contractor's lead time is already running: what's left is the visit itself.
            if isDelegated(task, st) { return st.stage >= .booked ? 1 : contractorLeadDays }
            let days = max(1, Int((remainingHours(task, st) / 4).rounded(.up)))
            // Outdoor jobs wait for dry days, roughly one in three: leave room for the weather.
            return task.needsDry ? days * 3 : days
        }

        func possible(_ task: ProjectTask, on day: DayKey) -> Bool {
            guard let schedule else { return true }
            let sched = schedule(day)
            if task.needsBecky && !sched.beckyFree { return false }
            if task.kind == .physical && !sched.type.allowsPhysicalWork { return false }
            let need = remainingHours(task, state(task.id, states))
            return sched.taskLimit > 0 && sched.projectHours >= min(need, 1)
        }

        func latestStart(_ task: ProjectTask) -> DayKey {
            if let cached = memo[task.id] { return cached }
            var finish = task.latest ?? ProjectCatalogue.project(task.project).preferred
            for next in dependents[task.id] ?? [] where !state(next.id, states).isClosed {
                finish = min(finish, latestStart(next).plus(-task.waitDays))
            }
            var start = finish.plus(-(duration(task) - 1))
            if task.kind != .wait && !isDelegated(task, state(task.id, states)) {
                var steps = 0
                while steps < 60 && !possible(task, on: start) {
                    start = start.plus(-1)
                    steps += 1
                }
            }
            memo[task.id] = start
            return start
        }

        for task in tasks where !state(task.id, states).isClosed { _ = latestStart(task) }
        return memo
    }

    /// Tasks at the head of a lead-time chain: something after them waits on the outside world (a delivery, Mum, a visit).
    static func leadsToWait(_ tasks: [ProjectTask]) -> Set<String> {
        var dependents: [String: [ProjectTask]] = [:]
        for task in tasks { for dep in task.dependsOn { dependents[dep, default: []].append(task) } }
        var memo: [String: Bool] = [:]
        func leads(_ id: String) -> Bool {
            if let known = memo[id] { return known }
            memo[id] = false
            let result = (dependents[id] ?? []).contains { $0.kind == .wait || leads($0.id) }
            memo[id] = result
            return result
        }
        return Set(tasks.map(\.id).filter(leads))
    }

    // MARK: Daily plan

    static func plan(for schedule: DaySchedule, input: Input, latest: [String: DayKey]? = nil) -> DayPlan {
        let latest = latest ?? latestStarts(input.tasks, input.states, schedule: input.schedule)
        let chainHeads = leadsToWait(input.tasks)
        var candidates: [(task: ProjectTask, score: Double)] = []
        var dryOptions: [String] = []
        for task in input.tasks {
            switch eligibility(task, on: schedule, input.states, mandatoryOnTrack: input.mandatoryOnTrack) {
            case .eligible:
                let st = state(task.id, input.states)
                let slack = Double(schedule.day.days(to: latest[task.id] ?? schedule.day))
                var score = slack
                // Start the clocks early: orders, bookings, and whatever has to happen before them.
                if task.startsClock || isDelegated(task, st) || chainHeads.contains(task.id) { score -= 3 }
                if !ProjectCatalogue.project(task.project).mandatory { score += 2 }
                score += Double(st.deferrals) * 0.5
                score += Double(task.order) * 0.01
                candidates.append((task, score))
            case .needsDryDay:
                dryOptions.append(task.id)
            case .notToday:
                break
            }
        }
        candidates.sort { $0.score == $1.score ? $0.task.id < $1.task.id : $0.score < $1.score }

        var hoursLeft = schedule.projectHours
        var items: [PlannedItem] = []
        for (task, _) in candidates {
            guard items.count < schedule.taskLimit, hoursLeft >= 0.25 else { break }
            let st = state(task.id, input.states)
            let arranging = isDelegated(task, st)
            let need = remainingHours(task, st)
            guard need > 0 else { continue }
            var chunk = min(need, maxChunk)
            if chunk > hoursLeft {
                // Start a big job with what's left of the day, but don't squeeze in a sliver.
                // A conversation with Becky can run over two shorter sittings.
                guard hoursLeft >= (task.needsBecky ? 0.5 : 1) else { continue }
                chunk = hoursLeft
            }
            items.append(PlannedItem(taskID: task.id, hours: chunk, arranging: arranging))
            hoursLeft -= chunk
        }
        // Group related work so the day has fewer context switches.
        let projectOrder = items.map { ProjectCatalogue.task($0.taskID)?.project }.reduce(into: [ProjectID]()) { list, id in
            if let id, !list.contains(id) { list.append(id) }
        }
        items.sort {
            let a = projectOrder.firstIndex(of: ProjectCatalogue.task($0.taskID)?.project ?? .stretch) ?? 0
            let b = projectOrder.firstIndex(of: ProjectCatalogue.task($1.taskID)?.project ?? .stretch) ?? 0
            return a < b
        }
        let laundry = !input.laundry.isCleared && schedule.type != .away && schedule.type != .illness
        return DayPlan(day: schedule.day, items: items, laundry: laundry,
                       dryOptions: schedule.dry ? [] : Array(dryOptions.prefix(2)))
    }

    /// Re-plans the unfinished part of a kept plan, leaving finished work where it is.
    static func replan(_ existing: DayPlan, schedule: DaySchedule, input: Input) -> DayPlan {
        let fresh = plan(for: schedule, input: input)
        let finished = existing.items.filter { state($0.taskID, input.states).isClosed }
        let finishedIDs = Set(finished.map(\.taskID))
        let room = max(0, schedule.taskLimit - finished.count)
        let open = fresh.items.filter { !finishedIDs.contains($0.taskID) }.prefix(room)
        return DayPlan(day: schedule.day, items: finished + open, laundry: fresh.laundry,
                       dryOptions: fresh.dryOptions)
    }

    // MARK: Forecast

    /// The simulation assumes one day in three is dry enough for outdoor work, unless you've said otherwise.
    static func assumedDry(_ day: DayKey) -> Bool { DayKey(year: 2026, month: 12, day: 10).days(to: day) % 3 == 1 }

    static let horizon = London.day(2027, 4, 30)

    /// Simulates the plan forward, assuming planned work gets done, to give each project a finish date.
    static func forecast(from today: DayKey, input: Input, horizon: DayKey = horizon) -> [ProjectID: DayKey?] {
        var states = input.states
        var laundry = input.laundry
        var readySince: [String: DayKey] = [:]
        var bookedOn: [String: DayKey] = [:]
        var laundryFinish: DayKey? = laundry.isCleared ? (laundry.log.last ?? today) : nil

        for day in today.through(horizon) {
            // Things that happen without you: deliveries, visits, contractors.
            for task in input.tasks {
                var st = state(task.id, states)
                guard !st.isClosed, st.status != .blocked, let clear = dependenciesClearOn(task, states), clear <= day else { continue }
                if task.kind == .wait {
                    let since = readySince[task.id] ?? max(clear, today)
                    readySince[task.id] = since
                    let due = st.expectedOn ?? since.plus(task.leadDays)
                    if day >= due { st.status = .done; st.completedOn = day; states[task.id] = st }
                } else if isDelegated(task, st), st.stage >= .booked {
                    let booked = bookedOn[task.id] ?? today
                    var due = st.expectedOn ?? booked.plus(contractorLeadDays)
                    if let earliest = task.earliest { due = max(due, earliest) }
                    if day >= due { st.status = .done; st.completedOn = day; states[task.id] = st }
                }
            }
            var schedule = input.schedule(day)
            if day > today && !schedule.dry { schedule.dry = assumedDry(day) }
            var simInput = input
            simInput.states = states
            simInput.laundry = laundry
            let dayPlan = plan(for: schedule, input: simInput)
            for item in dayPlan.items {
                guard let task = ProjectCatalogue.task(item.taskID) else { continue }
                var st = state(item.taskID, states)
                if item.arranging {
                    st.stage = .booked
                    bookedOn[item.taskID] = day
                } else {
                    st.hoursDone += item.hours
                    if st.hoursDone >= task.hours - 0.01 { st.status = .done; st.completedOn = day }
                }
                states[item.taskID] = st
            }
            if dayPlan.laundry && !laundry.isCleared {
                laundry.loadsDone += 1
                if laundry.isCleared { laundryFinish = day }
            }
        }

        var result: [ProjectID: DayKey?] = [:]
        for project in ProjectCatalogue.projects {
            if project.id == .laundry { result[.laundry] = .some(laundryFinish); continue }
            let tasks = input.tasks.filter { $0.project == project.id }
            guard !tasks.isEmpty else { continue }
            if tasks.contains(where: { !state($0.id, states).isClosed }) {
                result[project.id] = .some(nil)
            } else {
                let finish = tasks.compactMap { state($0.id, states).completedOn }.max() ?? today
                result[project.id] = .some(finish)
            }
        }
        return result
    }

    /// Status, counts and a practical next step for every project.
    static func forecasts(today: DayKey, input: Input) -> [ProjectForecast] {
        let finishes = forecast(from: today, input: input)
        let latest = latestStarts(input.tasks, input.states, schedule: input.schedule)
        return ProjectCatalogue.projects.compactMap { project in
            if project.id == .laundry {
                let laundry = input.laundry
                let finish = finishes[.laundry] ?? nil
                var status: ProjectStatus = laundry.isCleared ? .done : .onTrack
                if !laundry.isCleared {
                    if finish.map({ $0 > project.deadline }) ?? true { status = .offTrack }
                    else if finish.map({ $0 > project.preferred }) ?? true { status = .atRisk }
                }
                return ProjectForecast(project: .laundry, status: status, finish: finish, tasksDone: min(laundry.loadsDone, LaundryState.backlog),
                                       tasksTotal: LaundryState.backlog,
                                       hoursLeft: Double(max(0, LaundryState.backlog - laundry.loadsDone)) * 0.67, waitingOn: [],
                                       recommendation: status == .atRisk || status == .offTrack
                                           ? "Do two loads on dry days: one on in the morning, one at lunch." : nil)
            }
            let tasks = input.tasks.filter { $0.project == project.id }
            guard !tasks.isEmpty else { return nil }
            let open = tasks.filter { !state($0.id, input.states).isClosed }
            let finish = finishes[project.id] ?? nil
            let hoursLeft = open.reduce(0) { $0 + remainingHours($1, state($1.id, input.states)) }
            let waiting = open.filter { task in
                let st = state(task.id, input.states)
                let ready = dependenciesClearOn(task, input.states).map { $0 <= today } ?? false
                return ready && (task.kind == .wait || (isDelegated(task, st) && st.stage >= .booked))
            }
            let overdue = open.contains { (latest[$0.id] ?? today) < today && $0.kind != .wait }
            let blocked = open.first { state($0.id, input.states).status == .blocked }

            var status: ProjectStatus
            if open.isEmpty { status = .done }
            else if blocked != nil { status = .blocked }
            else if finish.map({ $0 > project.deadline }) ?? true { status = .offTrack }
            else if overdue || finish.map({ $0 > project.preferred }) ?? false { status = .atRisk }
            else if !waiting.isEmpty && waiting.count == open.count { status = .waiting }
            else { status = .onTrack }

            return ProjectForecast(project: project.id, status: status, finish: finish, tasksDone: tasks.count - open.count,
                                   tasksTotal: tasks.count, hoursLeft: hoursLeft, waitingOn: waiting.map(\.title),
                                   recommendation: recommendation(project.id, status: status, open: open, blocked: blocked,
                                                                  waiting: waiting, states: input.states))
        }
    }

    static func recommendation(_ project: ProjectID, status: ProjectStatus, open: [ProjectTask], blocked: ProjectTask?,
                               waiting: [ProjectTask], states: [String: TaskState]) -> String? {
        switch status {
        case .done, .onTrack: return nil
        case .blocked:
            let reason = blocked.flatMap { state($0.id, states).blockedReason }.map { " (\($0))" } ?? ""
            return "Unblock \"\(blocked?.title ?? "the blocked task")\"\(reason), or bring other work forward."
        case .waiting:
            return "Waiting on \(waiting.first?.title.lowercased() ?? "someone else"). Chase it if there's no date yet."
        case .atRisk, .offTrack:
            switch project {
            case .house:
                if open.contains(where: { $0.delegable && !isDelegated($0, state($0.id, states)) }) {
                    return "Hand the attic, carpets or deep clean to professionals to free up days."
                }
                if open.contains(where: \.needsDry) { return "Outdoor jobs need a dry day. Mark the next dry day on Today." }
                return "Use the 23–24 January contingency, or book help for the biggest job left."
            case .van:
                if open.contains(where: { $0.id.hasPrefix("van.mattress") }) {
                    return "Chase the mattress supplier for a firm delivery date, or look at a faster supplier."
                }
                return "Ask Mum for a date for the curtains, and fit the panels on the next free day."
            case .finances: return "Book a session with Becky this week and follow up any bill transfers."
            case .digital: return "Cut the Drive scope: archive whole folders rather than sorting every file."
            case .health: return "Book the physio today; it's the longest wait."
            case .market: return "Book valuations now so February isn't lost."
            case .stretch: return "Leave this until everything mandatory is on track."
            case .laundry: return nil
            }
        }
    }

    // MARK: Next up

    enum NextUp: Hashable, Sendable {
        case habit(String)
        case task(String)
        case laundry
        case allDone
    }

    /// One recommended next action: what fits now, before what's left over from earlier.
    static func nextUp(part: DayPart, habits: [HabitOccurrence], progress: [String: HabitProgress], plan: DayPlan?,
                       states: [String: TaskState]) -> NextUp {
        func openHabits(_ part: DayPart) -> [HabitOccurrence] {
            habits.filter { $0.part == part && $0.isCounted && $0.kind != .steps && !Scoring.isDone($0, progress[$0.id]) }
        }
        let current = openHabits(part).sorted { $0.essential && !$1.essential }
        let task = plan?.items.first { !state($0.taskID, states).isClosed }

        if part == .morning, let first = current.first(where: \.essential) { return .habit(first.id) }
        if part != .evening, let task { return .task(task.taskID) }
        if part != .evening, plan?.laundry == true { return .laundry }
        if let first = current.first(where: \.essential) { return .habit(first.id) }
        let earlier = DayPart.allCases.filter { $0 < part }.flatMap(openHabits).filter(\.essential)
        if let first = earlier.first { return .habit(first.id) }
        if let task { return .task(task.taskID) }
        if plan?.laundry == true { return .laundry }
        if let first = current.first { return .habit(first.id) }
        return .allDone
    }

    // MARK: Overall

    /// Life Reset completion by work, not by time: hours done over hours in total, across mandatory projects.
    static func overallCompletion(states: [String: TaskState], laundry: LaundryState) -> Double {
        let mandatory = ProjectCatalogue.tasks.filter { ProjectCatalogue.project($0.project).mandatory && $0.kind != .wait }
        let total = mandatory.reduce(0) { $0 + max($1.hours, 0.25) } + Double(LaundryState.backlog) * 0.67
        let done = mandatory.reduce(0) { sum, task in
            let st = state(task.id, states)
            return sum + (st.isClosed ? max(task.hours, 0.25) : min(st.hoursDone, task.hours))
        } + Double(min(laundry.loadsDone, LaundryState.backlog)) * 0.67
        return total > 0 ? done / total : 0
    }
}
