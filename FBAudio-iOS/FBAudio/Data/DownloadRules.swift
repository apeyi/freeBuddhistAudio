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

    /// The name a talk's details are kept under, next to its audio.
    static func detailsFileName(_ safeCatNum: String) -> String { "\(safeCatNum)_details.json" }

    /// Downloads made before their details were kept with them: the (sanitized) catalogue
    /// numbers that have a file in the downloads folder and details in the cache only.
    static func missingDetails(downloadFiles: [String], cacheFiles: [String]) -> [String] {
        let files = Set(downloadFiles)
        let cached = Set(cacheFiles)
        let downloaded = Set(downloadFiles.compactMap { name -> String? in
            for ending in ["_track0.mp3", "_transcript.txt"] where name.hasSuffix(ending) {
                return String(name.dropLast(ending.count))
            }
            return nil
        })
        return downloaded.filter { !files.contains(detailsFileName($0)) && cached.contains("\($0).json") }.sorted()
    }
}
