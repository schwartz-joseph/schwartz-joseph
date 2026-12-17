import SwiftUI
import SwiftData

@main
struct WODLogApp: App {
    init() {
        PhoneSession.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: [WorkoutLog.self, LiftEntry.self, CachedWOD.self, MetricEntry.self])
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            TodayView()
                .tabItem { Label("WOD", systemImage: "figure.strengthtraining.functional") }
            HistoryView()
                .tabItem { Label("History", systemImage: "list.bullet.rectangle") }
            PRsView()
                .tabItem { Label("PRs", systemImage: "trophy") }
            StatsView()
                .tabItem { Label("Progress", systemImage: "chart.xyaxis.line") }
            ToolsView()
                .tabItem { Label("Tools", systemImage: "wrench.and.screwdriver") }
        }
    }
}
