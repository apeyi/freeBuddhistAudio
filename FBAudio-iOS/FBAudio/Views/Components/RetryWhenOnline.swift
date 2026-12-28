import Network
import SwiftUI

/// Runs an action when the phone gets a connection back while the view is on screen.
/// Mirrors Android `RetryWhenOnline`.
private struct RetryWhenOnline: ViewModifier {
    let action: () -> Void
    @State private var monitor: NWPathMonitor?
    @State private var wasOffline = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                let monitor = NWPathMonitor()
                monitor.pathUpdateHandler = { path in
                    let online = path.status == .satisfied
                    Task { @MainActor in
                        // The present connection is reported straight away: that is no news.
                        if online && wasOffline { action() }
                        wasOffline = !online
                    }
                }
                monitor.start(queue: .main)
                self.monitor = monitor
            }
            .onDisappear {
                monitor?.cancel()
                monitor = nil
            }
    }
}

extension View {
    func retryWhenOnline(_ action: @escaping () -> Void) -> some View { modifier(RetryWhenOnline(action: action)) }
}

/// "Retry" on an error page: also tries again by itself when the connection is back.
struct RetryButton: View {
    let action: () -> Void
    var body: some View { Button("Retry", action: action).retryWhenOnline(action) }
}
