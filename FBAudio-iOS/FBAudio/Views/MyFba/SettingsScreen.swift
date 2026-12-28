import SwiftUI

/// Settings (SPEC "Settings"): Playback (Play the next talk automatically, Download over Wi-Fi
/// only), Talks (Talk languages), Listening history (Clear listening history), Storage (Downloads,
/// Remove all downloads) and About (Contact support, Privacy policy, Version). No remastered setting: the switch
/// is on each remastered talk. Mirrors Android `SettingsScreen`.
struct SettingsScreen: View {
    var onDownloadsClick: () -> Void = {}
    var onContactSupport: () -> Void = {}
    var onTalkLanguagesClick: () -> Void = {}

    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var auth = AuthRepository.shared
    @ObservedObject private var downloadManager = DownloadManager.shared
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var player: AudioPlayer
    @State private var clearHistory = false
    @State private var removeDownloads = false
    /// The site's talk languages, for the names on the Talk languages row.
    @State private var languages: [V2Catalogue.LanguageEntry] = []

    private var completed: [DownloadManager.DownloadState] {
        downloadManager.downloads.values.filter { $0.status == .complete && !$0.transcriptOnly }
    }
    private var bytes: Int64 { completed.reduce(0) { $0 + $1.totalBytes } }
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    /// "English", "English, Deutsch", "3 languages" or "All languages".
    private var languagesSummary: String {
        var names: [String: String] = [:]
        for language in languages {
            names[language.code] = TalkLanguages.label(code: language.code, name: language.name, nativeName: language.nativeName)
        }
        return TalkLanguages.summary(settings.talkLanguages, names: names)
    }

    private var historyFootnote: String {
        guard FeatureFlags.iCloudSync else {
            return "Removes the talks you've played and your place in them from this \(ThisDevice.name)."
        }
        return "When on, your listening history, talk languages, autoplay choice, followed podcasts and "
            + "remastered choices are kept in your own iCloud, so they follow you to your other Apple devices. "
            + "Clearing removes the talks you've played and your place in them from this \(ThisDevice.name) and iCloud."
    }

    var body: some View {
        Form {
            Section {
                Toggle("Play the next talk automatically", isOn: $settings.autoplayNext)
            } header: { Text("Playback") } footer: {
                Text("When on, the Up next sheet starts the next talk 10 seconds after a talk ends.")
            }

            Section {
                Toggle("Download over Wi-Fi only", isOn: $settings.wifiOnlyDownloads)
            } footer: {
                Text("Downloads wait for Wi-Fi, so they don't use mobile data.")
            }

            Section("Talks") {
                Button(action: onTalkLanguagesClick) {
                    HStack {
                        Text("Talk languages").foregroundStyle(FbaColors.black)
                        Spacer()
                        Text(languagesSummary).foregroundStyle(FbaColors.meta)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(FbaColors.grey500)
                            .accessibilityHidden(true)
                    }
                }
            }

            Section {
                if FeatureFlags.iCloudSync {
                    Toggle("Sync with iCloud", isOn: $settings.iCloudSync)
                }
                Button("Clear listening history", role: .destructive) { clearHistory = true }
            } header: { Text("Listening history") } footer: {
                Text(historyFootnote)
            }

            Section("Storage") {
                Button(action: onDownloadsClick) {
                    LabeledContent("Downloads", value: MyFbaRules.formatBytes(bytes))
                }
                .foregroundStyle(FbaColors.black)
                if !completed.isEmpty {
                    Button("Remove all downloads", role: .destructive) { removeDownloads = true }
                }
            }

            Section("About") {
                Button("Contact support", action: onContactSupport).foregroundStyle(FbaColors.black)
                Button("Privacy policy") { openURL(privacyURL) }.foregroundStyle(FbaColors.black)
                LabeledContent("Version", value: version)
            }
        }
        .miniPlayerClearance()
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .task { languages = await ContentRepository.shared.getLanguages() }
        // Action sheet (SPEC): clear on this iPhone; when signed in, also from the FBA account; Cancel.
        .confirmationDialog("Clear listening history?", isPresented: $clearHistory, titleVisibility: .visible) {
            Button(FeatureFlags.iCloudSync ? "Clear on this \(ThisDevice.name) and iCloud" : "Clear on this \(ThisDevice.name)", role: .destructive) {
                clear(alsoAccount: false)
            }
            if auth.state.loggedIn {
                Button("Also clear from my FBA account", role: .destructive) { clear(alsoAccount: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        .alert("Remove all downloads?", isPresented: $removeDownloads) {
            Button("Remove", role: .destructive) { downloadManager.deleteAllDownloads() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(MyFbaRules.downloadsSummary(count: completed.count, bytes: bytes)) will be removed from this \(ThisDevice.name). You can download them again at any time.")
        }
    }

    private func clear(alsoAccount: Bool) {
        PersistenceManager.shared.clearRecentlyListened()
        CloudSync.shared.clearHistory()
        // A talk waiting in the Now Playing bar goes too; one that is playing carries on.
        if !player.isPlaying { player.dismissNowPlaying() }
        // The account forgets the whole history and every saved position, for good.
        if alsoAccount { Task { await HistoryRepository.shared.clearAccountHistory() } }
    }
}

/// Settings, Talk languages: the site's languages with ticks; several can be ticked, and none
/// ticked means every language. The app itself stays in English. Mirrors Android `TalkLanguagesPage`.
struct TalkLanguagesScreen: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var languages: [V2Catalogue.LanguageEntry] = []
    @Environment(\.pageColors) private var page

    private var footnote: String {
        settings.talkLanguages.isEmpty
            ? "Nothing ticked, so talks in every language appear. The app itself stays in English."
            : "Tick as many as you like. The app itself stays in English."
    }

    var body: some View {
        List {
            Section {
                ForEach(languages, id: \.code) { language in row(language) }
            } header: {
                Text("Talks in these languages appear in New on FBA, Popular and your search results. You can still browse any language from Explore.")
                    .textCase(nil)
            } footer: {
                Text(footnote)
            }
        }
        .listStyle(.insetGrouped)
        .miniPlayerClearance()
        .navigationTitle("Talk languages")
        .navigationBarTitleDisplayMode(.large)
        .task { languages = Self.ordered(await ContentRepository.shared.getLanguages()) }
    }

    private func row(_ language: V2Catalogue.LanguageEntry) -> some View {
        let ticked = settings.talkLanguages.contains(language.code)
        return Button { toggle(language.code) } label: {
            HStack {
                Text(TalkLanguages.label(code: language.code, name: language.name, nativeName: language.nativeName))
                    .foregroundStyle(FbaColors.black)
                Spacer()
                if ticked { Image(systemName: "checkmark").foregroundStyle(page.deep) }
            }
        }
        .accessibilityAddTraits(ticked ? .isSelected : [])
    }

    private func toggle(_ code: String) {
        settings.talkLanguages = TalkLanguages.toggle(settings.talkLanguages, code)
        // The site lists are fetched again for the new choice.
        ContentRepository.shared.invalidateMemo()
    }

    /// The site's languages in the design's order.
    static func ordered(_ all: [V2Catalogue.LanguageEntry]) -> [V2Catalogue.LanguageEntry] {
        let order = TalkLanguages.sort(all.map { $0.code })
        return all.sorted { a, b in
            (order.firstIndex(of: a.code) ?? order.count) < (order.firstIndex(of: b.code) ?? order.count)
        }
    }
}
