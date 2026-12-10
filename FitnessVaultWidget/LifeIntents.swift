import AppIntents
import SwiftData
import WidgetKit

/// The widget's own handle on the shared Life store (the same file the app uses, in the App Group).
@MainActor
enum WidgetLifeStore {
    static let container = LifePersistence.makeContainer()
}

/// Ticks a one-tap habit from the widget.
struct CompleteHabitIntent: AppIntent {
    static var title: LocalizedStringResource = "Tick a 75 Hard habit"
    static var isDiscoverable = false

    @Parameter(title: "Habit")
    var habitID: String

    init() {}

    init(habitID: String) {
        self.habitID = habitID
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        LifeWidgetActions.complete(habitID, in: WidgetLifeStore.container)
        WidgetCenter.shared.reloadTimelines(ofKind: LifeWidgetSnapshot.kind)
        return .result()
    }
}

/// Adds water from the widget.
struct AddWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Add water"
    static var isDiscoverable = false

    @Parameter(title: "Millilitres", default: 500)
    var millilitres: Int

    init() {}

    init(millilitres: Int) {
        self.millilitres = millilitres
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        LifeWidgetActions.addWater(Double(millilitres), in: WidgetLifeStore.container)
        WidgetCenter.shared.reloadTimelines(ofKind: LifeWidgetSnapshot.kind)
        return .result()
    }
}
