import SwiftUI

/// Four tabs: Today (the daily plan), Train, Progress and Life (the Life Reset projects). Settings sits in the toolbar.
/// The money vault, the kitchen and the calendar planner are no longer shown; their data is kept.
struct RootView: View {
    @State private var showingSettings = false

    var body: some View {
        TabView {
            TodayView(showingSettings: $showingSettings)
                .tabItem { Label("Today", systemImage: "checklist") }
            GymView(showingSettings: $showingSettings)
                .tabItem { Label("Train", systemImage: "figure.strengthtraining.traditional") }
            TransformationProgressView(showingSettings: $showingSettings)
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
            LifeView(showingSettings: $showingSettings)
                .tabItem { Label("Life", systemImage: "house") }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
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
