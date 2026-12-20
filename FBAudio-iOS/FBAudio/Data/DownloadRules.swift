import Foundation

/// Pure rules about download records. Mirrors Android `DownloadRules`.
enum DownloadRules {

    /// One finished download as the rule sees it.
    struct Finished: Equatable {
        let catNum: String
        /// The file that must be on the phone for the download to count: the first track, or
        /// the transcript for a transcript-only download.
        let requiredFile: String
    }

    /// Finished downloads whose file is no longer on the phone. A restore from a backup brings
    /// the records back but not the audio (it is left out of backups), and such a record would
    /// otherwise say "downloaded" for a talk that can only be streamed.
    static func orphaned(_ finished: [Finished], exists: (String) -> Bool) -> [String] {
        finished.filter { !exists($0.requiredFile) }.map(\.catNum)
    }
}
