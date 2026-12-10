import BackgroundTasks
import SwiftData
import SwiftUI
import UIKit

@main
struct FitnessVaultApp: App {
    private let container: ModelContainer
    @State private var model: AppModel
    @State private var training: TrainingModel
    @State private var kitchen: KitchenModel
    @State private var planner: PlannerModel
    @State private var routines: RoutineModel
    @State private var journal: JournalModel
    @State private var battery = LifeBatteryModel()
    @State private var teas: TeaModel
    @State private var life: LifeModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let container = Persistence.makeContainer()
        self.container = container
        let model = AppModel(container: container)
        model.observeHealthChanges()
        _model = State(initialValue: model)
        let training = TrainingModel(container: container)
        _training = State(initialValue: training)
        _kitchen = State(initialValue: KitchenModel(container: container, restartOn: KitchenModel.robsFirstMonday))
        // Routines no longer cost money: the money vault is retired (its history is kept, nothing is sent to the bank).
        let routines = RoutineModel(container: container)
        _routines = State(initialValue: routines)
        // Demo mode shows a sample week instead of your calendars.
        let planner = model.settings.demoMode
            ? PlannerModel(calendarService: DemoCalendarService(), location: FixedLocationService(nil),
                           defaults: UserDefaults(suiteName: "demo.planner") ?? .standard)
            : PlannerModel()
        _planner = State(initialValue: planner)
        // Leave days, the first event and nights out come from the Day tab's calendars and location.
        routines.dayInfo = { planner.routineInfo(for: $0) }
        // A slow cooker tea goes on in that morning's routine.
        let teas = TeaModel()
        _teas = State(initialValue: teas)
        routines.teaPrep = { teas.slowCookerPrep(on: $0) }
        // 75 Hard: habits, rings, points and the Life Reset, in the App Group store the widget shares.
        let life = LifeModel(container: LifePersistence.makeContainer())
        life.healthMetrics = { day in model.metricsByDay[day] }
        life.kneeStatus = { training.kneeStatus }
        life.gymWorkouts = { training.workouts(on: $0) }
        life.gymDays = { Set(training.sessions().filter { $0.endedAt != nil }.compactMap { DayKey(string: $0.day) }) }
        let journal = JournalModel(container: container)
        _journal = State(initialValue: journal)
        life.journaled = { !journal.entries(on: $0).isEmpty }
        // Reminders are planned from what's left and only sent once you've allowed notifications.
        life.reminders = LocalReminderScheduler(prefix: ReminderCategory.prefix, asksPermission: false)
        LifeNotificationHandler.shared.life = life
        LifeNotificationHandler.shared.install()
        _life = State(initialValue: life)
        // The watch can skip rest or end the workout; the iPhone stays the logger.
        WatchBridge.shared.onCommand = { command in
            switch command {
            case .skipRest: training.skipRest()
            case .end: training.end()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(training)
                .environment(kitchen)
                .environment(planner)
                .environment(routines)
                .environment(journal)
                .environment(battery)
                .environment(teas)
                .environment(life)
                .modelContainer(container)
                .tint(Palette.accent)
                .task {
                    model.reload()
                    life.start()
                    Self.clearRetiredReminders()
                    await model.start()
                    await Self.loadWorkouts(model: model, life: life)
                    life.refresh()
                    BackgroundRefresh.schedule(at: model.nextSettlement)
                }
                // While the app is on screen, read Apple Health every minute. Stops as soon as it isn't.
                .task(id: scenePhase == .active) {
                    guard scenePhase == .active else { return }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(60))
                        guard !Task.isCancelled else { return }
                        await model.syncHealth()
                    }
                }
                // Closes the day's rings straight away when Health data arrives.
                .onChange(of: model.lastHealthSync) {
                    life.refresh()
                    Task { await Self.loadWorkouts(model: model, life: life) }
                }
                // A finished gym session counts towards today's workouts straight away.
                .onChange(of: training.isActive) { life.trainingChanged() }
                // Midnight, the clocks changing or a new time zone: start the new day's plan even if the app stayed open.
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    life.refresh()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task {
                    journal.reload()
                    life.refresh()
                    await model.syncHealth()
                    life.refresh()
                }
            case .background:
                BackgroundRefresh.schedule(at: model.nextSettlement)
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await model.backgroundRefresh()
            await BackgroundRefresh.schedule(at: model.nextSettlement)
        }
    }
}

extension FitnessVaultApp {
    /// Workouts of every type from Apple Health for the last fortnight (for the 75 Hard workout count), and weigh-ins.
    @MainActor static func loadWorkouts(model: AppModel, life: LifeModel) async {
        let end = life.today
        let start = end.plus(-14)
        if let list = try? await model.health.workouts(from: start, through: end) {
            life.setHealthWorkouts(list, from: start, through: end)
        }
        // Weigh-ins from smart scales or the Health app, from a month before preparation began.
        let since = Timeline.prepStart.plus(-30).startDate(calendar: London.calendar)
        if let samples = try? await model.health.bodySamples(since: since) {
            life.setHealthBody(samples)
        }
    }

    /// The kitchen, teas and old routines no longer send reminders. Clears any still pending from before.
    @MainActor static func clearRetiredReminders() {
        for prefix in ["routine.", "teas.", "kitchen."] {
            LocalReminderScheduler(prefix: prefix).replace(with: [])
        }
    }
}

/// Best-effort background refresh near the settlement time. iOS decides whether and when it runs,
/// so settlement also runs whenever the app is opened after the settlement time.
enum BackgroundRefresh {
    static let identifier = "com.robking.FitnessVault.settlement"

    static func schedule(at date: Date) {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = date
        try? BGTaskScheduler.shared.submit(request)
    }
}
