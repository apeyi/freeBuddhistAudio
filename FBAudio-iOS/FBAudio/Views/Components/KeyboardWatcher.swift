import SwiftUI
import UIKit

/// Whether the on-screen keyboard is up. The Now Playing and Read aloud bars step aside while
/// someone types, so there is room for the results. Android's bottom bar sits behind its keyboard.
@MainActor
final class KeyboardWatcher: ObservableObject {
    static let shared = KeyboardWatcher()
    @Published private(set) var isUp = false

    private init() {
        for (name, up) in [(UIResponder.keyboardWillShowNotification, true), (UIResponder.keyboardWillHideNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.isUp = up }
            }
        }
    }
}
