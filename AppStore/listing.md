# App Store submission pack

Everything here is a candidate for you to review and enter in App Store Connect.
Nothing in this file has been entered anywhere. Texts for App Store Connect sit in
blocks like the ones below; `python3 AppStore/check-listing.py` counts each one
against its limit, so run it again after you change a text.

Apple's rules were read on 10 December 2026 and are linked where they are used.
Facts about the app come from the code at build 25 and from the README. Where
something is my judgement and not a rule, it says so.

## What is left for you, in order

1. **Decide the App Privacy answer**: "Data Not Collected" (recommended) or the
   cautious list. See [App Privacy](#app-privacy). The privacy manifest in the app
   has to say the same, and a change to it needs a new build.
2. **Decide your EU trader status.** See [EU trader status](#eu-trader-status).
   It is asked once per account, before the first submission.
3. **Put a link to the privacy policy in the app** before submitting. Guideline
   5.1.1(i) asks for one "within the app in an easily accessible manner", and the
   app has none today. This needs a build. See [Open points](#open-points).
4. **Bring the privacy page up to date** with what the app reads (year of birth,
   the Calendar option). See [Open points](#open-points).
5. Choose a subtitle, read the description once as a stranger would, and choose
   which listing languages to add. See [Name and subtitle](#name-and-subtitle)
   and [Other languages](#other-languages).
6. In App Store Connect, **App Information**: subtitle, category, content
   rights, age rating.
7. **App Compliance**: the medical device declaration and the trader status.
8. **Pricing and Availability**: free, and the countries.
9. **App Privacy**: the policy URL and the questionnaire, then Publish.
10. **The version page**: screenshots (`AppStore/screenshots/`, and the Apple
    Watch ones in `AppStore/screenshots/watch/` under View All Sizes),
    promotional text, description, keywords, support and marketing URL,
    copyright, the build, and the App Review information.
11. Check that the review server is up and that its sign-in works with the build
    you submit, on a phone with an empty Health app if you can. Then submit.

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
4. The finished workout uploads to your server in the background, with its route, splits and heart rate, and is matched to the planned session.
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
• Nine Siri and Shortcuts actions, such as "What's my next run in Loopback"

APPLE HEALTH
Loopback reads from Apple Health only the kinds of data you choose to share, and sends them only to your server:
• Training (required): workouts with their GPS routes, heart rate and effort ratings, and your year of birth
• Recovery: sleep, resting heart rate, heart rate variability, respiratory rate, blood oxygen and wrist temperature
• Body: weight, body composition and VO2 max
• Daily activity: steps and energy burned
• Nutrition: food and drink you log in other apps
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
- It lists route, splits and heart rate for a finished run and leaves out
  cadence, power and the other running dynamics. See [Open points](#open-points)
  for why.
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
(three letters), `trainer`. If you choose a subtitle without "training" or
"plans", add `training,plan`. No search volumes were available to me: the words
come from what the app does and from how people name this kind of product, not
from measured demand.

## Other languages

How Apple's listing languages work
([Localize app information](https://developer.apple.com/help/app-store-connect/manage-app-information/localize-app-information),
[App Store localizations](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations)):

- A listing language is separate from the languages of the app itself. Adding one
  for a language the app is not in is allowed, and it is a choice to make on
  purpose: someone who finds the app in Spanish and opens an English app has
  been told something that is not quite true.
- When you add a language, everything defaults to the primary language "except
  for the description and keywords". So each added language needs its own
  description, even if that is the English one pasted in.
- Keywords in a language are searched in every storefront that supports it.
  From Apple's table: Dutch is used in the Netherlands, Belgium and Suriname;
  Portuguese (Portugal) only in Portugal; Spanish (Spain) only in Spain; Spanish
  (Mexico) in Mexico, 17 other storefronts in Latin America and the Caribbean,
  and the United States.

What I would do: add **Dutch** now, since the app is fully in Dutch. Add
**Portuguese (Portugal)** when the app's translation is further along (131 of 872
texts in build 25), with joaorua's wording: the reply on issue #76 said you
would ask them for the store text. Leave **Spanish** until the app is in
Spanish; the one argument for adding Spanish (Mexico) sooner is the second set
of keywords it gives in the United States storefront.

The name stays "Loopback – Running Coach" in every language. The texts below
are mine and unreviewed by a native speaker, except that the Dutch follows your
word choices ("self-hosted" stays English, "schema" for a training plan).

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

To be checked by joaorua, whose word list this follows (corrida, treino, ritmo,
"autoalojado").

```text subtitle
Planos de treino autoalojados
```

```text subtitle
Treino em servidor próprio
```

```text keywords
corrida,correr,maratona,meia,10km,5km,treinador,intervalos,ritmo,relógio,prova,sono,homelab,mcp
```

### Spanish

The same texts would serve Spanish (Spain) and Spanish (Mexico).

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

Checked on 10 December 2026; each answered 200.

| Field | URL | What it holds |
| --- | --- | --- |
| Support URL | `https://loopback.ardenlab.dev/support/` | An email address, the two issue trackers, and answers to common questions. Apple asks that it "lead to actual contact information". |
| Marketing URL (optional) | `https://loopback.ardenlab.dev/` | The landing page. |
| Privacy Policy URL | `https://loopback.ardenlab.dev/privacy/` | The policy, effective 7 December 2026. |

The support page sends people to TestFlight for the app. Change that to the App
Store once the app is live; that is a change to the site, not to this
repository.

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
| Unrestricted Web Access | No | The app has no browser and loads no web pages. |
| User-Generated Content | No | Nothing a user writes is shown to other users. |
| Social Media | No | |
| Messaging and Chat | No | Users cannot contact each other. |
| Shared Location | No | Routes of finished workouts go to the user's own server. No location is shared with another person. My reading; "Yes" would still give 4+ in most regions. |
| Advertising | No | |
| Profanity, Horror, Alcohol/Tobacco/Drugs, Dating | None | |
| Medical or Treatment Information | None | Apple means "diagnoses or guidance around the management of medical conditions". The illness and injury log records what the user enters and asks "How are you today?"; it gives no diagnosis, medication or treatment. This is the answer that needs care: "Infrequent" would make the rating 13+. |
| Health or Wellness Topics | Yes | Apple's examples are "calorie tracking, dieting advice, or exercise recommendations". The app shows training plans and, if shared, nutrition figures. |
| Sexuality or Nudity, Violence | None | |
| Gambling, Simulated Gambling, Loot Boxes | None | |
| Contests | None | Nobody competes with anybody. |
| Age Categories and Override | Not Applicable | Not made for kids, no reason to raise it. |

Result: **9+** (A10 in Brazil, All in Korea, 12+ in Vietnam). Nike Run Club and
Runkeeper show 9+ in the United States store today; Strava and TrainingPeaks
show 13+. If you answer "No" to Health or Wellness Topics the result is 4+, but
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

**Contact:** your name, phone number and email, entered by you.

**Notes** (limit 4000 bytes). Replace the two placeholders in angle brackets:

```text notes
Loopback is the client for Loopback Server, open-source software that each user hosts themselves (https://github.com/aderaaij/loopback-training-server). The developer runs no backend for it. For this review I run a demonstration server with made-up data for a fictional athlete.

SIGNING IN
On the sign-in screen choose https and enter:
Server: <address of the review server>
Username and password: the ones in the sign-in fields of this submission.
The app then asks for Apple Health access and for permission to schedule workouts on Apple Watch. If the test device holds Health data, the app uploads it to the review server, which is wiped and filled again with the made-up data every night.

WHAT YOU WILL SEE
Training: the plan, the week's planned sessions and the calendar. Plans: the plan and its phases. Trends: mileage and missed sessions. Settings (the gear on Training): what is shared, sync and the account.
Finished runs with their map are read from Apple Health on the device, so a device without workouts shows planned sessions only. Putting a workout on Apple Watch needs a paired watch; without one the sessions are still listed in the app.

WHY THE APP NEEDS A SERVER
It is one half of a self-hosted product, like the App Store clients of Nextcloud, Jellyfin, Immich and Home Assistant. The description says so in its second paragraph.

ACCOUNT DELETION (5.1.1(v))
The app does not support account creation. It has no sign-up or registration of any kind: it signs in to an account that already exists on the user's own server. Accounts are made by the administrator of that server in the server's web dashboard, and the same administrator controls them and can delete an account with all its data there. The developer has no account system and no access to any user's server, so there is no account in the developer's records to delete. In the app, Settings > Account > Sign Out revokes the phone's access token on the server and removes it from the device.

HEALTHKIT
Read only; the app writes nothing to Health. Training data (workouts, routes, heart rate, effort ratings, and the date of birth for the year of birth) is required for the app to work. Recovery, Body, Daily activity and Nutrition are each optional, chosen in onboarding and under Settings. The data goes to the user's own server and nowhere else. It is never used for advertising, marketing or data mining, the app shares it with no third party, and it is not stored in iCloud.

BACKGROUND DELIVERY
The HealthKit background delivery entitlement lets observer queries upload a workout once it is saved, and the shared daily figures. The app declares no background modes.

LOCAL NETWORK AND APP TRANSPORT SECURITY
Many users reach their server on their home network or over a private network (Tailscale, WireGuard) at an address such as http://192.168.1.20:8001, with no public certificate. The addresses are the users' own and unknown when the app is built, so no list of exception domains can be written. That is why NSAllowsArbitraryLoads is set and why the app asks for local network access. The sign-in screen offers https, and the privacy policy tells users to use it whenever the connection leaves a network they control. The app loads no web content.

OTHER
Camera: only to scan the sign-in QR code that the user's server shows. Calendar: only if the user switches on "Show in iOS Calendar". There is no AI model in the app and the app sends nothing to an AI provider; users connect their own assistant to their own server. No purchases, ads, analytics or tracking. Source code: https://github.com/aderaaij/loopback-training-app
```

Three things in these notes I could not check and you should, on a phone with
an empty Health app signed in to the review server: what the Training tab shows
there, that onboarding can be finished without granting Health access, and that
the server is on a version the build accepts (it needs 0.1.14 or later).

The account-deletion argument is about who controls the account, not about who
stores the data: "we hold no data" is not what the guideline asks. Apple's own
wording supports the reading, since it binds apps "that support account
creation" and describes deletion as removing "the account from the developer's
records"
([5.1.1(v) guidance](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion)).
If review disagrees, the fallback is a delete button in the app backed by a new
server endpoint; neither exists today.

## App Privacy

Apple's definition: "'Collect' refers to transmitting data off the device in a
way that allows you and/or your third-party partners to access it for a period
longer than what is necessary to service the transmitted request in real time",
where third-party partners are "analytics tools, advertising networks,
third-party SDKs, or other external vendors whose code you've added to your app"
([App privacy details](https://developer.apple.com/app-store/app-privacy-details/)).
The app sends data only to the server the user set up. You never have access to
it, and no third party's code in the app receives it.

**Variant A, recommended: Data Not Collected.**

1. App Privacy → Privacy Policy → Edit: enter the privacy policy URL. Leave the
   privacy choices URL empty.
2. App Privacy → Get Started.
3. Choose "No, we do not collect data from this app", then Save.
4. Publish.

The product page then says "Data Not Collected: The developer does not collect
any data from this app", which is what the privacy page says under "What the
developer collects". The privacy manifest should then list no collected data
types; that is the draft pull request "Declare no collected data in the privacy
manifest".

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

**Variant B, the cautious one: declare everything the app sends.**

Choose "Yes, we collect data from this app" and select the types below. For
each: purpose **App Functionality** only, linked to the user's identity
**Yes**, used for tracking **No**.

| Data type | What it covers |
| --- | --- |
| Health | Sleep, heart rate, HRV, weight, nutrition and the rest from Apple Health; the illness and injury log |
| Fitness | Workouts, splits, effort, the training plan |
| Precise Location | Workout routes. Apple's line is "a latitude and longitude with three or more decimal places", and routes are sent at the resolution Apple Health holds them |
| User ID | The username on the user's server |
| Other User Content | Free-text notes and reasons the user types |

This is the manifest of today plus Precise Location and Other User Content. If
you choose it, the manifest needs those two added, and the privacy page needs a
paragraph that explains why the store lists data that the developer never
receives.

**The one to avoid** is what the app has now: Health, Fitness and User ID
declared, routes not. If sending to the user's server counts as collecting,
routes are Precise Location (Strava, Runna, Nike Run Club and Runkeeper all
declare it); if it does not count, nothing is collected.

**Tracking:** no, in both variants. The app has no advertising or analytics
code and `NSPrivacyTracking` is false.

Answers can be changed at any time without a new build ("you do not need to
submit an app update in order to change your answers"), so if review questions
variant A you can move to B the same day and let the manifest follow in the
next build.

## EU trader status

This is your decision, and none of this is legal advice.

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

`Info.plist` already has `ITSAppUsesNonExemptEncryption` set to `NO`. That
tells App Store Connect that the app, "including any third-party libraries you
link against", uses no encryption or only exempt encryption, and it skips the
encryption questions on every upload
([Apple's documentation](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption)).

That holds as far as I can see: the app's own code uses HTTPS through
`URLSession` and the iOS Keychain, both part of the system, and the one package
it links (Pulse, a network log for debug builds) uses Apple's own CryptoKit and
CommonCrypto. Apple's page adds that with exempt encryption "you might
alternatively be required to submit a year-end self-classification report to
the U.S. government"; I did not work out whether that applies to you
([Complying with encryption export regulations](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations)).

## Open points

Found while writing this. None is fixed here.

- **No privacy policy link in the app.** Guideline 5.1.1(i): "All apps must
  include a link to their privacy policy in the App Store Connect metadata field
  and within the app in an easily accessible manner." The app's code contains no
  link to the privacy or support page. A row under Settings → Account would do.
- **The privacy page does not mention the date of birth.** The app asks Apple
  Health for it during onboarding and sends the year of birth and the age to
  the server as a note for the coach (`OnboardingModel.swift`,
  `DataDomains.swift`). Either the page gains a line or the app stops.
- **The privacy page describes a network log that release builds do not have.**
  "A diagnostic network log … kept on your device" exists only in debug builds
  (`WorkoutAPIClient.swift`, `AdvancedSettingsView.swift`).
- **The privacy page does not mention the Calendar option** ("Show in iOS
  Calendar"), which writes session titles and times to a calendar in the
  phone's default calendar account, and that account may sync.
- **Running dynamics may not reach the server on a fresh install.** The app
  queries running power, speed, stride length, vertical oscillation, ground
  contact time and step count for each workout, but the Training group asks
  Apple Health for workouts, routes, heart rate, effort and date of birth only
  (`DataDomains.swift`). As I read HealthKit, a type that was never requested
  returns nothing. Not tried on a phone. The description above therefore
  promises route, splits and heart rate only, while the README and the privacy
  page list more.
- **Pulse is linked into release builds.** Its code is used only in debug
  builds, yet a Release build for the simulator contains it. Nothing calls it
  there. Unlinking it from Release would make "no third-party code" literally
  true.
- **The store will list Portuguese as a language of the app**, because the
  build contains a Portuguese catalog, though about one text in seven is
  translated. I expect this from how the store reads a build; not confirmed.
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
| Description | Loopback takes the training plan… | 3470 | 3514 | 4000 characters |
| Keywords, English | marathon,half,10k… | 99 | 99 | 100 bytes |
| Subtitle, Dutch | Self-hosted AI-trainingsschema | 30 | 30 | 30 characters |
| Subtitle, Dutch | Trainingsschema op je Watch | 27 | 27 | 30 characters |
| Keywords, Dutch | hardlopen,hardloopschema… | 97 | 97 | 100 bytes |
| Subtitle, Portuguese | Planos de treino autoalojados | 29 | 29 | 30 characters |
| Subtitle, Portuguese | Treino em servidor próprio | 26 | 27 | 30 characters |
| Keywords, Portuguese | corrida,correr,maratona… | 95 | 96 | 100 bytes |
| Subtitle, Spanish | Planes de entreno autoalojados | 30 | 30 | 30 characters |
| Subtitle, Spanish | Entrena con tu propio servidor | 30 | 30 | 30 characters |
| Keywords, Spanish | correr,carrera,maratón… | 93 | 96 | 100 bytes |
| Review notes | Loopback is the client for… | 3619 | 3619 | 4000 bytes |
