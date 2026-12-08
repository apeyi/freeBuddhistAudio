# Store data forms: what to answer

Answers for Google Play's **Data safety** form and the App Store's **App Privacy** label, for the
version that includes anonymous usage counts (0.11.0 onwards). Written 8 December 2026.

The app has no advertising, no analytics SDK and no third-party tracking library. Everything it
sends goes to `www.freebuddhistaudio.com` over HTTPS.

## What the app sends

| What | When | Tied to a person? | Why |
|---|---|---|---|
| Usage counts: an install, one "in use" per calendar month, one play per talk (talk number only) | Always | No. Each event has a random id and nothing else: no device id, no account | Analytics (FBA's reporting) |
| Listening history and the position in each talk | Only when signed in | Yes, to the listener's Triratna account | App functionality (resume on another device) |
| The sign-in token | Only when signed in | Yes | App functionality |
| Search words | When the listener searches | See "To confirm with Dave" | App functionality |

The listener's email address is shown on the My FBA screen, but the app only receives it from
FBA; it never collects or sends it. Sign-in itself happens in the browser, not in the app.

## Google Play: Data safety

**Data collection and security**

- Does your app collect or share any of the required user data types? **Yes**
- Is all of the user data collected by your app encrypted in transit? **Yes**
- Account creation: **My app does not allow users to create an account**. (Listeners sign in with
  an account made on the website. This is why the app must never offer "Create an account".)

**Data types**

| Data type | Collected | Shared | Processed ephemerally | Required or optional | Purposes |
|---|---|---|---|---|---|
| App activity → App interactions | Yes | No | No | Required (the counts can't be switched off) | Analytics; App functionality |
| Personal info → User IDs | Yes | No | No | Optional (only when signed in) | App functionality; Account management |

Leave everything else unticked: no location, contacts, photos, files, messages, financial info,
health info, device identifiers, crash logs or diagnostics. (Crash logs exist only in debug
builds, which are never published.)

## App Store: App Privacy

**Do you or your third-party partners collect data from this app?** Yes

| Data type | Linked to the user? | Used for tracking? | Purposes |
|---|---|---|---|
| Usage Data → Product Interaction (the anonymous counts) | **Not linked** | No | Analytics |
| Usage Data → Product Interaction (listening history, when signed in) | **Linked** | No | App Functionality |
| Identifiers → User ID (when signed in) | **Linked** | No | App Functionality |

Apple's form takes one answer per data type, so Product Interaction has to be entered as
**linked** (the stricter of the two), with purposes Analytics and App Functionality. The privacy
policy is where the difference between the anonymous counts and the signed-in history is explained.

**Tracking:** No. Nothing is shared with other companies or combined with data from other apps.

Dave's classification for the counts (30 November): "Product interaction", used for analytics,
not linked to the user, not used for tracking.

## Still needed

- **Privacy policy link.** Both stores require one. Dave will send it once it is published.
  It also belongs in the app's Settings screen, which has no privacy row yet.

## To confirm with Dave

1. **Search words.** Does the server keep search queries, and if so with an IP address or an
   account? If they are only used to answer the request and not kept, nothing needs declaring.
   If they are kept, add "App activity → In-app search history" (Play) and "Search History"
   (Apple), purpose App functionality.
2. **Server logs.** Are IP addresses in the web server's logs kept beyond normal short-term
   security logging? If not, nothing needs declaring.
3. **Signed-in history as "linked".** Check he agrees the listening history should be declared
   as linked to the user. It was already synced before the counts existed, so the current store
   listings may need the same correction.
