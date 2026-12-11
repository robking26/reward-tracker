import Foundation
import Observation

/// Where the app should be showing: changed by tabs, widget links and notification taps.
@MainActor
@Observable
final class AppRouter {
    enum Tab: String, Hashable {
        case today, train, progress, points, life
    }

    enum Sheet: String, Identifiable {
        case reflection, weeklyReview, weighIn

        var id: String { rawValue }
    }

    static let shared = AppRouter()

    var tab: Tab = .today
    var sheet: Sheet?

    /// `seventyfivehard://today`, `…/train`, `…/progress`, `…/life`, `…/journal`, `…/review`, `…/weigh-in`.
    func open(_ url: URL) {
        guard url.scheme == "seventyfivehard" else { return }
        switch url.host ?? "" {
        case "train": tab = .train
        case "progress": tab = .progress
        case "life": tab = .life
        case "journal":
            tab = .today
            sheet = .reflection
        case "review":
            tab = .progress
            sheet = .weeklyReview
        case "weigh-in":
            tab = .progress
            sheet = .weighIn
        default: tab = .today
        }
    }
}
