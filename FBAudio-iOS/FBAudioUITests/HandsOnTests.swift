import XCTest

/// Hands-on checks that need a running app. They tap through the real screens in a simulator,
/// against the live FBA API, and save a screenshot and the accessibility tree at every step:
/// into `FBA_UITEST_DIR` on the Mac that runs the simulator, and as attachments in the result
/// bundle. Run by `.github/workflows/ios-ui.yml` (scheme `FBAudioUITests`); they are not part of
/// the normal test scheme because they are slow and depend on the network.
///
/// iOS only: Android has the emulator on the development machine for the same checks.
final class HandsOnTests: XCTestCase {

    private static let outDir: URL = {
        let env = ProcessInfo.processInfo.environment
        let base = env["FBA_UITEST_DIR"] ?? ((env["SIMULATOR_HOST_HOME"] ?? NSTemporaryDirectory()) + "/fba-uitest")
        let url = URL(fileURLWithPath: base, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    private static var step = 0

    // MARK: - Talk playback

    /// A talk plays: the bar appears, the position moves, skip, next track and pause work, and
    /// the talk is waiting in the bar after the app is closed and opened again.
    @MainActor
    func test01TalkPlays() {
        start(["-fbaDeepLink", "fbaudio://talk/LOC7132"])
        guard expect(detailPlay, "Play button on the talk page", timeout: 45) else { return }
        snap("talk-page")
        detailPlay.tap()
        guard waitUntil("the Now Playing bar shows Pause", timeout: 60, { self.miniIsPlaying }) else { return }
        snap("playing-bar")
        // "Continue listening" is only for a talk waiting from last time, not one that is playing.
        if textContaining("Continue listening").exists { problem("the bar says Continue listening while the talk plays") }

        guard openPlayer() else { return }
        Thread.sleep(forTimeInterval: 3)
        snap("player")
        // The first seconds can go on buffering (a cold start on a slow line), so allow for it.
        let first = position
        _ = waitUntil("the position moves", timeout: 45) { self.position != first }
        note("position: \(first) -> \(position)")

        tap(button("Forward 30 seconds"), "Forward 30 seconds")
        Thread.sleep(forTimeInterval: 2)
        note("position after Forward 30: \(position)")
        tap(button("Back 15 seconds"), "Back 15 seconds")
        Thread.sleep(forTimeInterval: 2)
        note("position after Back 15: \(position)")

        if button("Next track").exists {
            tap(button("Next track"), "Next track")
            Thread.sleep(forTimeInterval: 4)
            snap("player-next-track")
            note("position on the next track: \(position)")
            tap(button("Previous track"), "Previous track")
            Thread.sleep(forTimeInterval: 3)
        }

        tap(button("Pause"), "Pause in the player")
        Thread.sleep(forTimeInterval: 2)
        let paused = position
        Thread.sleep(forTimeInterval: 4)
        note("position while paused: \(paused) -> \(position)")
        if paused != position { problem("the position moved while paused") }
        snap("player-paused")

        tap(button("More"), "More in the player")
        Thread.sleep(forTimeInterval: 2)
        snap("player-more")
        if button("Done").exists { button("Done").tap() }
        Thread.sleep(forTimeInterval: 1)
        tap(button("Close player"), "Close player")
        Thread.sleep(forTimeInterval: 2)
        snap("after-player")

        // Closed and opened again: the talk waits in the bar and carries on from its place.
        XCUIApplication().terminate()
        start([])
        guard expect(miniButton, "Now Playing bar after reopening the app", timeout: 30) else { return }
        Thread.sleep(forTimeInterval: 3)
        snap("reopened")
        miniButton.tap()
        guard waitUntil("playback resumes from the bar", timeout: 45, { self.miniIsPlaying }) else { return }
        guard openPlayer() else { return }
        Thread.sleep(forTimeInterval: 3)
        note("position after resuming: \(position)")
        snap("resumed-player")
        tap(button("Pause"), "Pause in the player")
    }

    /// Up next: the last track of a talk ends and the sheet offers the next talk of the series.
    @MainActor
    func test02UpNext() {
        start(["-fbaDeepLink", "fbaudio://talk/131"])
        guard expect(detailPlay, "Play button on the talk page", timeout: 45) else { return }
        snap("remastered-talk-page")
        detailPlay.tap()
        guard waitUntil("the Now Playing bar shows Pause", timeout: 60, { self.miniIsPlaying }) else { return }
        guard openPlayer() else { return }

        // To the last track, then to a few seconds before its end.
        let next = button("Next track")
        var hops = 0
        while next.exists && next.isEnabled && hops < 20 {
            next.tap()
            hops += 1
            Thread.sleep(forTimeInterval: 1.5)
        }
        note("tapped Next track \(hops) times")
        Thread.sleep(forTimeInterval: 8)
        snap("last-track")
        let bar = element("Playback position")
        guard expect(bar, "Playback position bar") else { return }
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.985, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 3)
        note("position after seeking near the end: \(position)")
        snap("near-the-end")

        guard expect(text("Up next"), "Up next sheet", timeout: 150) else { return }
        Thread.sleep(forTimeInterval: 1)
        snap("up-next")
        tap(button("Play now"), "Play now")
        Thread.sleep(forTimeInterval: 10)
        snap("after-play-now")
        if button("Close player").exists {
            note("player after Play now: position \(position)")
            if button("Pause").exists { button("Pause").tap() } else { problem("the next talk is not playing after Play now") }
        } else if miniButton.exists {
            note("bar after Play now: \(miniButton.label)")
            if miniIsPlaying { miniButton.tap() } else { problem("the next talk is not playing after Play now") }
        }
    }

    // MARK: - Podcasts

    /// A podcast's page: the Follow sheet, following in the app, and playing the latest episode.
    @MainActor
    func test03Podcast() {
        start(["-fbaRoute", "podcast:dharmabytes"])
        let follow = app.buttons.matching(NSPredicate(format: "label == 'Follow' OR label == 'Following'")).firstMatch
        guard expect(follow, "Follow button on the podcast page", timeout: 45) else { return }
        snap("podcast-page")
        note("follow button says: \(follow.label)")
        follow.tap()
        guard expect(textContaining("Follow in this app"), "Follow sheet") else { return }
        Thread.sleep(forTimeInterval: 1)
        snap("follow-sheet")
        let toggle = app.switches.firstMatch
        if expect(toggle, "Follow in this app switch") {
            note("switch before: \(String(describing: toggle.value))")
            flip(toggle)
            Thread.sleep(forTimeInterval: 1)
            // Still followed from an earlier run: that turned it off, so turn it on again.
            if toggle.value as? String == "0" { flip(toggle); Thread.sleep(forTimeInterval: 1) }
            note("switch after: \(String(describing: toggle.value))")
            snap("follow-sheet-switched")
        }
        tap(button("Done"), "Done on the Follow sheet")
        Thread.sleep(forTimeInterval: 2)
        note("follow button now says: \(follow.label)")
        snap("podcast-page-after-follow")

        tap(button("Play latest episode"), "Play latest episode")
        guard waitUntil("the episode plays in the bar", timeout: 60, { self.miniIsPlaying }) else { return }
        snap("episode-in-bar")
        guard openPlayer() else { return }
        Thread.sleep(forTimeInterval: 3)
        let first = position
        Thread.sleep(forTimeInterval: 5)
        note("episode position after 5 s: \(first) -> \(position)")
        if first == position { problem("the episode's position did not move in 5 seconds") }
        snap("episode-player")

        // One-track layout: speed and sleep timer sit beside the transport.
        if tap(buttonStarting("Playback speed"), "Playback speed") {
            Thread.sleep(forTimeInterval: 2)
            snap("speed-sheet")
            let faster = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '1.5'")).firstMatch
            if expect(faster, "1.5 speed option", timeout: 5) { faster.tap() }
            Thread.sleep(forTimeInterval: 2)
            note("speed button now: \(buttonStarting("Playback speed").label)")
        }
        if tap(buttonStarting("Sleep timer"), "Sleep timer") {
            Thread.sleep(forTimeInterval: 2)
            snap("sleep-sheet")
            let option = app.buttons.matching(NSPredicate(format: "label == '15 minutes'")).firstMatch
            if expect(option, "15 minutes option", timeout: 5) { option.tap() }
            Thread.sleep(forTimeInterval: 2)
            if app.navigationBars["Sleep timer"].exists { problem("the sleep timer sheet did not close") }
            snap("sleep-set")
        }
        if button("Pause").exists { button("Pause").tap() }
        tap(button("Close player"), "Close player")

        guard waitUntil("the player closed", timeout: 10, { !self.button("Close player").exists }) else { return }

        // Explore puts a followed podcast first; My FBA lists it.
        tab("My FBA").tap()
        Thread.sleep(forTimeInterval: 3)
        snap("myfba-with-followed-podcast")
    }

    // MARK: - Transcripts and Read aloud

    /// The reader: marked matches and the find bar, text size, and Read aloud with its own bar.
    @MainActor
    func test04ReaderAndReadAloud() {
        start(["-fbaRoute", "text:FBA165", "-fbaSearch", "protestant"])
        let readAloud = button("Read aloud")
        guard expect(readAloud, "Read aloud tool in the reader", timeout: 60) else { return }
        Thread.sleep(forTimeInterval: 2)
        snap("reader")

        // Text size first: the tools scroll away once the find bar moves on.
        if tap(element("Text size"), "Text size") {
            Thread.sleep(forTimeInterval: 2)
            snap("text-size-menu")
            let larger = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'large'")).firstMatch
            if larger.waitForExistence(timeout: 4) { larger.tap() } else {
                note("no 'large' option found; see the tree")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
            }
            Thread.sleep(forTimeInterval: 2)
            snap("reader-larger-text")
        }

        let count = app.staticTexts.matching(NSPredicate(format: "label MATCHES '^[0-9]+ of [0-9]+$'")).firstMatch
        if expect(count, "find bar count", timeout: 10) {
            note("find bar: \(count.label)")
            tap(button("Next match"), "Next match")
            Thread.sleep(forTimeInterval: 2)
            note("find bar after Next: \(count.label)")
            snap("reader-second-match")
            tap(button("Previous match"), "Previous match")
            Thread.sleep(forTimeInterval: 2)
            note("find bar after Previous: \(count.label)")
            tap(button("Done"), "Done on the find bar")
            Thread.sleep(forTimeInterval: 1)
            snap("reader-find-bar-closed")
        }
        // Back to the top, where the tools are.
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 1)

        guard tap(readAloud, "Read aloud") else { return }
        guard waitUntil("reading aloud starts", timeout: 30, { self.readingBarPause.exists }) else { return }
        Thread.sleep(forTimeInterval: 2)
        snap("reading-aloud")
        Thread.sleep(forTimeInterval: 12)
        snap("reading-aloud-12s-later")

        // The bar stays while browsing elsewhere.
        tab("Home").tap()
        Thread.sleep(forTimeInterval: 3)
        snap("reading-aloud-on-home")
        note("still reading on Home: \(readingBarPause.exists)")
        stopReadingAloud()
        snap("reading-stopped")
    }

    /// A talk's own transcript, opened from the talk page.
    @MainActor
    func test05TalkTranscript() {
        start(["-fbaDeepLink", "fbaudio://talk/131"])
        guard expect(detailPlay, "Play button on the talk page", timeout: 45) else { return }
        guard tap(button("Transcript"), "Transcript tool on the talk page") else { return }
        guard expect(button("Read aloud"), "the talk's transcript", timeout: 60) else { return }
        Thread.sleep(forTimeInterval: 2)
        snap("talk-transcript")
        if tap(button("Listen to the talk"), "Listen to the talk") {
            _ = waitUntil("the talk plays from its transcript", timeout: 60, { self.miniIsPlaying })
            snap("transcript-listening")
            // Read aloud and the talk pause each other.
            tap(button("Read aloud"), "Read aloud while the talk plays")
            _ = waitUntil("the talk pauses when reading aloud starts", timeout: 20, { self.miniButton.exists && !self.miniIsPlaying })
            snap("transcript-reading-talk-paused")
            // And the other way round: playing the talk pauses the reading.
            miniButton.tap()
            _ = waitUntil("reading aloud pauses when the talk plays", timeout: 20, { self.button("Carry on reading aloud").exists })
            snap("transcript-talk-playing-reading-paused")
            if miniIsPlaying { miniButton.tap() }
            stopReadingAloud()
        }
    }

    // MARK: - Search

    /// Typing a search, the four category chips, and the play circle on a result.
    @MainActor
    func test06Search() {
        start(["-fbaTab", "3"])
        let field = app.textFields.firstMatch
        guard expect(field, "search field", timeout: 30) else { return }
        snap("search-empty")
        field.tap()
        field.typeText("metta")
        Thread.sleep(forTimeInterval: 6)
        snap("search-audio")
        field.typeText("\n")
        Thread.sleep(forTimeInterval: 2)
        for chip in ["Speakers", "Transcripts", "Podcasts", "Audio"] {
            if tap(button(chip), "\(chip) chip") {
                Thread.sleep(forTimeInterval: 6)
                snap("search-\(chip.lowercased())")
            }
        }
        // The play circle plays in the bar without leaving the list.
        let circle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play ' AND identifier != 'miniPlayer.playPause'")).firstMatch
        if expect(circle, "a play circle on a result", timeout: 10) {
            note("tapping: \(circle.label)")
            circle.tap()
            _ = waitUntil("the result plays in the bar", timeout: 60, { self.miniIsPlaying })
            snap("search-result-playing")
            if miniIsPlaying { miniButton.tap() }
        }
    }

    // MARK: - Settings

    /// Settings: the autoplay switch and Talk languages.
    @MainActor
    func test07Settings() {
        start(["-fbaRoute", "settings"])
        let autoplay = app.switches.matching(NSPredicate(format: "label CONTAINS 'Play the next talk automatically'")).firstMatch
        guard expect(autoplay, "autoplay switch in Settings", timeout: 30) else { return }
        snap("settings")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        expect(button("Privacy policy"), "Privacy policy in Settings")
        snap("settings-about")
        app.swipeDown()
        Thread.sleep(forTimeInterval: 1)
        note("autoplay before: \(String(describing: autoplay.value))")
        flip(autoplay)
        Thread.sleep(forTimeInterval: 1)
        note("autoplay after: \(String(describing: autoplay.value))")
        snap("settings-autoplay-on")
        flip(autoplay)
        Thread.sleep(forTimeInterval: 1)
        note("autoplay back: \(String(describing: autoplay.value))")

        guard tap(element("Talk languages"), "Talk languages row") else { return }
        let german = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Deutsch'")).firstMatch
        guard expect(german, "Deutsch in Talk languages", timeout: 30) else { return }
        snap("talk-languages")
        german.tap()
        Thread.sleep(forTimeInterval: 1)
        note("Deutsch selected: \(german.isSelected)")
        snap("talk-languages-german-ticked")
        german.tap()
        Thread.sleep(forTimeInterval: 1)
        note("Deutsch selected after second tap: \(german.isSelected)")
        app.navigationBars.buttons.firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)
        snap("settings-after-languages")
    }

    // MARK: - Sign in

    /// Sign in opens FBA's login page in the system sheet. No password is typed here.
    @MainActor
    func test08SignInOpensTheLoginPage() {
        start(["-fbaTab", "4"])
        guard expect(button("Sign in"), "Sign in on My FBA", timeout: 30) else { return }
        snap("myfba-signed-out")
        button("Sign in").tap()
        guard expect(text("Your Triratna account"), "sign-in sheet") else { return }
        Thread.sleep(forTimeInterval: 1)
        snap("sign-in-sheet")
        guard tap(app.buttons["signIn.start"], "Sign in on the sheet") else { return }

        // iOS asks before handing over to the website.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Continue"]
        if allow.waitForExistence(timeout: 15) {
            snap("sign-in-ios-question", tree: false)
            allow.tap()
        } else {
            note("no 'Continue' question from iOS")
            snap("sign-in-no-question")
            let detail = app.staticTexts["signIn.detail"]
            if detail.exists { note("sign-in detail: \(detail.label)") }
            // A simulator build that Apple has not signed is never linked to the website, so iOS
            // refuses the sheet. All that can be checked here is that the app says so.
            if detail.exists, detail.label.contains("not associated with domain") {
                _ = expect(textContaining("Signing in isn't ready"), "a refused sign-in sheet shows a message", timeout: 5)
                note("SKIPPED: the login page itself needs a build signed by Apple")
                return
            }
        }
        let page = app.webViews.firstMatch
        if page.waitForExistence(timeout: 30) {
            Thread.sleep(forTimeInterval: 8)
            snap("fba-login-page")
            note("login page: \(app.webViews.textFields.count) text fields, \(app.webViews.secureTextFields.count) password fields")
        } else {
            problem("FBA's login page did not open")
        }
        // Close the browser sheet: its cross is the button named "Close" (the app's own sheet
        // underneath has a "Cancel" too, so a label will not do).
        let close = app.buttons["Close"]
        if close.exists { close.tap() } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.125)).tap()
        }
        Thread.sleep(forTimeInterval: 3)
        snap("after-cancelling-sign-in")
    }

    // MARK: - Downloads

    /// Download a talk, see it under Downloads, and play the downloaded copy.
    @MainActor
    func test09Download() {
        start(["-fbaDeepLink", "fbaudio://talk/LOC7132"])
        guard expect(detailPlay, "Play button on the talk page", timeout: 45) else { return }
        let saved = button("Downloaded. Remove download")
        if !saved.exists {
            guard tap(button("Download"), "Download tool") else { return }
            Thread.sleep(forTimeInterval: 4)
            snap("downloading")
            guard expect(saved, "download finished", timeout: 300) else { return }
        }
        snap("downloaded")
        detailPlay.tap()
        guard waitUntil("the downloaded talk plays", timeout: 45, { self.miniIsPlaying }) else { return }
        guard openPlayer() else { return }
        Thread.sleep(forTimeInterval: 3)
        note("'Playing the downloaded version' shown: \(text("Playing the downloaded version").exists)")
        snap("player-downloaded-version")
        if button("Pause").exists { button("Pause").tap() }
        tap(button("Close player"), "Close player")
        Thread.sleep(forTimeInterval: 3)

        tab("My FBA").tap()
        guard waitUntil("My FBA tab is selected", timeout: 10, { self.tab("My FBA").isSelected }) else { return }
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        snap("myfba-library")
        guard tap(buttonStarting("Downloads"), "Downloads row on My FBA") else { return }
        guard expect(app.navigationBars["Downloads"], "Downloads screen", timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 2)
        snap("downloads-screen")
    }

    /// The player closes whatever shape its picture has. Portraits stick out above their frame, and
    /// the hidden part used to lie over the close button and take its taps (wide screens, Dec 2026).
    @MainActor
    func test12PlayerClosesWithAPortrait() {
        for link in ["fbaudio://talk/LOC7132", "fbaudio://talk/131"] {
            start(["-fbaDeepLink", link])
            guard expect(detailPlay, "Play button on \(link)", timeout: 45) else { return }
            detailPlay.tap()
            guard waitUntil("it plays", timeout: 60, { self.miniIsPlaying }), openPlayer() else { return }
            Thread.sleep(forTimeInterval: 2)
            tap(button("Close player"), "Close player")
            guard waitUntil("the player closed", timeout: 10, { !self.button("Close player").exists }) else { return }
            if miniButton.exists { miniButton.tap() }
        }
    }

    // MARK: - Update screen

    /// A minimum version above this one (debug builds only) puts the update screen in the app's place.
    @MainActor
    func test11UpdateScreen() {
        start(["-fbaMinVersion", "99.0.0"])
        guard expect(text("Please update the app"), "update screen", timeout: 45) else { return }
        guard expect(button("Update"), "Update button") else { return }
        Thread.sleep(forTimeInterval: 1)
        if tab("Explore").exists { problem("the tab bar is still there behind the update screen") }
        snap("update-screen")
        button("Update").tap()
        Thread.sleep(forTimeInterval: 6)
        snap("update-tapped")
    }

    // MARK: - Browsing

    /// The list of all series: every sort chip puts the list in its order.
    @MainActor
    func test13SeriesListSorts() {
        start([])
        // "Series" is also a button on the Sangharakshita card; the Collections tile comes after it.
        var tile: XCUIElement? {
            let all = app.buttons.matching(NSPredicate(format: "label == 'Series'")).allElementsBoundByIndex
            return all.last { $0.isHittable && $0.frame.minY > app.frame.height * 0.2 && $0.frame.maxY < app.frame.height * 0.8 }
        }
        guard expect(button("People"), "the Collections tiles on Home", timeout: 45) else { return }
        var swipes = 0
        while !(button("People").isHittable && tile != nil) && swipes < 8 { app.swipeUp(velocity: .slow); swipes += 1 }
        guard let found = tile else { problem("the Series tile is not in reach"); return }
        found.tap()
        guard expect(button("Newest"), "sort chips on the series list", timeout: 30) else { return }
        snap("series-a-to-z")
        func firstRow() -> String { textContaining("Series · ").label }
        let start = firstRow()
        for chip in ["Newest", "Oldest", "Speaker"] {
            tap(button(chip), chip)
            guard waitUntil("the list is back, by \(chip)", timeout: 30, {
                self.button(chip).exists && self.button(chip).isSelected && self.textContaining("Series · ").exists
            }) else { return }
            note("first row by \(chip): \(firstRow())")
            if firstRow() == start { problem("\(chip) did not change the first row") }
            snap("series-\(chip.lowercased())")
        }
    }

    /// Home, Explore, a series page and its tabs: a scroll through with screenshots.
    @MainActor
    func test10Browse() {
        start([])
        guard expect(tab("Explore"), "tab bar", timeout: 30) else { return }
        Thread.sleep(forTimeInterval: 6)
        snap("home")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 2)
        snap("home-2", tree: false)
        app.swipeUp()
        Thread.sleep(forTimeInterval: 2)
        snap("home-3", tree: false)

        tab("Explore").tap()
        Thread.sleep(forTimeInterval: 8)
        snap("explore")
        for page in 2...6 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 2)
            snap("explore-\(page)", tree: page == 2)
        }

        XCUIApplication().terminate()
        start(["-fbaDeepLink", "fbaudio://series/X16"])
        let talksTab = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Talks ('")).firstMatch
        if expect(button("More options"), "series page", timeout: 45) {
            Thread.sleep(forTimeInterval: 2)
            snap("series")
            button("More options").tap()
            Thread.sleep(forTimeInterval: 2)
            snap("series-more-dialog")
            if button("Cancel").exists { button("Cancel").tap() } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
            }
            Thread.sleep(forTimeInterval: 1)
            app.swipeUp()
            Thread.sleep(forTimeInterval: 2)
            snap("series-talks")
            note("series has a Talks tab: \(talksTab.exists)")
        }

        // A talk page's More dialog.
        XCUIApplication().terminate()
        start(["-fbaDeepLink", "fbaudio://talk/131"])
        if expect(button("More options"), "More on the talk page", timeout: 45) {
            button("More options").tap()
            Thread.sleep(forTimeInterval: 2)
            snap("talk-more-dialog")
            // On iOS 26 the dialog is a popover with no Cancel: a tap on the picture closes it.
            if button("Cancel").exists { button("Cancel").tap() } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
            }
            Thread.sleep(forTimeInterval: 1)
            // The tabs sit below the fold: bring them up before tapping.
            let related = button("Related talks")
            for _ in 0..<4 where !(related.exists && related.isHittable) {
                app.swipeUp(velocity: .slow)
                Thread.sleep(forTimeInterval: 1)
            }
            if tap(related, "Related talks tab") {
                Thread.sleep(forTimeInterval: 4)
                snap("talk-related")
            }
        }
    }
}

// MARK: - Helpers

@MainActor
private extension HandsOnTests {

    var app: XCUIApplication { XCUIApplication() }

    func start(_ arguments: [String]) {
        let fresh = XCUIApplication()
        fresh.launchArguments = ["-fbaAccent", "fbaChestnut"] + arguments
        fresh.launch()
        note("launched: \(arguments.joined(separator: " "))")
    }

    /// "-[HandsOnTests test01TalkPlays]" → "test01TalkPlays".
    var shortName: String {
        let full = name
        guard let space = full.lastIndex(of: " ") else { return full }
        return String(full[full.index(after: space)...]).replacingOccurrences(of: "]", with: "")
    }

    func note(_ message: String) {
        let line = "UISTEP [\(shortName)] \(message)\n"
        print(line, terminator: "")
        let file = Self.outDir.appendingPathComponent("log.txt")
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            handle.closeFile()
        } else {
            try? Data(line.utf8).write(to: file)
        }
    }

    /// A screenshot of the whole screen, and (unless `tree` is false) the app's accessibility tree.
    func snap(_ label: String, tree: Bool = true) {
        Self.step += 1
        let base = String(format: "%03d-", Self.step) + shortName + "-" + label
        let shot = XCUIScreen.main.screenshot()
        try? shot.pngRepresentation.write(to: Self.outDir.appendingPathComponent(base + ".png"))
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = base
        attachment.lifetime = .keepAlways
        add(attachment)
        if tree {
            try? app.debugDescription.write(to: Self.outDir.appendingPathComponent(base + ".txt"),
                                            atomically: true, encoding: .utf8)
        }
        note("snap \(base)")
    }

    func problem(_ message: String) {
        note("PROBLEM: \(message)")
        snap("PROBLEM")
        XCTFail(message)
    }

    // Lookups by the label a listener would hear.

    func element(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// One of the app's tabs. iPhones have a tab bar at the bottom; iPads (iOS 18 and later) show
    /// the tabs as plain buttons at the top.
    func tab(_ label: String) -> XCUIElement {
        app.tabBars.firstMatch.exists ? app.tabBars.buttons[label] : app.buttons[label].firstMatch
    }

    func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'miniPlayer.playPause'", label)).firstMatch
    }

    func buttonStarting(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    func text(_ label: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    func textContaining(_ part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    /// The talk page's main button: "Play" or "Resume" (its symbol may add a word to the label).
    var detailPlay: XCUIElement {
        app.buttons.matching(NSPredicate(
            format: "label MATCHES[c] '^((play|resume)(, )?)+$' AND identifier != 'miniPlayer.playPause'")).firstMatch
    }

    var miniButton: XCUIElement { app.buttons["miniPlayer.playPause"] }

    var miniIsPlaying: Bool {
        let button = miniButton
        return button.exists && button.label.lowercased().contains("pause")
    }

    /// The player's "Playback position" value, such as "1:05".
    var position: String {
        let bar = element("Playback position")
        guard bar.exists else { return "(no position bar)" }
        return (bar.value as? String) ?? "(no value)"
    }

    /// The pause button on the Read aloud bar (the reader's own tool has the same label).
    var readingBarPause: XCUIElement { button("Pause reading aloud") }

    /// The bar's Stop button only shows while the reading is paused.
    func stopReadingAloud() {
        if readingBarPause.exists {
            let pauses = app.buttons.matching(NSPredicate(format: "label == 'Pause reading aloud'")).allElementsBoundByIndex
            (pauses.last(where: { $0.isHittable }) ?? readingBarPause).tap()
            Thread.sleep(forTimeInterval: 2)
            snap("reading-paused")
        }
        tap(button("Stop reading aloud"), "Stop reading aloud", timeout: 10)
        Thread.sleep(forTimeInterval: 2)
        note("Read aloud bar gone after Stop: \(!button("Stop reading aloud").exists && !button("Carry on reading aloud").exists)")
    }

    func openPlayer() -> Bool {
        guard tap(app.staticTexts["miniPlayer.title"], "the Now Playing bar") else { return false }
        return expect(button("Close player"), "full-screen player", timeout: 15)
    }

    /// A SwiftUI switch only changes when the switch itself is tapped, not the middle of its row.
    func flip(_ toggle: XCUIElement) {
        let inner = toggle.switches.firstMatch
        if inner.exists { inner.tap() } else {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
    }

    @discardableResult
    func expect(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 20) -> Bool {
        if element.waitForExistence(timeout: timeout) {
            note("ok: \(what)")
            return true
        }
        problem("\(what): not found within \(Int(timeout)) s")
        return false
    }

    @discardableResult
    func tap(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 20) -> Bool {
        guard expect(element, what, timeout: timeout) else { return false }
        if element.isHittable {
            element.tap()
        } else {
            note("\(what) is not hittable; tapping its centre")
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        return true
    }

    func waitUntil(_ what: String, timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() {
                note("ok: \(what)")
                return true
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        problem("\(what): not within \(Int(timeout)) s")
        return false
    }
}
