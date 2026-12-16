import SwiftUI

@main
struct FBAudioApp: App {
    @StateObject private var player = AudioPlayer.shared
    @StateObject private var accentClock = AccentClock()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        ApiConfig.install()   // base URL + X-FBA-Client / X-FBA-App-Version headers
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(player)
                .fbaHourlyTheme(accentClock.accent)
                // FBA's anonymous counts: an install, and one "in use" per calendar month.
                .task { await UsageTracker.shared.appActive() }
                .task { CloudSync.shared.start() }
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        Task { await UsageTracker.shared.appActive() }
                        CloudSync.shared.start()
                    } else if phase == .background {
                        CloudSync.shared.flush()
                    }
                }
        }
    }
}
