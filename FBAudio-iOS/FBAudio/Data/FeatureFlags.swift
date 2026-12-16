import Foundation

/// Compile-time switches for features that are built but waiting on a decision
/// or an account (see docs/spec-v1.0-pre-api.md). Keep in step with Android.
enum FeatureFlags {
    /// Log in with the FBA (Triratna) account; My FBA account header, history sync.
    static let auth = true

    /// Downloads require membership; Download buttons lead to Join when not a member.
    static let membershipGating = false

    /// Show the Order-only talks entry point for logged-in Order members.
    static let orderTalks = false

    /// Sync listening history and a few preferences with the listener's iCloud (`CloudSync`).
    /// iOS only. Off until the iCloud capability is enabled on the App ID and the key-value
    /// entitlement is in `project.yml` (steps in docs/TODO.md): the code is built and its
    /// rules are tested, but it has never run against iCloud.
    static let iCloudSync = false
}
