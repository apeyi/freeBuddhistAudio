# Website data issues (freebuddhistaudio.com)

Running log of wrong, missing or odd data the app has met on the website and its
`/api/v1` endpoints, with how the app copes. Useful both for the FBA team and
for the API migration. Dates are when the issue was observed.

> **Status 2026-09-19.** FBA fixed the root causes of most of the entries
> below in their Phase 0 work (14 Sep 2026); rows marked ✅ say what changed.
> A purpose-built `/api/v2` replacing every HTML/`__FBA__` fetch is in
> progress with the FBA web team.

## Durations

| Observed | Where | Value | Handling |
|---|---|---|---|
| 2026-09-05 | Talk `durationSeconds`, **LOC3883** *From Genesis to the Diamond Sutra* | `717860544` (≈22 years) on one fetch, `-3577106752` on a later one | Durations outside 1 s … 100 h are treated as missing; the talk length is the sum of its chapters. ✅ **Fixed 2026-09-14** — root cause was the website parsing chapter times with `strtotime()`, which returns `false` for anything ≥ 60 min and left a negative Unix timestamp. Chapter 5 now reads 01:10:29, the talk total 07:24:55 (= sum of chapters). A genuinely unparseable time now comes back as `null`, which the app already treats as unknown. |
| 2026-09-05 | Chapter `durationSeconds`, **LOC3883** chapters 5 and 6 | `-1788562800` (both) | Estimated from the MP3 `Content-Length` using a sibling chapter as bitrate reference → 4229 s / 3618 s (the website's own player shows 70:29 for chapter 5, i.e. the same). ✅ **Fixed 2026-09-14** — same root cause; both chapters now correct. |
| 2026 (v0.3.0 notes) | Talk `durationSeconds`, various talks | negative values such as `-1772841600` | Clamped to 0 since v0.3.0; now also covered by the plausibility check. ✅ **Fixed 2026-09-14** — same root cause across the catalogue. |

The garbage values look like Unix timestamps (`1788562800` ≈ Sept 2026) that
ended up in the duration field.

## Language

| Observed | Where | Problem | Handling |
|---|---|---|---|
| 2026-09-05 | `lang_code` in `/api/v1/search` results | Only ever `en` or empty — never another language. Spanish talks tagged `en`: **LOC7113** *El mantra de Padmasambhava*, **LOC7109** *En pos de Padmasambhava*, **LOC7110** *Los demonios de la mente* (Amalamati, Valencia); German talk tagged `en`: **LOC2837** *Weibliche Formen von Erwachen* (Nagadakini, Essen). Empty for French **LOC779** *A La Rencontre De Padmasambhava* (Paris) and Spanish **LOC1477**. English talks appear in both groups too. | Not used. The English-only filter relies on the curated menu labels ("(deutsch)", "(en español)"…), the Languages menu section and the country in Places labels. ✅ **Fixed 2026-09-14** — talks and search results now carry `language` (ISO 639-1), `language_source` (`tagged` \| `default`) and `translation_language`. All six listed talks report correctly (LOC7113/7109/7110 → es, LOC2837 → de, LOC779 → fr, LOC1477 → es). `lang_code` is still present and still useless — ignore it. Caveat from FBA: ~6,700 talks are tagged English partly by upload-form default, so the curated-menu filter stays primary and `language` is a second opinion. |
| 2026-09-05 | Talk pages, collection/browse items | No language field at all. | As above. |
| 2026-09-05 | `document.__FBA__.language_code` on every page | Is the *site UI* language (`en`), not the talk's. | Ignored. |

## Duplicate talks

| Observed | Where | Problem | Handling |
|---|---|---|---|
| 2026-09-13 | Account **History** (website: account icon → history; API `/api/v1/history`) | The same talk appears multiple times — the feed is an event log with one row per play / "stream start" (each play POSTs a new `/api/v1/history` entry), not a de-duplicated "recently listened" list. So a talk listened to on several occasions is listed several times. | The app collapses the feed to one row per talk, keeping the most recent, keyed by `cat_num` (`HistoryRepository.syncFromServer`), so "Recently listened" shows each talk once. Suggest the website's History view do the same, or offer a de-duplicated "recently listened" alongside the full log. ✅ **Fixed 2026-09-14** — `/api/v1/history?view=recent` returns one row per talk at its most recent listen with a `listens` count (the default is still the full log); `DELETE /api/v1/history/{cat_num}/` removes every listen of a talk. The website History page now defaults to the de-duplicated view with a "show every listen" toggle. |

## Search API (`/api/v1/search`)

| Observed | Problem | Handling |
|---|---|---|
| 2026-09-05 | `type=audio` / `type=series` / `type=text` / `type=speaker` all return the identical result set. | The app splits talks from series by the result's `link` (`/series/details` vs `/audio/details`). Speakers/places/collections are matched locally against FBA's indexes and menu. ✅ **Fixed 2026-09-14** — `type=audio|talk|series` now narrows in SQL (so paging is correct). `type=text` is not supported yet and returns everything — do not use it. |
| 2026-09-05 | Each result also carries numeric keys duplicating fields (`"0": "X250", "1": "Living with Kindness…"`). | Ignored. ✅ **Fixed 2026-09-14** — numeric keys gone (`FETCH_ASSOC`). |
| 2026-09-05 | Titles/blurbs contain HTML entities (`&oacute;`, `&#39;`) and blurbs contain HTML. | Unescaped / converted to text on parse. ✅ **Fixed 2026-09-14** — results gained `title_text` and `blurb_text` (plain text, entities decoded). |

## Collections API (`/api/v1/collections/{type}`)

| Observed | Problem | Handling |
|---|---|---|
| 2026-09-05 | `page_size` (and `pageSize`, `per_page`, `items`) are ignored; the default page holds **one** item. Only `limit` works (up to at least 1000). | All paging uses `limit=24`; whole indexes (speakers, places) are fetched with `limit=1000`. ✅ **Fixed 2026-09-14** — `pageSize`/`pageNo`/`page_size` accepted as aliases for `limit`/`page`; invalid values return 400 instead of silently becoming 1. The no-parameter default is still 1 item, so keep passing `limit`. |
| 2026-09-05 | Speaker index titles carry a count suffix — `"Abayanandi (1)"`; series titles carry `" (series)"`. | Stripped for display. |
| 2026-09-05 | `year` is a string in list items but a number in talk JSON. | Parsed either way. |
| 2026-09-05 | Placeholder images: 53 of 120 places and 184 of 736 speakers use `/images/default.jpg` / `/images/places/default.jpg`. | Treated as "no image" → generated artwork. |
| 2026-09-05 | `themes` index is the raw genre database: 478 entries incl. non-English genres (`Ästhetik und Kunst (deutsch)`), with HTML entities in the JSON. | The app uses the curated **themes** section of the site menu (~90 entries) instead. |

## Curated collection pages (`/collection/<slug>`)

| Observed | Problem | Handling |
|---|---|---|
| 2026-09-05 | `?page=N` is ignored; paging needs `?pageNo=N`. | Uses `pageNo`. |
| 2026-09-05 | No JSON API for named collections (`/api/v1/collections/<slug>` → 400). | Page HTML is parsed (`document.__FBA__.collectionData`). |

## Site menu (`document.__FBA__.sidebar_menu`)

| Observed | Problem | Handling |
|---|---|---|
| 2026-09-05 | Trailing spaces in links: `"/browse?cat=latest&t=audio "`, `"/collection/body-awareness "`. | Trimmed. ✅ **Fixed 2026-09-14** — normalised at source (`MenuItem::normaliseUrl` + migration). |
| 2026-09-05 | Link without leading slash: `"browse?cat=series_sangharakshita&t=series"`. | Normalised. ✅ **Fixed 2026-09-14** — normalised at source. |
| 2026-09-05 | Typos in labels: `"series by sangharaskhita"`, `"cardiff (wales"` (missing bracket), `"saddakara (en español)"` (speaker is Saddhakara), `"mahashraddha"` linking to `Mahasraddha`. | Shown as-is (labels are FBA's). |
| 2026-09-05 | Entities in labels (`amalamati (en espa&ntilde;ol)`). | Unescaped. |
| 2026-09-05 | Mixed absolute/relative links; some "people" entries link to `/collection/<name>` rather than `/browse?s=`. | Both link kinds handled. |

## Login, session, account data

| Observed | Problem | Handling |
|---|---|---|
| 2026-09-05 | The `fba` session cookie is **re-issued on every response**; two concurrent requests with the same cookie → the second is redirected into the SSO (`sso.triratna.co/.../no_cookie.php`). | Session-carrying requests are sent one at a time while logged in; audio and images carry no cookies. |
| 2026-09-05 | Session cookies have no expiry attributes; server-side lifetime unknown (a session was still valid after ~5 h). | App re-checks with `/api/v1/my-details` at startup and logs out if the site says `loggedIn: false`. |
| 2026-09-05 | Checkpoint (`talk.checkpoint`) has `time_seconds` as a **string** (`"5"`) and **no timestamp**, so it can't be compared with a local position by recency. | Parsed either way; the account's checkpoint always wins when logged in. |
| 2026-09-05 | History `listenTime` uses `+0000` (no colon) — not strict ISO 8601. | Parsed with a tolerant formatter. |
| 2026-09-05 | Order-only talks return "Talk not found" (404 page) rather than a permission error; `om_only` is `false` on every item for anonymous/non-Order sessions. | Nothing to show until an Order-member test account exists. |
| 2026-09-05 | `/user/login` → 404 and the header's "log in" link is hidden; login is only reachable via `/sso/?login=true&returnTo=…` (Triratna SAML SSO) and the SSO form has no mobile styling. | Native login screen drives the SSO flow. |

## Other

| Observed | Problem | Handling |
|---|---|---|
| 2026-09-05 | `digitalLegacyPage.descriptionHtml` contains inline `style` attributes and links. | Converted to plain text. |
| 2026-09-05 | Series `marquee_image` often `null`; `image` may also be `null` with only `speaker_image` set. | Fallback chain marquee → image → speaker image. |
| 2026-09-05 | Talk `visibility_token` present on every talk (purpose unknown). | Ignored. |
| 2026-11-08 | Series X06 (Aspects of Buddhist Psychology) blurb has a stray `</p><p>` mid-sentence ("In this </p><p>fascinating series"), so `blurbText` breaks the sentence into two paragraphs. | Shown as given; fix the blurb on the site. |
| 2026-11-27 | Featured post "Sangharakshita Wanderer Monk" (`/api/v2/home` highlightedContent id 15): description reads "Vajratara explores Sangharakshita's years a a wondering monk" ("a a" should be "as a", "wondering" should be "wandering"). | Shown as given; fix the post on the site. |
| 2026-11-27 | The app's sign-in page on `sso.triratna.co` still shows "Create an account" and "Return to Free Buddhist Audio without logging in" (FBA said both would be hidden on the app's version). The second link leaves the sign-in sheet on the website with no way back to the app. | Nothing the app can do; needs the SSO app theme. |
| 2026-12-15 | Text FBA165 (`/api/v2/search/text`, `/texts/FBA165`): the title is a file name, "The-FWBO-and-Protestant-Buddhism" (hyphens for spaces). | Shown as given; fix the title on the site. **Fixed by FBA, checked 2026-12-28.** |
| 2026-12-15 | Texts FBA185, FBA186, FBA187: the titles end with the author ("How The FWBO Presents Itself by Vishvapani"), who is also given as the speaker, so transcript results show the name twice. FBA186 also looks like a second copy of FBA102. | Shown as given. |
| 2026-12-15 | Transcript HTML (`/texts/087?format=html`) starts with a `<b>` heading and a closing `</p>` with no opening `<p>`. | The reader ignores the unmatched tag. |
| 2026-12-16 | Text FBA165 (`/texts/FBA165?format=html`), and probably other texts converted from PDFs: 420,000 characters with no `<p>` tags at all, a `<br/>` after every printed line (4,798 of them), doubled spaces from justified print, page numbers left in the text as `<b>2</b>`, and every number in bold. | The reader joins the lines back into paragraphs and cuts any paragraph over 3,000 characters; the page numbers still show. Better fixed in the source HTML. **Fixed by FBA, checked 2026-12-28. 368 paragraphs now.** |
| 2026-12-20 | Talk LOC5903 "Åndedrætsmeditation På Dansk" (Advayasiddhi, 2023) is a Danish talk tagged `language: en`. It is offered under "More related talks" in Up next and on talk pages to listeners who ticked English only (seen after talk 131). | Shown as given; fix the talk's language on the site. **Fixed by FBA, checked 2026-12-28.** |
| 2026-12-20 | More texts whose title is a file name with hyphens for spaces, like FBA165 above: FBA158 "Peace-Is-A-Fire", FBA160 "The-Priceless-Jewel", FBA162 "Living-With-Kindness", FBA172 "Moving-Against-the-Stream" (seen in `/api/v2/search/text?q=metta`; there are probably others). | Shown as given; fix the titles on the site. **Fixed by FBA, checked 2026-12-28.** |
| 2026-12-28 | Text FBA162 "Living with Kindness" (`/texts/FBA162?format=html`): Pali words with accents are garbled by a font conversion, for example "Karaœîya" for Karaṇīya (13 times), "karuœã" for karuṇā, "Nirvãœa" for Nirvāṇa, "aparimãœaÃ" for aparimāṇaṃ. Searching for the right spelling can't find them, and Read aloud stumbles. | Shown as given; fix the characters in the source text (œ → ṇ, ã → ā, î → ī). |
| 2026-12-28 | Menu labels (`/api/v2/menu`) are all in lower case, including names: "adhisthana (england)", "barcelona (españa)", "amitabha & amitayus", "introducing buddhism: get started". One lacks its closing bracket: "cardiff (wales". | The app makes the first letter a capital, so it shows "Adhisthana (england)". Capitals in the labels would fix it. |
| 2026-12-28 | Subhuti: the collection page counts 891 talks, the speaker page 887. | Shown as given. |
| 2026-12-28 | "Akshobya" for Akshobhya in the titles of talks LOC1535 "The Mandala of the Five Buddhas - Talk 2 - Akshobya, Touching the Earth, Integration" and LOC2505 "Akshobya" (seen in `/api/v2/search?q=Akshobya`, which also returns four community recordings with the same spelling). A search for the right spelling can miss them. | Shown as given. |
| 2026-12-28 | Theme "Adhistana" (`/browse?th=Adhistana`) sits beside "Adhisthana" (`/browse?th=Adhisthana`) in `/api/v2/themes`: the same place name, one spelled without the h. | Not shown: the app's Themes are the collections. |
| 2026-12-28 | Speakers "Vajragupta (f)" and "Vajragupta (m)" in `/api/v2/speakers`: the marker that tells them apart is part of the name. | Shown as given. |
