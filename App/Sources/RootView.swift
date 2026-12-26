import SwiftUI

struct RootView: View {
    enum Tab: String { case home, trips, settings }
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @State private var tab = Tab.home

    var body: some View {
        TabView(selection: $tab) {
            HomeView().tabItem { Label("Home", systemImage: "car.side.fill") }.tag(Tab.home)
            TripsView().tabItem { Label("Trips", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }.tag(Tab.trips)
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag(Tab.settings)
        }
        .font(.app(.body))
        .onAppear {
            appearance.apply()
            #if DEBUG
            if let first = Demo.tab { tab = first }
            #endif
        }
        #if DEBUG
        .task {
            if Demo.intent == "start" { _ = try? await StartTripIntent().perform() }
            if Demo.intent == "end" { Services.shared.recorder.end(.manual) }     // at once, without the 3 minutes
        }
        #endif
        .onChange(of: appearance) { _, new in new.apply() }
    }
}
