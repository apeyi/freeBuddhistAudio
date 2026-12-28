# TODO / Deferred work

## Playback resumption from the media notification (after OS kill)

**Status:** done on Android (v0.8.0, together with Android Auto). iOS has no
equivalent problem (AVAudioSession + Now Playing keep working until the app is
killed, and iOS relaunches the app for remote commands).

`PlaybackResolver` (service-side, Hilt) resolves catNum → chapter queue for both
streams and downloads; `PlaybackService` overrides `onPlaybackResumption` to
rebuild the last talk from the saved prefs (`last_cat_num`, `last_track_index_*`,
`last_position_*`). Progress is written by `PlaybackPersistence` inside the
service, so it keeps working when the UI process part is gone.

**Still open:** when the FBA API lands with signed/short-lived audio URLs, only
`PlaybackResolver.resolveTrackUri` needs to change (fetch a fresh URL at resume
time; carry the API auth). Re-verify on a device: play → `adb shell am kill` →
press play on the notification → resumes at the saved position.

## Website links opening in the app (App Links / Universal Links)

**Status:** Android side done (`autoVerify` on the https filters). Waiting on
two external steps; files are ready in `docs/well-known/`.

1. **FBA** hosts `/.well-known/assetlinks.json` (both hosts) and
   `/.well-known/apple-app-site-association` (files prepared locally; asked of the FBA web team).
2. **Play app-signing cert:** read its SHA-256 from Play Console → Setup → App
   signing and add it as a second fingerprint in `assetlinks.json` (Play
   installs are signed by Google, not by our upload key).
3. **Apple:** Account Holder enables *Associated Domains* on the
   `com.dharmachakra.fba` App ID, then add the entitlement to `project.yml`
   (snippet in `docs/well-known/README.md`) and rebuild via `ios-testflight`.
4. Verify: `adb shell pm get-app-links com.dharmachakra.fba_android` →
   `verified`; on iOS long-press a talk link in Notes → "Open in FBAudio".

## App Store id for the update screen (iOS)

`AppStoreLink.appId` (`FBAudio-iOS/FBAudio/Data/UpdateRules.swift`) is nil, so "Update" opens the App
Store's front page instead of the app's own page. Before the public release, copy the number from
App Store Connect > the app > App Information > "Apple ID" into it.

## iCloud sync (iOS): switch it on

**Status:** built behind `FeatureFlags.iCloudSync` (off). Listening history and four
preferences (talk languages, autoplay, followed podcasts, remastered choice per talk) sync
through the iCloud key-value store (`CloudSync`, rules in `CloudSyncRules`, unit-tested).
It has never run against iCloud: the simulator builds in CI are unsigned.

1. **Apple:** Account Holder enables *iCloud* on the `com.dharmachakra.fba` App ID
   (Key-value storage only; no CloudKit container is needed).
2. Add to the `entitlements.properties` of the FBAudio target in `FBAudio-iOS/project.yml`:
   `com.apple.developer.ubiquity-kvstore-identifier: $(TeamIdentifierPrefix)$(CFBundleIdentifier)`
3. Set `FeatureFlags.iCloudSync = true` and build via `ios-testflight` (the workflow fetches a
   fresh App Store profile, which then carries the entitlement).
4. Verify on two devices with the same Apple ID: play a talk on one, open My FBA on the
   other within a minute or so; toggle a Talk language; "Clear listening history" on one
   empties the other. Also delete and reinstall the app: the history comes back.
