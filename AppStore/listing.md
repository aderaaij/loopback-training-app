# App Store submission pack

Everything here is a candidate for you to review and enter in App Store Connect.
Nothing in this file has been entered anywhere. Texts for App Store Connect sit in
blocks like the ones below; `python3 AppStore/check-listing.py` counts each one
against its limit, so run it again after you change a text.

Apple's rules were read on 10 December 2026 and are linked where they are used;
the screenshot specifications and guidelines 2.3.3 and 2.4.1 were read on 25
December 2026.
Facts about the app come from the code at build 52 (commit `00e7aad` on `main`,
checked on 25 December 2026) and from the README. Where something is my
judgement and not a rule, it says so.

Three changes were on their way when this was written, and the pack describes
the app as if they were in: links to the privacy policy and the support page in
the app, Apple Watch screenshots, and new iPhone screenshots. Each place that
leans on one of them has a comment in the source of this file that starts with
`pending:`. Check those before you rely on the sentence next to them.

## What is left for you, in order

Decided already: the App Privacy answer is "Data Not Collected" (14 December
2026), and the privacy manifest in the app says the same. See
[App Privacy](#app-privacy).

1. **Declare your EU trader status.** It is not declared yet, and it is asked
   once per account, before the first submission. See
   [EU trader status](#eu-trader-status).
2. **Upload the build you will submit.** Build 52 has no link to the privacy
   policy, and guideline 5.1.1(i) asks for one "within the app in an easily
   accessible manner". The build that goes to review has to carry the links
   under Settings and on the sign-in screen.
   <!-- pending: the links are on the branch privacy-and-support-links (858a322), not on main. Check that they are merged and which build number carries them, and name that build here. -->
3. **Bring the privacy page up to date** with what the app reads and does
   today. The list is under [Open points](#open-points). Review reads the policy
   next to the Health permissions, so I would do this before submitting; that
   order is my judgement.
4. Choose a subtitle, read the description once as a stranger would, and choose
   which listing languages to add. See [Name and subtitle](#name-and-subtitle)
   and [Other languages](#other-languages).
5. In App Store Connect, **App Information**: subtitle, category, content
   rights, age rating.
6. **App Compliance**: the medical device declaration and the trader status.
7. **Pricing and Availability**: free, and the countries.
8. **App Privacy**: the policy URL and "No, we do not collect data from this
   app", then Publish.
9. **The version page**: the iPhone screenshots (`AppStore/screenshots/`) and
   the Apple Watch ones (`AppStore/screenshots/watch/`, under View All Sizes;
   see [Screenshots](#screenshots)), promotional text, description, keywords,
   support and marketing URL, copyright, the build, and the App Review
   information.
10. Check that the review server is up and that its sign-in works with the build
    you submit, on a phone with an empty Health app if you can, and with a
    paired Apple Watch if you can. Then submit.
11. On the day of release, switch the site's support page and the README from
    TestFlight to the App Store. See [URLs](#urls).

## Name and subtitle

Limits: name 2 to 30 characters, subtitle 30 characters
([App information](https://developer.apple.com/help/app-store-connect/reference/app-information/app-and-compliance-information)).
Guideline 2.3.7 says a subtitle must not "reference other apps, or make
unverifiable product claims", so no assistant is named here.

The name is settled:

```text name
Loopback – Running Coach
```

Subtitle candidates. The name already carries "running" and "coach", so the
subtitle is the place for the words the name lacks.

```text subtitle
Self-hosted AI training plans
```

Recommended. Says the three things a searcher cannot guess from the name:
self-hosted, an AI is involved, and it is about training plans.

```text subtitle
Self-hosted training plans
```

The same without "AI", if you would rather not suggest that an AI is built in.
It loses the one word people search for.

```text subtitle
Training plans on your watch
```

Leads with the result on the wrist. Does not say self-hosted, so the first
surprise comes in the description.

```text subtitle
Your AI's plan on your watch
```

The round trip in six words. Reads well, but carries neither "self-hosted" nor
"training".

## Promotional text

Limit: 170 characters. It can be changed at any time without a new version and
does not count for search
([Platform version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information)).

```text promo
Your AI assistant writes the plan, your Apple Watch gets the workouts, and each finished run goes back to a server you host yourself. Needs your own Loopback Server.
```

```text promo
Training plans from the AI assistant you already use, as structured workouts on your Apple Watch. Your data stays on a server you host yourself.
```

## Description

Limit: 4000 characters, plain text. Apple's advice: the first sentence is what
people read without tapping "more", no keyword lists, no prices
([Product page](https://developer.apple.com/app-store/product-page/)).
Two guidelines shape the middle part: 2.5.1 wants the HealthKit integration
named in the description, and 5.1.3(i) says "You must disclose the specific
health data that you are collecting from the device"
([Guidelines](https://developer.apple.com/app-store/review/guidelines/)).

```text description
Loopback takes the training plan your AI assistant writes, puts each structured workout on your Apple Watch, and sends your finished runs back so the next plan can build on them. It does more than read your data: the plan comes back to your wrist.

BEFORE YOU INSTALL
Loopback is the iPhone app for Loopback Server, open-source software that you host yourself, on a home server, a NAS or a rented server. There is no hosted service to sign up for, and the app does nothing without a server. You also need your own subscription to an AI assistant that can connect to your server, such as Claude or ChatGPT. There is no AI inside the app and no Loopback subscription.

WHY IT IS BUILT THIS WAY
• You use the assistant subscription you already have.
• You keep control over what data you expose. Training is always shared with your server. Recovery, Body, Daily activity and Nutrition are each a switch, and your assistant is offered only what you switched on.
• Your history lives on your own server. The developer of Loopback receives none of your data.

HOW IT WORKS
1. Your assistant writes a plan on your server, with your training history to go on.
2. Loopback schedules each workout on your Apple Watch: warm-up, intervals and cooldown, with pace or heart-rate alerts.
3. You run with the Workout app as usual. There is nothing to start in Loopback.
4. The finished workout uploads to your server in the background, with its route, splits, heart rate and running form, and is matched to the planned session.
5. Sleep and recovery data follow, if you share them.
6. Missed a session? Say why, then move it or skip it, and your assistant can adjust what comes next.

IN THE APP
• Your plan with its phases, your progress, and every planned workout step by step
• Move a run, skip it or do it today, with a reason your assistant can read
• A short check-in when a run came out shorter, longer or different from the plan
• An illness and injury log with a daily check-in
• Fuelling: save your gels and drinks, log what you took, plan a long run
• Shoes, and the distance on each pair
• A calendar of runs and strength sessions, also in iOS Calendar if you want
• Trends for mileage and missed sessions, and for nutrition if you share it
• A pace calculator in kilometres or miles
• Home Screen and Lock Screen widgets: your next run, and the days until your race
• An Apple Watch app and complication with your next runs and the week ahead
• Six colour themes, each light or dark, with an app icon to match
• Nine Siri and Shortcuts actions, such as "What's my next run in Loopback"

APPLE HEALTH
Loopback reads from Apple Health only the kinds of data you choose to share, and sends them only to your server:
• Training (required): workouts with their GPS routes, heart rate, running speed, power and form, and effort ratings, and your year of birth
• Recovery: sleep, resting heart rate, heart rate variability, respiratory rate, blood oxygen and wrist temperature
• Body: weight, body composition and VO2 max
• Daily activity: steps and energy burned
• Nutrition: food and drink you log in other apps
If you share Recovery and log an injury, you can ask to see your walking asymmetry and walking speed. They are read only then and stay on your iPhone.
Loopback writes nothing to Apple Health. Your health data is never used for advertising and is not stored in iCloud.

GOOD TO KNOW
• You need iOS 26, an Apple Watch for the workouts, and a Loopback Server. The setup guide is at loopback.ardenlab.dev/docs
• The app reaches your server over your home network, a private network such as Tailscale, or the internet. Use HTTPS whenever the connection leaves a network you trust.
• Loopback gives no medical advice. If you have a health condition, talk to a doctor before you start a training programme.
• Open source under the MIT licence. Loopback is not affiliated with Anthropic or OpenAI.
```

Notes on this text:

- It names Claude and ChatGPT once, as examples of what the server works with.
  Guideline 2.3.7 warns against packing metadata with "popular app names"; one
  factual mention with a no-affiliation line is my judgement of what is safe. The
  version without names: "an AI assistant that can connect to your server".
- "your year of birth" is there because the app reads the date of birth from
  Apple Health during onboarding and sends the year to the server as a note for
  the coach (`OnboardingModel.swift`). If you take that out of the app, take it
  out here.
- Running speed, power and form are named now. The Training group asks Apple
  Health for running speed, power, stride length, vertical oscillation and
  ground contact time (`DataDomains.swift`); at build 25 it did not, and the
  text left them out. Cadence is made of steps and so goes only while Daily
  activity is shared; the text does not name it. I read this in the code and did
  not try it on a phone.
- The sentence on walking is there because the app can read walking asymmetry
  and walking speed during an injury (`WalkingStore.swift`), and 5.1.3(i) wants
  the specific data named. The app shows them and does not send them.
- New since build 25, one line each: the widgets, the Apple Watch app with its
  complication, and the themes. Left out to keep the length: a run as a picture
  or a GPX file, the race day pacer, time away, the reminders, recovery trends,
  heart-rate zones and running form on a run's page. The text went from 3,469
  to 3,893 characters, which is 3,943 bytes should App Store Connect count
  those, so the next new line means dropping one.
- "Nine Siri and Shortcuts actions" counts the App Shortcuts in
  `LoopbackShortcuts.swift`, the ones with a spoken phrase. Four more actions
  are in the Shortcuts app only.
- It promises no demo.

## Keywords

Rules, from Apple's pages: 100 characters in all (the reference page says 100
bytes, so an accented letter counts twice), terms separated by commas with no
space after them, each keyword longer than two characters, no words that are
already in the name, the subtitle or the category, no plurals of a word already
there, no generic words such as "app", and no "competing app names" or "names of
other apps or companies"
([Search](https://developer.apple.com/app-store/search/),
[Platform version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information)).
"AI" and "5k" are two characters and so cannot be keywords of their own.

English, written for the recommended subtitle:

```text keywords
marathon,half,10k,run,workout,interval,watch,pace,race,selfhosted,homelab,open source,mcp,sleep,hrv
```

Spare words to swap in: `recovery`, `tempo`, `schedule`, `structured`, `nas`
(three letters), `trainer`, and for the widgets and the watch app `widget` and
`complication`. If you choose a subtitle without "training" or "plans", add
`training,plan`. No search volumes were available to me: the words
come from what the app does and from how people name this kind of product, not
from measured demand.

## Other languages

How Apple's listing languages work
([Localize app information](https://developer.apple.com/help/app-store-connect/manage-app-information/localize-app-information),
[App Store localizations](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations)):

- A listing language is separate from the languages of the app itself. Adding one
  for a language the app is not in is allowed, and it is a choice to make on
  purpose: someone who finds the app in one language and opens an app in
  another has been told something that is not quite true.
- When you add a language, everything defaults to the primary language "except
  for the description and keywords". So each added language needs its own
  description, even if that is the English one pasted in.
- Keywords in a language are searched in every storefront that supports it.
  From Apple's table: Dutch is used in the Netherlands, Belgium and Suriname;
  Portuguese (Portugal) only in Portugal; Spanish (Spain) only in Spain; Spanish
  (Mexico) in Mexico, 17 other storefronts in Latin America and the Caribbean,
  and the United States.

What changed since build 25: the app itself is now in Dutch, Portuguese
(Portugal) and Spanish (Spain), all three complete. At build 52
`Localizable.xcstrings` has 1,269 texts in each, with one Portuguese text still
marked for review, and the Siri phrases and the permission texts are in all
three. The store will list English, Dutch, Portuguese and Spanish as the app's
languages; I expect that from how the store reads a build and have not seen it
confirmed.

What I would do: add **Dutch**, **Portuguese (Portugal)** and **Spanish
(Spain)**, since someone who finds the app in one of them now opens an app in
that language. Each needs a description, and this pack has the English one
only: paste that in until there is a translation, or leave a language out until
there is. A Dutch subtitle over an English description is allowed and a little
odd; which of the two you prefer is yours to choose. The one argument for
adding Spanish (Mexico) as well is the second set of keywords it gives in the
United States storefront. The app's Spanish is Spain's (`es-ES`), and I did not
check what a phone set to Latin American Spanish shows.

The name stays "Loopback – Running Coach" in every language. The texts below
are mine and unreviewed by a native speaker, except that the Dutch follows your
word choices ("self-hosted" stays English, "schema" for a training plan). No
English subtitle or keyword changed since build 25, so these did not change
either, apart from the order of the two Portuguese subtitles.

### Dutch

```text subtitle
Self-hosted AI-trainingsschema
```

```text subtitle
Trainingsschema op je Watch
```

```text keywords
hardlopen,hardloopschema,marathon,halve,10km,workout,interval,horloge,tempo,wedstrijd,homelab,mcp
```

### Portuguese (Portugal)

To be checked by joaorua. The app's own Portuguese is complete since 22
December: you filled in what was missing with their words and asked them to
read it over (issue #76). The store texts below have not been read by them.

The first subtitle is first because it is what the app and the dashboard say
for "Self-hosted training"; the dashboard is joaorua's own translation. The
second, with "autoalojados", came first at build 25, and neither the app nor
the dashboard uses that word. Putting it second is my judgement.

```text subtitle
Treino em servidor próprio
```

```text subtitle
Planos de treino autoalojados
```

```text keywords
corrida,correr,maratona,meia,10km,5km,treinador,intervalos,ritmo,relógio,prova,sono,homelab,mcp
```

### Spanish

The same texts would serve Spanish (Spain) and Spanish (Mexico). The app says
"Entrenamiento autoalojado" for "Self-hosted training" and "planes de
entrenamiento" for training plans. "Planes de entrenamiento autoalojados" is 36
characters, so the first subtitle keeps the short form "entreno". One thing for
the native reader: "Entreno" is also what Apple's Workout app is called in
Spanish, and the app uses the word for that.

```text subtitle
Planes de entreno autoalojados
```

```text subtitle
Entrena con tu propio servidor
```

```text keywords
correr,carrera,maratón,10k,entrenador,intervalos,ritmo,reloj,sueño,homelab,mcp,código abierto
```

## URLs

Checked on 25 December 2026; each answered 200.

| Field | URL | What it holds |
| --- | --- | --- |
| Support URL | `https://loopback.ardenlab.dev/support/` | An email address, the two issue trackers, and answers to common questions. Apple asks that it "lead to actual contact information". |
| Marketing URL (optional) | `https://loopback.ardenlab.dev/` | The landing page. |
| Privacy Policy URL | `https://loopback.ardenlab.dev/privacy/` | The policy, effective 23 December 2026. |

The app links to the same privacy and support addresses, under Settings, and to
the privacy policy on the sign-in screen.
<!-- pending: on the branch privacy-and-support-links (858a322) the two addresses are in OpenHealthSync/Models/SiteLinks.swift. Check after the merge that they equal the table above. -->

The support page sends people to TestFlight for the app, and so does the
README. Change both to the App Store once the app is live; the support page is
a change to the site, not to this repository.

## Screenshots

Apple's page, read on 25 December 2026: at least one and at most ten
screenshots per device size, as `.png`, `.jpg` or `.jpeg`, without
transparency
([Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)).
Guideline 2.3.3 wants them to show the app in use.

**iPhone.** `AppStore/screenshots/` holds five at 1320 × 2868, one of the
sizes Apple accepts for the large iPhones; smaller iPhones get them scaled. The
app is for iPhone only (`TARGETED_DEVICE_FAMILY = 1`), so no iPad set is asked
for.
<!-- pending: the five iPhone screenshots are being retaken. Check that AppStore/screenshots/01.png to 05.png are the new ones, that there are still five, and that they are still 1320 × 2868. -->

**Apple Watch.** The app carries a watch app (`LoopbackWatch`), and Apple's
page marks Apple Watch screenshots "Required for Apple Watch apps". I read that
as covering a watch app that comes inside an iPhone app; the page does not say
it in those words, and I could not look at the version page in App Store
Connect to see whether it asks. One size is enough: Apple accepts 422 × 514,
410 × 502, 416 × 496, 396 × 484, 368 × 448 and 312 × 390 pixels, and the size
you pick has to be the same in every listing language.
`AppStore/screenshots/watch/` holds three plain captures of the watch app at
416 × 496. On the version page they go in under View All Sizes.
<!-- pending: the Apple Watch screenshots are being made in another change, and "under View All Sizes" is that change's word, not something I read. Check that AppStore/screenshots/watch/ exists with three captures of 416 × 496 and no alpha channel. -->

## Category, age rating, copyright, price, availability

**Category.** Primary: Health & Fitness, which Apple describes with "workout
tracking, running" among its examples and which matches
`LSApplicationCategoryType` in `Info.plist`. Secondary: Sports, or none; my
judgement is that Sports adds a little reach and costs nothing
([Categories](https://developer.apple.com/app-store/categories/)).

**Content rights.** The app shows only the user's own data and Apple's maps, so
the answer is that it does not contain, show or access third-party content. My
reading of the question; the page gives no finer rule.

**Age rating.** The questionnaire changed in 2025: it now asks about in-app
controls, capabilities and content, and gives 4+, 9+, 13+, 16+ or 18+
([Age ratings](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions),
[Set an app age rating](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating)).
The answers that are true for this app:

| Question | Answer | Why |
| --- | --- | --- |
| Parental Controls | No | None in the app. |
| Age Assurance | No | None in the app. |
| Unrestricted Web Access | No | The app has no browser and shows no web pages. The links to the privacy policy and the support page open in Safari. |
| User-Generated Content | No | Nothing a user writes is shown to other users. |
| Social Media | No | |
| Messaging and Chat | No | Users cannot contact each other. |
| Shared Location | No | Routes of finished workouts go to the user's own server. No location is shared with another person. My reading; "Yes" would still give 4+ in most regions. |
| Advertising | No | |
| Profanity, Horror, Alcohol/Tobacco/Drugs, Dating | None | |
| Medical or Treatment Information | None | Apple means "diagnoses or guidance around the management of medical conditions". The illness and injury log records what the user enters and asks "How are you today?"; it gives no diagnosis, medication or treatment. New since build 25: during an injury the app can show how even and how fast the user walks next to their own usual, and it says nothing about being healed or ready to run. My judgement is that the answer stays None. This is the answer that needs care: "Infrequent" would make the rating 13+. |
| Health or Wellness Topics | Yes | Apple's examples are "calorie tracking, dieting advice, or exercise recommendations". The app shows training plans and, if shared, recovery and nutrition figures. |
| Sexuality or Nudity, Violence | None | |
| Gambling, Simulated Gambling, Loot Boxes | None | |
| Contests | None | Nobody competes with anybody. |
| Age Categories and Override | Not Applicable | Not made for kids, no reason to raise it. |

<!-- pending: "open in Safari" in the Unrestricted Web Access row holds for the branch privacy-and-support-links (858a322), where the links are SwiftUI Link views. Check that the merged change still opens them outside the app and not in a web view inside it. -->

Result: **9+** (A10 in Brazil, All in Korea, 12+ in Vietnam). Nike Run Club and
Runkeeper showed 9+ in the United States store on 10 December 2026; Strava and
TrainingPeaks showed 13+. If you answer "No" to Health or Wellness Topics the result is 4+, but
I do not think that answer is true.

**Regulated medical device.** Apps in Health & Fitness that are available in
the EU, UK or US must say whether they are a regulated medical device. The app
has no clearance, registration or CE mark and makes no medical claim: **No**
(App Compliance → Regulated Medical Devices;
[Apple's page](https://developer.apple.com/help/app-store-connect/manage-app-information/declare-regulated-medical-device-status)).

**Copyright.** Apple adds the © itself:

```text
2026 Arden de Raaij
```

**Price.** Free. No in-app purchases, so the Paid Apps Agreement is not needed
([Set a price](https://developer.apple.com/help/app-store-connect/manage-app-pricing/set-a-price)).

**Availability.** All countries or regions is the simple choice
([Availability](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/manage-availability-for-your-app-on-the-app-store)).
One exception to look at: Apple's compliance page says some apps need an ICP
filing number to be on the store in China mainland. I did not establish whether
this app does; leaving China mainland out avoids the question.

**Release.** I would choose manual release, so the site and the README can
switch from TestFlight to the App Store at the same moment.

## App Review information

**Sign-in required:** yes. The username and password go in the two fields; the
server address has no field of its own and goes in the notes.

Where the values come from: the review server is the deployment described in
`deploy/demo/README.md` of the server repository. Its address is the public
hostname you gave it, and the account is `DEMO_ATHLETE_USERNAME` and
`DEMO_ATHLETE_PASSWORD` in that deployment's `.env` file. If you entered them
for TestFlight's beta review they are also in App Store Connect under
TestFlight → Test Information. They do not belong in this repository.

The build needs Loopback Server 0.1.59 or later (`requiredServerVersion` in
`ServerHealth.swift`). On 25 December 2026 the review server answered 0.1.63
on `/api/health`. That deployment takes the server's latest release at each
nightly reset, so the number moves by itself. A newer patch release is fine:
the app warns about a server older than it needs, or a whole minor version
ahead of it.

**Contact:** your name, phone number and email, entered by you.

**Notes** (limit 4000 bytes). Replace the placeholder in angle brackets:

```text notes
Loopback is the client for Loopback Server, open-source software that each user hosts themselves (https://github.com/aderaaij/loopback-training-server). It is one half of a self-hosted product, like the App Store clients of Nextcloud, Jellyfin and Home Assistant. The developer runs no backend for it. For this review I run a demonstration server with made-up data.

SIGNING IN
On the sign-in screen choose https and enter:
Server: <address of the review server>
Username and password: as in the sign-in fields of this submission.
The app then asks for Apple Health access, notifications and permission to schedule workouts on Apple Watch. Health data on the test device is uploaded to the review server, which is wiped and refilled every night.

WHAT YOU WILL SEE
Three tabs: Training (the plan, the planned sessions, the calendar), Plans and Trends. Settings is the gear on Training.
Finished runs and their maps come from Apple Health on the device, so a device without workouts shows planned sessions only. Putting a workout on Apple Watch needs a paired watch; without one the sessions are still listed.

APPLE WATCH APP AND WIDGETS
The watch app and its complication show the next planned runs, handed over by the signed-in iPhone app. The watch app has no sign-in, makes no network request, reads no Health data and records nothing; its button opens the run in Apple's Workout app. The widgets draw from a file the iPhone app writes (App Group).

ACCOUNT DELETION (5.1.1(v))
The app does not support account creation. It has no sign-up: it signs in to an account that already exists on the user's own server. Accounts are made on that server's own web pages, by its administrator or by a person the administrator invites. The administrator controls them and can delete an account with all its data there. The developer has no account system and no access to any user's server, so there is no account in the developer's records to delete. Settings > Account > Sign Out revokes the phone's access token on the server and removes it from the device.

HEALTHKIT
Read only: the app asks for no write access and writes nothing to Health. Training data (workouts, routes, heart rate, running speed, power and form, effort ratings, and the date of birth for the year of birth) is required. Recovery, Body, Daily activity and Nutrition are optional, chosen in onboarding and under Settings. The data goes to the user's own server and nowhere else. Walking asymmetry and speed are read only when the user asks to see them during an injury, and stay on the phone. Health data is never used for advertising, marketing or data mining, is shared with no third party and is not stored in iCloud.
HealthKit background delivery uploads a workout once it is saved, and the shared daily figures; the app declares no background modes.

LOCAL NETWORK AND ATS
Many users reach their server on a home or private network at an address such as http://192.168.1.20:8001, with no public certificate. These addresses are unknown when the app is built, so no exception domains can be listed. That is why NSAllowsArbitraryLoads is set and why the app asks for local network access. The sign-in screen offers https, and the privacy policy tells users to use it outside a network they control. The app loads no web content.

OTHER
Camera: only to scan the sign-in QR code of the user's server, a link on loopback.ardenlab.dev (the associated domain). Calendar: only if the user switches on "Show in iOS Calendar"; full access, because the app updates and removes the events it added. Photos: add only, to save the picture of a run. Notifications: local only. The privacy policy is linked in Settings and on the sign-in screen. No AI model is in the app and it sends nothing to an AI provider; users connect their own assistant to their own server. No purchases, ads, analytics or tracking. Source code: https://github.com/aderaaij/loopback-training-app
```

<!-- pending: "The privacy policy is linked in Settings and on the sign-in screen" in the notes holds once the links are in the build you submit. The brief for this pack placed them under Settings, Account; on the branch privacy-and-support-links (858a322) they are in a section About on the Settings screen itself, and the wording above fits both. -->

What changed in the notes since build 25, and why:

- **Apple Watch app and widgets** are new in the app, so they have a paragraph.
  A reviewer with a paired watch will find a second app there that never asks
  to sign in.
- **Accounts.** The notes said accounts are made by the administrator. Since
  Loopback Server 0.1.35 the administrator can also invite a person with a
  link, and that person picks a username and password on a page of the server.
  See the paragraph on account deletion below.
- **HealthKit.** "Asks for no write access" is from the code: every request to
  Apple Health passes an empty set of types to write
  (`HealthMetricsSyncer.swift`, `WalkingStore.swift`), and the one piece of
  code that writes to Health, the seeder, is compiled into debug builds only.
  The Release build still carries a purpose string for writing ("Loopback does
  not add or change data in Apple Health…"). The notes kept of the first
  upload, on 11 November, say App Store Connect refused it without that key; I
  did not try an upload without it.
- **Permissions** that were missing: notifications (asked after sign-in, all of
  them local), adding to Photos (the picture of a run), the associated domain
  (the sign-in QR code), and why Calendar access is full access.
- **Shorter elsewhere** to stay inside 4000 bytes: "why the app needs a server"
  is now a sentence in the first paragraph, and the list of screens is one
  line.

What the notes were checked against: a Release build for the simulator of
commit `00e7aad`, made on 25 December 2026. Its `Info.plist` has purpose
strings for reading Health, writing Health, the camera, full access to
calendars, the local network and adding to Photos, `NSAllowsArbitraryLoads`,
the URL scheme `loopbacktraining` and six alternate app icons, and no
background modes. The entitlements files give the app HealthKit, HealthKit
background delivery, the associated domain `applinks:loopback.ardenlab.dev`
and the App Group; the widget extension, the watch app and the watch app's
widget extension have the App Group and nothing else. The privacy manifest
declares no tracking, no collected data, and `UserDefaults` with reason
`CA92.1`.

What I could not check and you should, on a phone with an empty Health app
signed in to the review server:

- What the app asks after sign-in, and in which order. The review account has a
  plan, so as I read `OpenHealthSyncApp.swift` it skips the onboarding
  questions and shows at most the one about what to share, then the Apple
  Health sheet, then the questions about notifications and the watch.
- What the Training tab shows there, and that the app can be used after
  declining Health access.
- The watch app on a paired Apple Watch: that the next runs arrive and that
  Open in Workout opens one.
- That the app runs on an iPad. Guideline 2.4.1 says "iPhone apps should run on
  iPad whenever possible", and as far as I know review can happen on one. The
  app is for iPhone only and I have not seen it on an iPad.

The account-deletion argument is about who controls the account, not about who
stores the data: "we hold no data" is not what the guideline asks. Apple's own
wording supports the reading, since it binds apps "that support account
creation" and describes deletion as removing "the account from the developer's
records"
([5.1.1(v) guidance](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion)).

One fact under that argument is different from what the notes said at build
25. A person who was invited makes their own account, on a page of the server
they were invited to. That is still not account creation in the app, and the
page is the user's server's, not yours. But that person cannot delete the
account themselves: deleting is the administrator's, in the dashboard, for an
account that was deactivated first. Whether that weakens the argument is a
judgement, and mine is that it does a little. If review disagrees, the fallback
is a delete button in the app backed by a new server endpoint; neither exists
today.

## App Privacy

Decided on 14 December 2026: **Data Not Collected**. The privacy manifest in
the app says the same: `NSPrivacyCollectedDataTypes` is empty and
`NSPrivacyTracking` is false (`OpenHealthSync/PrivacyInfo.xcprivacy`). What is
left is entering it.

Apple's definition: "'Collect' refers to transmitting data off the device in a
way that allows you and/or your third-party partners to access it for a period
longer than what is necessary to service the transmitted request in real time",
where third-party partners are "analytics tools, advertising networks,
third-party SDKs, or other external vendors whose code you've added to your app"
([App privacy details](https://developer.apple.com/app-store/app-privacy-details/)).
The app sends data only to the server the user set up. You never have access to
it, and no third party's code in the app receives it.

To enter:

1. App Privacy → Privacy Policy → Edit: enter the privacy policy URL. Leave the
   privacy choices URL empty.
2. App Privacy → Get Started.
3. Choose "No, we do not collect data from this app", then Save.
4. Publish.

The product page then says "Data Not Collected: The developer does not collect
any data from this app", which is what the privacy page says under "What the
developer collects".

This is what other self-hosted clients publish. Read from their United States
product pages on 10 December 2026: Nextcloud, Immich, Swiftfin, Finamp and
plappa show Data Not Collected. So do three apps whose whole purpose is to send
precise location to the user's own server (OwnTracks, Traccar Client, Overland)
and one that sends Apple Health data to an address the user enters (Health Auto
Export). Home Assistant lists only its own usage analytics. Each of those pages
also says "This information has not been verified by Apple", so they show what
is published and has stayed published, not that Apple examined it.

It stops being true the day you run a server that other people's phones upload
to. The review server is the one such case today, and the privacy page already
tells people not to sign in to it with their own data.

Two things were added after the decision that take something elsewhere than
the user's server. My reading is that neither changes the answer. The watch app
gets the next planned runs from the user's own iPhone and passes them on to
nobody. And a map, on a run's page or behind the picture of a run, makes the
phone ask Apple Maps for that area; Apple Maps is part of iOS, not code added
to the app, and the privacy page describes it.

**If review questions the answer**, the fallback is to declare everything the
app sends. Choose "Yes, we collect data from this app" and select the types
below. For each: purpose **App Functionality** only, linked to the user's
identity **Yes**, used for tracking **No**.

| Data type | What it covers |
| --- | --- |
| Health | Sleep, heart rate, HRV, weight, nutrition and the rest from Apple Health; the illness and injury log |
| Fitness | Workouts, splits, effort, the training plan |
| Precise Location | Workout routes. Apple's line is "a latitude and longitude with three or more decimal places", and routes are sent at the resolution Apple Health holds them |
| User ID | The username on the user's server |
| Other User Content | Free-text notes and reasons the user types |

The manifest would then need the same five types in the next build, and the
privacy page a paragraph that explains why the store lists data that the
developer never receives. Answers can be changed at any time without a new
build ("you do not need to submit an app update in order to change your
answers"), so that move can be made the same day.

**Tracking:** no. The app has no advertising or analytics code.

## EU trader status

This is your decision, and none of this is legal advice. On 25 December 2026
it was not declared yet, going by what this pack was told; I cannot see the
account.

What it is: the EU's Digital Services Act makes Apple show contact details for
every "trader" who distributes apps in the EU. App Store Connect asks every
account to say whether it is one, also when no app is sold in the EU
([Apple's page](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements)).

What becomes public:

- **Trader:** as an individual you enter an address or P.O. box, a phone number
  and an email address, and Apple shows them on the app's product page in the 27
  EU countries. Apple verifies the email and phone and asks for a document that
  shows the address.
- **Not a trader:** nothing is shown. Apple tells people in the EU that
  consumer rights "won't apply to contracts between you and them".

Who is a trader, in Apple's words: a person "acting … for purposes relating to
his or her trade, business, craft or profession". Apple lists what to weigh:
whether the app makes revenue (purchases, a price, ads), whether you engage in
commercial practices towards consumers, whether you are registered for VAT, and
whether you develop the app in connection with your profession. And: "if you're
a hobbyist and you developed your app with no intention of commercializing it,
you may not be considered a trader." Against that: "if you have a legal status
associated with a business activity, that would suggest you may be a trader."

What is typical: a free, open-source app with no purchases, no ads and no
revenue, published by a private person, fits Apple's hobbyist example, and
"This is not a trader account" is the usual declaration for such projects. Two
things would point the other way and only you know them: if the developer
account is also used for paid work or a registered business, and if you plan to
charge for anything connected to Loopback. The status can be set per app later,
so a future paid app need not change this one.

Where: Business → Agreements → Compliance → Digital Services Act → Complete
Compliance Requirements.

## Export compliance

`Info.plist` already has `ITSAppUsesNonExemptEncryption` set to `NO`, and a
Release build of build 52 carries it. That tells App Store Connect that the
app, "including any third-party libraries you link against", uses no encryption
or only exempt encryption, and it skips the encryption questions on every
upload
([Apple's documentation](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption)).

That holds as far as I can see: the app's own code uses HTTPS through
`URLSession` and the iOS Keychain, both part of the system, and the one package
it links (Pulse, a network log for debug builds) uses Apple's own CryptoKit and
CommonCrypto. Apple's page adds that with exempt encryption "you might
alternatively be required to submit a year-end self-classification report to
the U.S. government"; I did not work out whether that applies to you
([Complying with encryption export regulations](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations)).

## Open points

Checked again at build 52. None is fixed here. Three points of build 25 are
gone: the app now asks Apple Health for the running dynamics it sends,
Portuguese is complete, and the app links to its privacy policy.
<!-- pending: the third holds once the branch privacy-and-support-links (858a322) is merged and in the build you submit. Build 52 has no such link. -->

- **The privacy page is behind the app.** This is the page of 23 December
  2026, read from the site's source and from the live page on 25 December,
  held against what the app reads and sends at build 52:
  - It does not mention the **date of birth**. The app asks Apple Health for it
    during onboarding and sends the year of birth and the age to the server as
    a note for the coach (`OnboardingModel.swift`, `DataDomains.swift`). Either
    the page gains a line or the app stops.
  - It describes **a diagnostic network log** "kept on your device". Release
    builds have none: the log and its screen are compiled into debug builds
    only (`WorkoutAPIClient.swift`, `AdvancedSettingsView.swift`).
  - It does not mention **the Calendar option** ("Show in iOS Calendar"), which
    writes the titles, times and notes of planned sessions to a calendar named
    Loopback in the phone's default calendar account, and that account may
    sync (`CalendarSync.swift`).
  - It covers the watch app and not **the widgets**, which show the next runs
    and the race on the Home Screen and the Lock Screen, from a file the app
    keeps on the phone and removes on sign-out.
  - It says that data already synced "stays on your Loopback Server until it is
    deleted there". Sleep, weight, body fat, lean body mass and VO2 max that
    the user **deletes in Apple Health** now leave the server too
    (`HealthDeletionSync.swift`). For that the app keeps a list on the phone of
    what each reading was, outside the phone's backup.
  - Under Training it does not say that a workout is sent with **what Apple
    Health noted about it**: its metadata as Health holds it, such as the
    temperature and humidity and whether it was indoors
    (`WorkoutExtractor.swift`).
  - It names what the user types by examples. Not among them: the
    **onboarding answers** (the goal and its date, whether 30 minutes of
    running is possible, earlier injuries, the days available), **shoes**, and
    the **strength app** named in Settings, which the server is told.
  - Smaller, and my judgement whether the page needs them: the user's
    **heart-rate zones**, read with a workout on iOS 27 and only shown
    (`HeartRateZones.swift`); the **GPX file** of a run, made on the phone and
    sent where the user sends it, like the picture that does have a paragraph;
    **notifications**, all made on the phone; **Siri and Shortcuts**, where
    Apple handles what is said; and the button that opens the user's assistant
    app, which puts a message on the **clipboard** for them to paste.
- **Accounts by invitation.** The account-deletion note rests on the app having
  no account creation. That still holds, but a person can now make their own
  account on a page of the server, and cannot delete it without the
  administrator. See [App Review information](#app-review-information).
- **Pulse is linked into release builds.** Its code is used only in debug
  builds, yet the Release build for the simulator made on 25 December contains
  it: some 29,000 symbols with Pulse in their name, and nothing that calls
  them. I did not look inside an archive made for the store. Unlinking it from Release
  would make "no third-party code" literally true.
- **The listing has one description, in English.** The app is in four
  languages now, and a listing language that is added needs a description of
  its own. See [Other languages](#other-languages).
- **Guideline 5.1.1(ix)** says apps "that require sensitive user information
  should be submitted by a legal entity". Many health apps in the store come
  from individual developers, so I mention it only as something a reviewer
  could raise.

## Counts

From `python3 AppStore/check-listing.py` on the texts above. Apple states the
keyword and review-note limits in bytes, the others in characters.

| Field | Text starts | Characters | Bytes | Limit |
| --- | --- | ---: | ---: | --- |
| Name | Loopback – Running Coach | 24 | 26 | 30 characters |
| Subtitle | Self-hosted AI training plans | 29 | 29 | 30 characters |
| Subtitle | Self-hosted training plans | 26 | 26 | 30 characters |
| Subtitle | Training plans on your watch | 28 | 28 | 30 characters |
| Subtitle | Your AI's plan on your watch | 28 | 28 | 30 characters |
| Promotional text | Your AI assistant writes the plan… | 165 | 165 | 170 characters |
| Promotional text | Training plans from the AI assistant… | 144 | 144 | 170 characters |
| Description | Loopback takes the training plan… | 3893 | 3943 | 4000 characters |
| Keywords, English | marathon,half,10k… | 99 | 99 | 100 bytes |
| Subtitle, Dutch | Self-hosted AI-trainingsschema | 30 | 30 | 30 characters |
| Subtitle, Dutch | Trainingsschema op je Watch | 27 | 27 | 30 characters |
| Keywords, Dutch | hardlopen,hardloopschema… | 97 | 97 | 100 bytes |
| Subtitle, Portuguese | Treino em servidor próprio | 26 | 27 | 30 characters |
| Subtitle, Portuguese | Planos de treino autoalojados | 29 | 29 | 30 characters |
| Keywords, Portuguese | corrida,correr,maratona… | 95 | 96 | 100 bytes |
| Subtitle, Spanish | Planes de entreno autoalojados | 30 | 30 | 30 characters |
| Subtitle, Spanish | Entrena con tu propio servidor | 30 | 30 | 30 characters |
| Keywords, Spanish | correr,carrera,maratón… | 93 | 96 | 100 bytes |
| Review notes | Loopback is the client for… | 3927 | 3927 | 4000 bytes |
