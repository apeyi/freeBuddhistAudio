import Foundation

/// Asks FBA's `/meta` whether this version is still served, when the app opens and when it comes
/// back to the front. If `/meta` can't be reached, nothing is blocked and the next return to the
/// app asks again. The answer is not kept between launches. The rules are in `UpdateRules`.
/// Mirrors Android `UpdateChecker`.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    @Published private(set) var required = false

    private var lastCheckedAt: Date?
    private var checking = false

    private init() {}

    func appActive() async {
        let now = Date()
        guard !checking, UpdateRules.shouldCheck(lastCheckedAt: lastCheckedAt, now: now, blocked: required) else { return }
        checking = true
        defer { checking = false }

        var minimum: String?
        if let meta = try? await ServiceAPI.getMeta() {
            minimum = meta.minAppVersion.ios
            lastCheckedAt = now
        }
        #if DEBUG
        // Debug builds only: `-fbaMinVersion 99.0.0` stands in for the server's minimum.
        minimum = UserDefaults.standard.string(forKey: "fbaMinVersion") ?? minimum
        #endif
        let installed = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        let nowRequired = UpdateRules.isUpdateRequired(installed: installed, minimum: minimum)
        if required != nowRequired { required = nowRequired }
    }
}
