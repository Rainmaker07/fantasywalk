import SwiftUI

@main
struct FantasywalkApp: App {
    @State private var store = AppStore()
    @State private var artwork = Artwork()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(artwork)
                .preferredColorScheme(.dark)
                .tint(.gold)
        }
    }
}

struct RootView: View {
    enum Page: String { case walk, map, journeys, settings }
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var page = Page(rawValue: UserDefaults.standard.string(forKey: "demoTab") ?? "") ?? .walk

    var body: some View {
        @Bindable var store = store
        if store.saved.onboarded {
            TabView(selection: $page) {
                Tab("Walk", systemImage: "figure.walk", value: Page.walk) { WalkView() }
                Tab("Map", systemImage: "map", value: Page.map) { MapView() }
                Tab("Journeys", systemImage: "safari", value: Page.journeys) { JourneysView() }
                Tab("Settings", systemImage: "gearshape", value: Page.settings) { SettingsView() }
            }
            .tabBarMinimizeBehavior(.onScrollDown)
            .task { await store.watch() }
            .task { showDemoArrival() }
            .onChange(of: phase) { _, new in
                if new == .active { Task { await store.refresh() } }
            }
            .fullScreenCover(item: $store.arrival, onDismiss: { store.showNextArrival() }) { ArrivalView(arrival: $0) }
        } else {
            OnboardingView()
        }
    }

    private func showDemoArrival() {
        guard store.demo != nil, UserDefaults.standard.bool(forKey: "demoArrival") else { return }
        store.arrival = Arrival(journey: Journey.with(id: store.current), stopIndex: 4)
    }
}
