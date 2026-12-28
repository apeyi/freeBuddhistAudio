import UIKit

/// "iPhone" or "iPad", for copy that names the device in the listener's hands.
@MainActor
enum ThisDevice {
    static let name = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
}
