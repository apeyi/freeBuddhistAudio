# Store data forms: what to answer

Answers for Google Play's **Data safety** form and the App Store's **App Privacy** label, for the
version that includes anonymous usage counts (0.11.0 onwards). Written 8 December 2026, updated
28 December 2026 for the published privacy policy.

**Privacy policy link for both forms:** https://www.freebuddhistaudio.com/app-privacy (live; also in
the app under Settings > About).

The app has no advertising, no analytics SDK and no third-party tracking library. What it sends
goes to `www.freebuddhistaudio.com` over HTTPS. Podcast audio and artwork are fetched from Libsyn,
the podcast host.

## What the app sends

| What | When | Tied to a person? | Why |
|---|---|---|---|
| Usage counts: an install, one "in use" per calendar month, one play per talk (talk number only) | Always | No. Each event has a random id and nothing else: no device id, no account | Analytics (FBA's reporting) |
| Listening history and the position in each talk | Only when signed in | Yes, to the listener's Triratna account | App functionality (resume on another device) |
| The sign-in token | Only when signed in | Yes | App functionality |
| Search words | When the listener searches | They are in the server's request log next to the IP address, for 30 days | App functionality |
| The request itself: IP address, time, what was asked for, app version and platform | Every request | Kept in the server's log for 30 days, then deleted (privacy policy) | Running the service, stopping abuse, fixing problems |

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
| App activity → In-app search history | Yes | No | No (the log keeps searches for 30 days) | Optional (only when the listener searches) | App functionality |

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
| Usage Data → Search History | See question 1 below | No | App Functionality |

Apple's form takes one answer per data type, so Product Interaction has to be entered as
**linked** (the stricter of the two), with purposes Analytics and App Functionality. The privacy
policy is where the difference between the anonymous counts and the signed-in history is explained.

**Tracking:** No. Nothing is shared with other companies or combined with data from other apps.

Dave's classification for the counts (30 November): "Product interaction", used for analytics,
not linked to the user, not used for tracking.

## What the 30-day request log changes

The policy says the server records each request (IP address, time, what was asked for, including
searches, app version and platform) and deletes the record after 30 days.

- **Searches now have to be declared.** Both stores leave out data that is only used to answer the
  request and not kept. A search that stays in a log for 30 days is kept, so it is in both tables
  above.
- **Talks asked for** are also in the log. "App interactions" / "Product Interaction" is already
  declared, so no new row is needed.
- **IP addresses** have no row of their own in either form. What to tick depends on what they are
  used for, see question 2.

The Android app also contains Google Play's in-app update library, used only by the "Please update
the app" screen. Google says it handles device metadata, the app version and the installed modules
to find out whether there is an update, and doesn't pass them on. It leaves the answers to each
developer; nothing has been added to the tables for it.

## To confirm with Dave

1. **Are searches linked to a person?** Can a line in the log be traced to a signed-in listener (a
   token or account number next to the search), or only to an IP address? If to an account, Search
   History is **linked** on Apple's form. If only to an IP address, does he regard that as linked?
   Linked is the cautious answer.
2. **What are the IP addresses used for?** The policy says running the service, stopping abuse and
   fixing problems. If they are never used to work out where someone is or to recognise a person or
   device, we would declare neither location nor a device identifier. Does he agree? And should
   "Fraud prevention, security and compliance" be added as a purpose on Google's form?
3. **Signed-in history as "linked".** Check he agrees the listening history should be declared
   as linked to the user. It was already synced before the counts existed, so the current store
   listings may need the same correction.
