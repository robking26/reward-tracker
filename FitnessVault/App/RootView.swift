import SwiftUI

/// Five tabs: Today (the daily plan), Train, Progress, Points (a Vitality points calendar) and Life (the Life Reset projects). Settings sits in the toolbar.
/// The money vault, the kitchen and the calendar planner are no longer shown; their data is kept.
struct RootView: View {
    @State private var showingSettings = false
    @State private var router = AppRouter.shared
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system

    var body: some View {
        TabView(selection: $router.tab) {
            TodayView(showingSettings: $showingSettings)
                .tabItem { Label("Today", systemImage: "checklist") }
                .tag(AppRouter.Tab.today)
            GymView(showingSettings: $showingSettings)
                .tabItem { Label("Train", systemImage: "figure.strengthtraining.traditional") }
                .tag(AppRouter.Tab.train)
            TransformationProgressView(showingSettings: $showingSettings)
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(AppRouter.Tab.progress)
            PointsCalendarView(showingSettings: $showingSettings)
                .tabItem { Label("Points", systemImage: "calendar") }
                .tag(AppRouter.Tab.points)
            LifeView(showingSettings: $showingSettings)
                .tabItem { Label("Life", systemImage: "house") }
                .tag(AppRouter.Tab.life)
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .sheet(item: $router.sheet) { sheet in
            NavigationStack {
                switch sheet {
                case .reflection: ReflectionComposer()
                case .weeklyReview: WeeklyReviewView()
                case .weighIn: WeighInSheet()
                }
            }
            .presentationBackground(Palette.background)
        }
        .onOpenURL { router.open($0) }
        .preferredColorScheme(appearance.scheme)
    }
}

/// Opens Settings from the dashboard.
struct SettingsToolbarButton: View {
    @Binding var isPresented: Bool

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Image(systemName: "gearshape")
                .foregroundStyle(Palette.textSecondary)
        }
        .accessibilityLabel("Settings")
    }
}

#if DEBUG
#Preview {
    RootView()
        .environment(PreviewFixtures.model())
        .environment(PreviewFixtures.training())
        .environment(PreviewFixtures.kitchen())
        .environment(PreviewFixtures.planner())
        .environment(PreviewFixtures.routines())
        .environment(PreviewFixtures.journal())
        .environment(PreviewFixtures.battery())
        .environment(PreviewFixtures.teas())
        .environment(LifeModel(container: LifePersistence.makeContainer(inMemory: true), isLive: false))
        .preferredColorScheme(.dark)
}
#endif
