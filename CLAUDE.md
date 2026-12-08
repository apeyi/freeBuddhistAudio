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
- **Tabs**: Home · Search · Downloads · Donate · My FBA (Donate opens the web donation page; the Join page exists but is only reached via download gating). Recently listened lives on My FBA. Home is the spec v1.0 layout (header, Sangharakshita, Digital Legacy, Collections, Support, Connect); Collections is the hub for Introductions/Meditations/Latest/Themes/Series/People/Places plus FBA's curated collections. See `docs/spec-v1.0-pre-api.md`.
- **Content layer**: everything comes from FBA's `/api/v2` through the generated clients (Android `api/`, iOS `FBAudio/Api/`; regenerate with `scripts/generate-api-client.sh` and `scripts/generate-ios-api-client.sh`). `V2Catalogue` maps the v2 models onto the app's own shapes (`Talk` via the pure `V2TalkMapper`, `ListPage`, `SearchResult`, `MenuNode`); `ContentRepository` caches the menu, lists, series and the Digital Legacy page on disk for 24 h (`ContentCache`) and forgets them when the listener signs in or out. Lists are addressed by `ContentSource` (api | named | browse | series), string-encoded into routes; its website-shaped paths (`/browse?s=…`, `/series/details?num=…`) are only stable ids. The app no longer reads the website's HTML.
- **Language filter** (`LanguageFilter`, pure, unit-tested): "English only" setting hides entries/talks using FBA's own markers (menu label suffixes, Languages section, Places country labels). The search API's `lang_code` is unreliable and not used.
- **Remastered audio**: `Track.remasterAudioUrl` / `remasterDurationSeconds`; the player has a Remastered | Original toggle (per-talk choice in `AppSettings`), downloads record `audioVersion`. Talks cached before this existed are refetched once (`TalkRepository.TALK_CACHE_EPOCH` / iOS `isCurrentSchema`).
- **Sign-in**: OAuth authorization code + PKCE in the system browser (`V2Auth`, pure rules in `Pkce`), returning to `https://www.freebuddhistaudio.com/app/auth`. The authorize URL always carries `prompt=login`, so the login form shows even when the browser still has a session (shared phones). Android opens a Custom Tab and receives the return link in `MainActivity` (singleTask) → `AppViewModel.completeSignIn`; iOS uses `ASWebAuthenticationSession` with the HTTPS callback, which needs iOS 17.4+. Tokens live in `TokenStore` (Android Keystore-encrypted prefs / iOS Keychain). API calls carry the bearer token; a 401 refreshes once (one refresh at a time, the refresh token rotates) and a 429 waits for `Retry-After` (Android `BearerAuth.kt` + `ApiHeadersInterceptor`, iOS `BearerRequestBuilder`). `AuthRepository` holds the account from `/me`; `HistoryRepository` syncs `/me/history` and `/me/checkpoints` (resume position; the account's checkpoint wins). Never offer "Create an account" in the app: sign-up would require in-app account deletion on both stores. Feature switches live in `FeatureFlags` (both platforms).
- **Playback (Android)**: `PlaybackService` is a Media3 `MediaLibraryService`. `PlaybackResolver` (service-side, Hilt singleton) turns a catNum into the chapter queue (stream or downloaded file, remastered/original) and computes the resume point (account checkpoint wins, else `player_prefs`); `PlaybackPersistence` listens to the player and writes progress (prefs, `/api/v2/me/checkpoints`, Recently listened) — so Auto, the notification and `PlayerViewModel` share one queue and state. `PlayerViewModel` only drives the `MediaController`. **Android Auto**: `LibraryTree` builds the browse tree (ids in `MediaIds`, unit-tested): Recent · Downloads · Sangharakshita (series → talks) · Latest, plus search via `TalkRepository.searchAudio`; `res/xml/automotive_app_desc.xml` + manifest meta-data declare the app. On-device test `PlaybackServiceBrowseTest` (`./gradlew connectedDebugAndroidTest`) walks the tree with a `MediaBrowser`. CarPlay is pending Apple's entitlement.
- **Downloads**: transcript-only downloads are rows with `filePath == ""` (Android) / `transcriptOnly` (iOS); the Downloads screen filters All | Talks | Transcripts and shows what's stored.
- **Title fixup**: `fixTitle()` moves "The/A/An" from end to front of Sangharakshita talk titles.
- **Download filenames** are sanitized (alphanumeric + `_-` only) to prevent path traversal.
- **HTTP logging** disabled in release builds (Android).
- **Crash logs** (debug builds only) saved to `filesDir/crash_logs/` — last 10 kept.
- **Deep links**:
  - `https://www.freebuddhistaudio.com/audio/details?num=…` and `/series/details?num=…` (both hosts). Parsed by Android `MainActivity` / iOS `ContentView.onOpenURL`. They only open the app *automatically* once verified: Android has `autoVerify` on the filters and needs FBA to host `/.well-known/assetlinks.json`; iOS needs the Associated Domains entitlement + `/.well-known/apple-app-site-association`. Ready-to-host files and the remaining steps: `docs/well-known/`.
  - `fbaudio://talk/CATNUM`, `fbaudio://series/ID`, `fbaudio://speaker/NAME`.
- **Usage counts**: FBA's anonymous reporting (`POST /usage`): `install` once, `activeMonth` on the first launch of each calendar month, and `play` once a talk has been listened to for 30 seconds (once per talk until it is finished). No device id and no sign-in token; events queue on the phone and are sent 100 at a time. Rules in the pure `UsageRules` / `PlayCounter` (unit-tested on both platforms); `UsageTracker` stores and sends. Android feeds it from `PlaybackPersistence` and `MainActivity.onStart`, iOS from `AudioPlayer` and `FBAudioApp`. iOS posts with its own request because the generated model would send `at` in UTC and the server counts in the phone's local month.
- **FBA `/api/v2`** is the app's only data source (spec draft.8). The spec and planning docs are kept out of this public repo (gitignored under `docs/`); ask David for them.
