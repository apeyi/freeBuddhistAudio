# FBAudio Project

A mobile app for the [Free Buddhist Audio](https://www.freebuddhistaudio.com/) archive — Android (Kotlin/Jetpack Compose) and iOS (SwiftUI). Provides streaming and offline playback of dharma talks, with hardcoded data for Sangharakshita talks so they work offline (the Mitra Study JSON is still bundled but no longer surfaced).

## Repo Structure (Monorepo)

```
/workspace/
├── FBAudio-Android/   — Android app (Kotlin/Jetpack Compose)
├── FBAudio-iOS/       — iOS app (SwiftUI, uses XcodeGen)
├── fbaudio-shared/    — Shared JSON data + images (both platforms read from here)
├── codemagic.yaml     — Codemagic CI config for iOS builds
└── .github/workflows/ — GitHub Actions for Android + iOS CI
```

## Shared Data (`fbaudio-shared/`)

- `sangharakshita.json` — 340 talks, 23 series
- `mitra_study.json` — 22 modules, 76 talks
- `images/` — sangharakshita.jpg, fba_logo.jpg
- `tile-icons/` — the white icons on the generated tiles (SVG) and `icons.json` (family, opacity, scale, centre)
- `tile-icons-private/` — gitignored: more icons whose licence forbids a public repo. **Never commit them or their path data.** Used when the folder is there at build time; everything works without it. TestFlight builds get them from a Codemagic secret (`TILE_ICONS_B64`, group `tile_icons`) and stop if it is missing

Android reads these at **build time** via a Gradle codegen task (`buildSrc/GenerateSharedData.kt`) that generates Kotlin source files and copies images into drawable resources.

iOS bundles the `fbaudio-shared/` folder as a resource directory and parses JSON at runtime via `SharedDataLoader.swift`.

## Development conventions

**Apply every change to both platforms.** This is a dual-platform app — Android
(`FBAudio-Android/`) and iOS (`FBAudio-iOS/`) are meant to stay at feature
parity. Any fix, feature, or behaviour change to one platform should be made to
the other in the same change, unless it's genuinely platform-specific (and then
say why). Recent examples done on both: the NaN slider/progress guard
(`safeFraction`), playback-error auto-retry, and the `PlaybackMath` extraction.

**Write tests as part of the work, not after.** When fixing a bug or adding
logic, ask "is there a pure function at the core?" — if so, add a unit test for
it. Pure logic lives in testable units on purpose:
- Android: JVM unit tests in `FBAudio-Android/app/src/test/java/com/dharmachakra/fba_android/`,
  run with `./gradlew testDebugUnitTest`. See `HelpersTest`, `PlaybackMathTest`.
- iOS: XCTest in `FBAudio-iOS/FBAudioTests/`, run via `xcodebuild test` (CI).
  See `HelpersTests`, `PlaybackMathTests`.

Both test suites run in CI (GitHub Actions / Codemagic), no device needed.
Prefer extracting fiddly logic (progress math, parsing, formatting) into pure
functions over testing framework-coupled code (Media3/AVFoundation lifecycle,
Compose/SwiftUI) which needs instrumented/device tests and isn't worth the cost.

## Android Builds

```bash
# Build debug
cd FBAudio-Android && ./gradlew assembleDebug

# Run tests
./gradlew testDebugUnitTest

# Install on connected phone (use -s SERIAL for specific device)
adb install -r app/build/outputs/apk/debug/app-debug.apk

# Build release
./gradlew assembleRelease
# Output: app/build/outputs/apk/release/app-release.apk
```

Release signing uses `local.properties` (RELEASE_STORE_FILE, RELEASE_STORE_PASSWORD, etc.). The `.keystore` file lives at the repo root and is gitignored.

## iOS Builds

iOS is built via Codemagic CI (`codemagic.yaml`). The workflow generates an Xcode project with XcodeGen, builds for the iOS Simulator, and exports a `FBAudio-simulator.zip` artifact. Source-of-truth project is defined in `FBAudio-iOS/project.yml`.

**Hands-on UI tests (iOS)**: `FBAudio-iOS/FBAudioUITests/HandsOnTests.swift` taps through the app in a simulator against the live API (playback, Up next, podcasts, the reader and Read aloud, search, settings, the sign-in page, downloads) and saves a screenshot plus the accessibility tree at each step. They have their own scheme (`FBAudioUITests`), so `-scheme FBAudio` still runs only the unit tests. Run them with the GitHub workflow `ios-ui.yml` ("Run workflow", or push a branch named `ci/ios-ui*`); the screenshots are the run's artifact (`gh run download`). GitHub's Mac runners are free for this public repo and start at once, unlike Codemagic's queue.

Local build (requires macOS + Xcode):
```bash
cd FBAudio-iOS
brew install xcodegen
xcodegen generate
open FBAudio.xcodeproj
```

## GitHub Releases

Release descriptions use collapsible `<details>` tags:

```markdown
<details>
<summary>What's new</summary>

- Feature 1
- Bug fix 1
</details>
```

APK is attached as a release asset.

## Key Architecture Notes

- **Brand color**: hardcoded `#A85D21` on both platforms, used for controls/accents only — body text is black (spec v1.0). Android: no dynamic/Material You colors. iOS: `Color.saffronOrange` used via `.tint()`.
- **Always light**: the v1.0 design has no dark colours, so both apps ignore the phone's dark setting (Android `FBATheme(darkTheme = false)` and light system bars in `MainActivity`; iOS `UIUserInterfaceStyle: Light` in `project.yml`).
- **Player layout** (`PlayerLayout`, pure, mirrored tests): the picture shrinks so that play/pause is in view without scrolling; a phone on its side gets the controls next to it.
- **No connection**: error pages and Home/Explore load again by themselves when the phone is back online (`RetryWhenOnline` on both; Android `ErrorMessage`, iOS `RetryButton`). A paused talk stays paused after a reconnect. A finished talk keeps no resume point, so it doesn't come back in the bar as "Continue listening".
- **Tabs**: Home · Search · Downloads · Donate · My FBA (Donate opens the web donation page; the Join page exists but is only reached via download gating). Recently listened lives on My FBA. Home is the spec v1.0 layout (header, Sangharakshita, Digital Legacy, Collections, Support, Connect); Collections is the hub for Introductions/Meditations/Latest/Themes/Series/People/Places plus FBA's curated collections. See `docs/spec-v1.0-pre-api.md`.
- **Content layer**: everything comes from FBA's `/api/v2` through the generated clients (Android `api/`, iOS `FBAudio/Api/`; regenerate with `scripts/generate-api-client.sh` and `scripts/generate-ios-api-client.sh`). `V2Catalogue` maps the v2 models onto the app's own shapes (`Talk` via the pure `V2TalkMapper`, `ListPage`, `SearchResult`, `MenuNode`); `ContentRepository` caches the menu, lists, series and the Digital Legacy page on disk for 24 h (`ContentCache`) and forgets them when the listener signs in or out. Lists are addressed by `ContentSource` (api | named | browse | series), string-encoded into routes; its website-shaped paths (`/browse?s=…`, `/series/details?num=…`) are only stable ids. The app no longer reads the website's HTML.
- **Tile icons** (`TileIconRules`, pure, mirrored tests with a pinned seed): Home, Explore's Start here and Themes get icons at random; one family never touches, no repeat within 8 tiles (closer only when there are too few icons), least used first, People always a Buddha. `TileIcons` keeps one selection until the app restarts and gives a collection's header the icon of the tapped tile. `TileIconArt` reads the shared SVGs at runtime (Android gets them as assets through `GenerateSharedData`).
- **Talk languages** (`TalkLanguages`, pure, unit-tested): Settings > Talk languages ticks one or more languages (default English; none ticked = every language). The site lists FBA filters itself (latest, popular, introductions, meditation, remastered) and talk search are fetched with `languages=`; everything else still goes through `LanguageFilter` (pure), which hides entries using FBA's own markers while exactly English is ticked. The search API's `lang_code` is unreliable and not used.
- **List pages** (`ListRules`, pure): talk lengths on rows, sort chips (`ListSort` → `sort=`), series pages with all speakers and a "Talks | More series" tab, the list of all series with the same chips (the API gives it A to Z only, so `V2Catalogue` fetches it whole and `ListRules.sortSeries` sorts it), collection pages with sub-collection tiles and a link to the parent.
- **Up next** (`UpNextRules` pure; Android `UpNextController` in the playback service, iOS `UpNextController` owned by `AudioPlayer`): when a talk's last track ends, a sheet offers the next talk of its series (else the first related talk) plus two more; with Settings > "Play the next talk automatically" it starts after 10 seconds, unless the sleep timer was "End of this talk". Every third finished talk the sheet also asks for support (quiet for three days after a tap). Not offered after podcast episodes.
- **Transcripts** (`TranscriptText`, pure): Search > Transcripts uses `/search/text` (hits carry an excerpt with `<mark>`); the reader loads `/texts/{id}` or a talk's transcript as HTML with `q=` so matches arrive marked, and has a find bar ("2 of 6"), text sizes, PDF, Share and Listen. Seminar transcripts are Order-only: the API leaves them out for everyone else and the results card says so. A downloaded transcript (plain text) opens offline. **Read aloud** (`ReadAloud`) uses the phone's own voices only (Android `TextToSpeech`, iOS `AVSpeechSynthesizer`), sentence by sentence from `TranscriptText.speechQueue`, with its own bar above the Now Playing bar; it and talk playback pause each other. Lock-screen and headphone controls: Android's own `ReadAloudService` (a second Media3 session; also what keeps it reading with the screen off), with media buttons passed on by `PlaybackService` (`ReadAloudKeys`, pure); iOS shares the now-playing info, and `AudioPlayer`'s remote commands go to the reading while `ReadAloud.hasRemoteControls`.
- **Podcasts** (`PodcastRules`, pure): The FBA Podcast and Dharmabytes from `/podcasts` (rows on Explore, a page each with a Follow sheet, Search > Podcasts). An episode plays through the normal queue as a one-track talk with the id `pod:<episode id>`; the audio and artwork come from Libsyn. Episode ids are never sent to the account's history/checkpoints or to the usage counts. "Follow in this app" (stored in `AppSettings`) moves the podcast's row to the top of Explore and lists it on My FBA.
- **iCloud sync (iOS only)**: `CloudSync` keeps Recently listened (with each talk's place) and four preferences (Talk languages, autoplay next, followed podcasts, remastered choice per talk) in the listener's iCloud key-value store; Settings > "Sync with iCloud", and "Clear listening history" clears the iCloud copy too. Merge rules in the pure `CloudSyncRules` (most recent play wins; a clear drops older plays on every device). On (`FeatureFlags.iCloudSync`), but not yet checked on real devices (docs/TODO.md). Android has no equivalent: there is no store of the listener's own to sync to, and the FBA account already carries progress when signed in.
- **Remastered audio**: `Track.remasterAudioUrl` / `remasterDurationSeconds`; the player has a Remastered | Original toggle (per-talk choice in `AppSettings`), downloads record `audioVersion`. Talks cached before this existed are refetched once (`TalkRepository.TALK_CACHE_EPOCH` / iOS `isCurrentSchema`).
- **Sign-in**: OAuth authorization code + PKCE in the system browser (`V2Auth`, pure rules in `Pkce`), returning to `https://www.freebuddhistaudio.com/app/auth`. The authorize URL always carries `prompt=login`, so the login form shows even when the browser still has a session (shared phones). Android opens a Custom Tab and receives the return link in `MainActivity` (singleTask) → `AppViewModel.completeSignIn`; iOS uses `ASWebAuthenticationSession` with the HTTPS callback, which needs iOS 17.4+. Tokens live in `TokenStore` (Android Keystore-encrypted prefs / iOS Keychain). API calls carry the bearer token; a 401 refreshes once (one refresh at a time, the refresh token rotates) and a 429 waits for `Retry-After` (Android `BearerAuth.kt` + `ApiHeadersInterceptor`, iOS `BearerRequestBuilder`). `AuthRepository` holds the account from `/me`; `HistoryRepository` syncs `/me/history`, `/me/continue-listening` (the account's talks in progress join Recently listened) and `/me/checkpoints` (resume position; the account's checkpoint wins). Never offer "Create an account" in the app: sign-up would require in-app account deletion on both stores. Feature switches live in `FeatureFlags` (both platforms).
- **Playback (Android)**: `PlaybackService` is a Media3 `MediaLibraryService`. `PlaybackResolver` (service-side, Hilt singleton) turns a catNum into the chapter queue (stream or downloaded file, remastered/original) and computes the resume point (account checkpoint wins, else `player_prefs`); `PlaybackPersistence` listens to the player and writes progress (prefs, `/api/v2/me/checkpoints`, Recently listened) — so Auto, the notification and `PlayerViewModel` share one queue and state. `PlayerViewModel` only drives the `MediaController`. **Android Auto**: `LibraryTree` builds the browse tree (ids in `MediaIds`, unit-tested): Recent · Downloads · Sangharakshita (series → talks) · Latest, plus search via `TalkRepository.searchAudio`; `res/xml/automotive_app_desc.xml` + manifest meta-data declare the app. On-device test `PlaybackServiceBrowseTest` (`./gradlew connectedDebugAndroidTest`) walks the tree with a `MediaBrowser`. **CarPlay** (`FBAudio/CarPlay/`: `CarPlaySceneDelegate`, `CarPlayMenu`, pure `CarPlayRules`) shows the same four lists, named in `project.yml`'s scene manifest, with the `carplay-audio` entitlement.
- **Downloads**: transcript-only downloads are rows with `filePath == ""` (Android) / `transcriptOnly` (iOS); the Downloads screen filters All | Talks | Transcripts and shows what's stored. A downloaded talk's details are kept as long as its audio (Android skips them in `TalkDao.deleteOlderThan`; iOS keeps `<catNum>_details.json` next to the audio), so it opens offline however old it is. Downloaded audio is left out of device backups on both platforms (Android `backup_rules.xml` / `data_extraction_rules.xml`, which also leave out the sign-in tokens, the remembered profile and the usage counts; iOS marks the downloads folder as excluded). Settings and listening history do travel, and a download record whose file is gone (a restore) is dropped at start (`DownloadRules`, pure, unit-tested).
- **Title fixup**: `fixTitle()` moves "The/A/An" from end to front of Sangharakshita talk titles.
- **Download filenames** are sanitized (alphanumeric + `_-` only) to prevent path traversal.
- **HTTP logging** disabled in release builds (Android).
- **Crash logs** (debug builds only) saved to `filesDir/crash_logs/` — last 10 kept.
- **Deep links**:
  - `https://www.freebuddhistaudio.com/audio/details?num=…` and `/series/details?num=…` (both hosts). Parsed by Android `MainActivity` / iOS `ContentView.onOpenURL`. They only open the app *automatically* once verified: Android has `autoVerify` on the filters and needs FBA to host `/.well-known/assetlinks.json`; iOS needs the Associated Domains entitlement + `/.well-known/apple-app-site-association`. Ready-to-host files and the remaining steps: `docs/well-known/`.
  - `fbaudio://talk/CATNUM`, `fbaudio://series/ID`, `fbaudio://speaker/NAME`.
- **Usage counts**: FBA's anonymous reporting (`POST /usage`): `install` once, `activeMonth` on the first launch of each calendar month, and `play` once a talk has been listened to for 30 seconds (once per talk until it is finished). No device id and no sign-in token; events queue on the phone and are sent 100 at a time. Rules in the pure `UsageRules` / `PlayCounter` (unit-tested on both platforms); `UsageTracker` stores and sends. Android feeds it from `PlaybackPersistence` and `MainActivity.onStart`, iOS from `AudioPlayer` and `FBAudioApp`. iOS posts with its own request because the generated model would send `at` in UTC and the server counts in the phone's local month.
- **Update screen** (`UpdateRules` pure, mirrored tests; `UpdateChecker`, `UpdateGate`): `/meta`'s `minAppVersion` is checked at launch and on return to the foreground (at most once an hour, every time while the screen is up). An older version gets "Please update the app" in place of the whole app; an unreachable `/meta`, an unclear version or a minimum of 0.0.0 never blocks. Playing talks carry on, and the screen waits while Read aloud is speaking. Android uses Play's immediate in-app update, else the Play listing (`StoreUpdate`); iOS opens the App Store: **`AppStoreLink.appId` is still nil** and must be filled in before the public release. To see the screen in a debug build: Android `adb shell am start -n com.dharmachakra.fba_android/.MainActivity --es fbaMinVersion 99.0.0` after a force-stop, iOS launch argument `-fbaMinVersion 99.0.0`.
- **Web links**: Donate always opens `https://www.freebuddhistaudio.com/donate?source=app` (`DONATE_URL` / `donateURL`); Settings > About > Privacy policy opens `/app-privacy`. Answers for the stores' data forms: `docs/store-data-forms.md`.
- **FBA `/api/v2`** is the app's only data source (spec draft.9). The spec and planning docs are kept out of this public repo (gitignored under `docs/`); ask David for them.
