# App Store submission pack

Version 1.0 (build 53) has been on the App Store since 26 December 2026:
<https://apps.apple.com/app/loopback-running-coach/id6833410252>. Version 1.0.1
(build 56) followed on 29 December 2026 with two fixes. Version 1.1 is being
prepared and has not been submitted: it is the first with the way in without
a server, so four texts here are already the ones for 1.1 and differ from what
App Store Connect holds: the promotional text, the description,
[What's New](#whats-new) and the notes for App Review, each in its languages.
The rest of this pack is
what was entered for 1.0 in App Store Connect on 25 December 2026;
[Where it stands](#where-it-stands) says what was entered, what happened since
and what is still open. Texts for App Store Connect sit in
blocks like the ones below; `python3 AppStore/check-listing.py` counts each one
against its limit, so run it again after you change a text, and change it in
App Store Connect too.

Apple's rules were read on 10 December 2026 and are linked where they are used;
the screenshot specifications and guidelines 2.3.3 and 2.4.1 were read on 25
December 2026.
Facts about the app come from the code at build 52 (commit `00e7aad` on `main`,
checked on 25 December 2026) and from the README. Where something is my
judgement and not a rule, it says so.

The pack describes the app as it is with three changes that were open pull
requests on 25 December 2026: the links to the privacy policy and the support
page (#247), the note on the Training tab about a server that is behind (#248)
and the watch app's button in the middle (#249). Build 53 is made from them.
The iPhone and Apple Watch screenshots in `AppStore/screenshots/` were taken on
25 December 2026.

## Where it stands

Entered in App Store Connect on 25 December 2026, and saved:

- **App Information:** the subtitle in four languages (the first candidate of
  each), Health & Fitness with Sports, the content rights answer and the age
  rating, which came out at 9+.
- **App Compliance:** not a regulated medical device. The page shows your
  account as a non-trader for this app; see
  [EU trader status](#eu-trader-status).
- **Pricing and Availability:** free, in 174 countries or regions: all except
  China mainland. See
  [availability](#category-age-rating-copyright-price-availability).
- **App Privacy:** the policy URL and "No, we do not collect data from this
  app". You published it before submitting; the store page says "Data Not
  Collected".
- **The version page, 1.0:** promotional text, description and keywords in
  English, Dutch, Portuguese (Portugal) and Spanish (Spain); the support and
  marketing URL; the copyright; five iPhone screenshots in the required size
  and the same five in the large one; three Apple Watch screenshots; build 53;
  the notes for App Review and the user name of the review account; manual
  release.

Since then:

- Site PR #27 was merged on 25 December 2026, so the privacy page describes
  what build 53 does.
- You entered the password of the review account and your contact details, and
  submitted version 1.0 for review on 25 December 2026.
- The app was released on 26 December 2026. With that the README, the server's
  README and the site changed from TestFlight to the App Store; see
  [URLs](#urls).
- Version 1.0.1 (build 56) was submitted on 28 December 2026 and released on
  29 December 2026. It is build 53 with two fixes and nothing else from
  `main`: workouts upload on the first launch after an install (the fix of
  #267), and a workout with an effort of 0 in Apple Health goes up without an
  effort (the fix of #269). Its source is the tag `v1.0.1`. Its version page
  was carried over from 1.0, with manual release again; the one new text is
  under [What's New](#whats-new).

For version 1.1, prepared on 30 December 2026 and not entered:

- **What it is:** everything on `main` since build 53. The way in without a
  server (the README's section "Without a server"), on a first screen that
  offers it beside setting up with a server; optional runs (#257); the race
  the Race Countdown widget counts down to (#254); the count of workouts sent
  (#273); and the fixes of #274 to #277. It asks for Loopback Server 0.1.65,
  where 1.0.1 asks for 0.1.59.
- **To enter on the version page,** in each of the four languages: the
  promotional text, the description and the What's New text. The name, the
  subtitles, the keywords, the URLs and the screenshots stay as they are.
- **To enter once:** the notes for App Review. The review account stays.
- **The build:** one with a number above 57. Build 57, in the TestFlight beta
  since 29 December 2026, has the way in without a server at the foot of the
  sign-in screen, where the notes and the What's New text speak of a first
  screen, and it lacks #273 to #277.
- **When 1.1 is out:** the sentence "In the TestFlight beta first" goes from
  the README's section "Without a server", and the site's draft pull request
  #32 (`aderaaij/loopback.ardenlab.dev`) is merged, which publishes it. Until
  then its landing page and its support page say the app cannot be used
  without a server; the pull request also adds a page on trying the app
  without one, and puts Set Up with a Server before Scan QR Code in the steps.

Still open: what is under [Open points](#open-points).

## Name and subtitle

Limits: name 2 to 30 characters, subtitle 30 characters
([App information](https://developer.apple.com/help/app-store-connect/reference/app-information/app-and-compliance-information)).
Guideline 2.3.7 says a subtitle must not "reference other apps, or make
unverifiable product claims", so no assistant is named here.

The name is settled:

```text name
Loopback – Running Coach
```

App Store Connect holds it as "Loopback - Running Coach", with a plain hyphen
(seen on 25 December 2026). Both fit the limit; the en dash is what the app
and the README write.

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
Your AI assistant writes the plan, your Apple Watch gets the workouts, and each finished run goes back to a server you host yourself. No server yet? Try it without one.
```

```text promo
Training plans from the AI assistant you already use, as structured workouts on your Apple Watch. Host your own server, or try it without one first.
```

Both changed for 1.1. The first ended on "Needs your own Loopback Server", and
the second said that your data stays on a server you host yourself, which is
not where it is without one.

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
Loopback is made for Loopback Server, open-source software that you host yourself, on a home server, a NAS or a rented server. There is no hosted service to sign up for. You also need your own subscription to an AI assistant that can connect to your server, such as Claude or ChatGPT. There is no AI inside the app and no Loopback subscription.

NO SERVER YET?
Try Loopback without one. Your plan is kept on your iPhone: the app writes a briefing from your runs in Apple Health, you paste it into a chat with your assistant, and you paste the plan it writes back into the app. The workouts go on your Apple Watch all the same. Nothing leaves your iPhone unless you copy or share it yourself. Shoes, fuelling, the illness and injury log, and sleep and recovery for your assistant need a server.

WHY IT IS BUILT THIS WAY
• You choose what your assistant sees: Recovery, Body, Daily activity and Nutrition are each a switch.
• Your history lives on your own server. The developer of Loopback receives none of your data.

HOW IT WORKS
1. Your assistant writes a plan on your server, with your training history to go on.
2. Loopback schedules each workout on your Apple Watch: warm-up, intervals and cooldown, with pace or heart-rate alerts.
3. You run with the Workout app as usual. There is nothing to start in Loopback.
4. The finished workout uploads to your server in the background, with its route, splits, heart rate and running form, and is matched to the planned session.
5. Missed a session? Say why, then move it or skip it, and your assistant can adjust what comes next.

IN THE APP
• Your plan with its phases, your progress, and every planned workout step by step
• Move a run, skip it or do it today, with a reason your assistant can read
• A short check-in when a run came out shorter, longer or different from the plan
• An illness and injury log with a daily check-in
• Fuelling: save your gels and drinks, log what you took, plan a long run
• Shoes, and the distance on each pair
• A calendar of runs and strength sessions, also in iOS Calendar if you want
• Trends for mileage and missed sessions, and for nutrition if you share it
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
• You need iOS 26 and an Apple Watch for the workouts. The setup guide for the server is at loopback.ardenlab.dev/docs
• Use HTTPS whenever the connection to your server leaves a network you trust.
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
- For 1.1 it no longer says that the app does nothing without a server, and
  says in a paragraph of its own, NO SERVER YET?, what the app does without
  one. That paragraph's last sentence names what needs a server, because the
  list under IN THE APP is the app with one. "Sleep and recovery for your
  assistant" is in it because without a server the app reads the Training
  group only (`OnboardingModel.declineHealthSharing`).
- What made room for that paragraph: the line about the assistant
  subscription you already have, which the paragraph above it says; the step
  about sleep and recovery following, which the list under APPLE HEALTH says;
  the pace calculator's line; the long form of the line about the switches,
  whose "Training is always shared" is "(required)" under APPLE HEALTH; and
  the sentence on how the app reaches a server, of which the advice on HTTPS
  is left. The text is 3,933 characters now.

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
that language. Each needs a description of its own, and since
25 December 2026 each has one below, with a promotional text. All three were
added in App Store Connect that day. The one argument for
adding Spanish (Mexico) as well is the second set of keywords it gives in the
United States storefront. The app's Spanish is Spain's (`es-ES`), and I did not
check what a phone set to Latin American Spanish shows.

The name stays "Loopback – Running Coach" in every language. The texts below
are mine and unreviewed by a native speaker, except that the Dutch follows your
word choices ("self-hosted" stays English, "schema" for a training plan). No
English subtitle or keyword changed since build 25, so these did not change
either, apart from the order of the two Portuguese subtitles.

The three descriptions are the English one translated, in the words the app
uses for the same things. The same text runs longer in these languages, so
each is three lines shorter to stay inside 4,000 characters: no line for the
shoes, none for the colour themes (since 1.1, when the paragraph about
trying without a server came in), and the calendar and the trends share
one. Everything under Apple Health is there in full. The Siri sentence in each
is the one the app answers to in that language. The paragraph new for 1.1
says "briefing" in Dutch and "resumen" and "resumo" in Spanish and Portuguese,
as the app does.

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

```text promo
Je AI-assistent schrijft het schema, je Apple Watch krijgt de trainingen en elke run gaat terug naar een server die je zelf host. Nog geen server? Probeer het zonder.
```

```text description
Loopback neemt het trainingsschema dat je AI-assistent schrijft, zet elke gestructureerde training op je Apple Watch en stuurt je gelopen runs terug, zodat het volgende schema daarop verder bouwt. Het leest dus niet alleen je gegevens: het schema komt terug op je pols.

VOORDAT JE INSTALLEERT
Loopback is gemaakt voor Loopback Server, open-source software die je zelf host: op een thuisserver, een NAS of een gehuurde server. Er is geen dienst om je bij aan te melden. Je hebt ook een eigen abonnement nodig op een AI-assistent die met je server kan verbinden, zoals Claude of ChatGPT. In de app zit geen AI en er is geen Loopback-abonnement.

NOG GEEN SERVER?
Probeer Loopback zonder. Je schema staat op je iPhone: de app schrijft een briefing van je runs uit Apple Health, die plak je in een chat met je assistent, en het schema dat hij schrijft plak je terug. De trainingen komen gewoon op je Apple Watch. Niets verlaat je iPhone tenzij je het zelf kopieert of deelt. Schoenen, sportvoeding, het logboek voor ziekte en blessures, en slaap en herstel voor je assistent vragen een server.

WAAROM HET ZO IS GEBOUWD
• Jij bepaalt wat je assistent ziet: Herstel, Lichaam, Dagelijkse activiteit en Voeding zijn elk een schakelaar.
• Je geschiedenis staat op je eigen server. De ontwikkelaar van Loopback krijgt niets van je gegevens.

ZO WERKT HET
1. Je assistent schrijft een schema op je server, met je trainingsgeschiedenis erbij.
2. Loopback plant elke training op je Apple Watch: warming-up, intervallen en cooling-down, met meldingen voor tempo of hartslag.
3. Je loopt met de Work-out-app, zoals altijd. In Loopback hoef je niets te starten.
4. Daarna gaat de training op de achtergrond naar je server, met route, tussentijden, hartslag en looptechniek, en wordt hij aan de geplande sessie gekoppeld.
5. Een sessie gemist? Zeg waarom, verplaats hem of sla hem over, en je assistent kan aanpassen wat daarna komt.

IN DE APP
• Je schema met zijn fases, je voortgang en elke geplande training stap voor stap
• Verplaats een run, sla hem over of doe hem vandaag, met een reden die je assistent kan lezen
• Een korte check-in als een run korter, langer of anders liep dan gepland
• Een logboek voor ziekte en blessures, met een dagelijkse check-in
• Sportvoeding: bewaar je gels en drankjes, noteer wat je nam, plan een lange run
• Een agenda met runs en krachtsessies, ook in de iOS-agenda, en trends voor je afstand
• Widgets voor het beginscherm en het toegangsscherm: je volgende run en de dagen tot je wedstrijd
• Een Apple Watch-app en complicatie met je volgende runs en de komende week
• Negen acties voor Siri en Opdrachten, zoals "Wat is mijn volgende run in Loopback"

APPLE HEALTH
Loopback leest uit Apple Health alleen de soorten gegevens die je wilt delen, en stuurt ze alleen naar je server:
• Training (verplicht): trainingen met hun gps-route, hartslag, loopsnelheid, vermogen en looptechniek, en inspanningsscores, en je geboortejaar
• Herstel: slaap, hartslag in rust, hartslagvariabiliteit, ademhalingsfrequentie, zuurstof in het bloed en polstemperatuur
• Lichaam: gewicht, lichaamssamenstelling en VO2 max
• Dagelijkse activiteit: stappen en verbruikte energie
• Voeding: eten en drinken dat je in andere apps bijhoudt
Deel je Herstel en meld je een blessure, dan kun je vragen om je asymmetrie en je snelheid bij het wandelen te zien. Die worden alleen dan gelezen en blijven op je iPhone.
Loopback schrijft niets naar Apple Health. Je gezondheidsgegevens worden nooit voor reclame gebruikt en niet in iCloud bewaard.

GOED OM TE WETEN
• Je hebt iOS 26 nodig en een Apple Watch voor de trainingen. Installatiegids voor de server: loopback.ardenlab.dev/docs
• Gebruik HTTPS zodra de verbinding met je server een netwerk verlaat dat je vertrouwt.
• Loopback geeft geen medisch advies. Heb je een aandoening, overleg dan met een arts voordat je aan een trainingsprogramma begint.
• Open source onder de MIT-licentie. Loopback is niet verbonden aan Anthropic of OpenAI.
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

```text promo
O teu assistente de IA escreve o plano, o Apple Watch recebe os treinos e cada corrida volta para um servidor que alojas tu. Ainda sem servidor? Experimenta sem ele.
```

```text description
O Loopback pega no plano de treino que o teu assistente de IA escreve, põe cada treino estruturado no teu Apple Watch e envia de volta as corridas que fizeste, para que o plano seguinte parta delas. Faz mais do que ler os teus dados: o plano volta ao teu pulso.

ANTES DE INSTALAR
O Loopback é feito para o Loopback Server, software de código aberto que alojas tu: em casa, num NAS ou num servidor alugado. Não há nenhum serviço onde criar conta. Precisas também da tua própria subscrição de um assistente de IA que se ligue ao teu servidor, como o Claude ou o ChatGPT. A app não tem IA dentro e o Loopback não tem subscrição.

AINDA SEM SERVIDOR?
Experimenta sem ele. O teu plano fica no teu iPhone: a app escreve um resumo das tuas corridas do Apple Health, colas esse resumo numa conversa com o assistente e colas na app o plano que ele escrever. Os treinos vão para o Apple Watch na mesma. Nada sai do teu iPhone sem que o copies ou partilhes. Sapatilhas, abastecimento, o registo de doenças e lesões, e sono e recuperação para o assistente precisam de servidor.

PORQUE É FEITO ASSIM
• Tu decides o que o teu assistente vê: Recuperação, Corpo, Atividade diária e Nutrição têm cada um o seu interruptor.
• O teu histórico fica no teu servidor. O programador do Loopback não recebe nenhum dado teu.

COMO FUNCIONA
1. O teu assistente escreve um plano no teu servidor, a partir do teu histórico de treino.
2. O Loopback agenda cada treino no teu Apple Watch: aquecimento, intervalos e retorno à calma, com alertas de ritmo ou de frequência cardíaca.
3. Corres com a app Treino, como sempre. No Loopback não há nada para iniciar.
4. No fim, o treino segue sozinho para o teu servidor, com percurso, parciais, frequência cardíaca e técnica de corrida, e é associado à sessão planeada.
5. Falhaste uma sessão? Diz porquê, muda-a de dia ou salta-a, e o teu assistente pode ajustar o que vem a seguir.

NA APP
• O teu plano com as suas fases, o teu progresso e cada treino planeado passo a passo
• Muda uma corrida de dia, salta-a ou fá-la hoje, com um motivo que o teu assistente pode ler
• Um ponto de situação rápido quando uma corrida saiu mais curta, mais longa ou diferente do plano
• Registo de doenças e lesões, com ponto de situação diário
• Abastecimento: guarda os teus géis e bebidas, regista o que tomaste, planeia uma corrida longa
• Calendário de corridas e sessões de força, também no do iOS, e tendências de distância
• Widgets no ecrã principal e no ecrã bloqueado: a próxima corrida e os dias até à prova
• App e complicação para o Apple Watch, com as próximas corridas e a semana que se segue
• Nove ações para a Siri e os Atalhos, como «Qual é a minha próxima corrida no Loopback»

APPLE HEALTH
O Loopback lê do Apple Health apenas os tipos de dados que escolhes partilhar, e envia-os apenas para o teu servidor:
• Treino (obrigatório): treinos com percurso GPS, frequência cardíaca, velocidade, potência, técnica de corrida e avaliação do esforço, e o teu ano de nascimento
• Recuperação: sono, frequência cardíaca em repouso e a sua variabilidade, frequência respiratória, oxigénio no sangue e temperatura do pulso
• Corpo: peso, composição corporal e VO₂ máx
• Atividade diária: passos e energia gasta
• Nutrição: comida e bebida que registas noutras apps
Se partilhares a Recuperação e registares uma lesão, podes pedir para ver a tua assimetria e a tua velocidade a andar. Só são lidas nessa altura e ficam no teu iPhone.
O Loopback não escreve nada no Apple Health. Os teus dados de saúde nunca são usados para publicidade e não são guardados no iCloud.

BOM SABER
• Precisas do iOS 26 e de um Apple Watch para os treinos. Guia de instalação do servidor: loopback.ardenlab.dev/docs
• Usa HTTPS se a ligação ao teu servidor sair de uma rede em que confias.
• O Loopback não dá aconselhamento médico. Se tiveres algum problema de saúde, fala com um médico antes de começares a treinar.
• Código aberto sob a licença MIT. O Loopback não é afiliado da Anthropic nem da OpenAI.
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

```text promo
Tu asistente de IA escribe el plan, tu Apple Watch recibe los entrenamientos y cada carrera vuelve a un servidor que alojas tú. ¿Aún sin servidor? Pruébala sin él.
```

```text description
Loopback toma el plan de entrenamiento que escribe tu asistente de IA, pone cada entrenamiento estructurado en tu Apple Watch y envía de vuelta tus carreras terminadas para que el siguiente plan parta de ellas. Hace más que leer tus datos: el plan vuelve a tu muñeca.

ANTES DE INSTALAR
Loopback está hecha para Loopback Server, software de código abierto que alojas tú: en casa, en un NAS o en un servidor alquilado. No hay servicio en el que registrarse. También necesitas tu propia suscripción a un asistente de IA que se conecte a tu servidor, como Claude o ChatGPT. La app no lleva IA dentro y Loopback no tiene suscripción.

¿AÚN SIN SERVIDOR?
Prueba Loopback sin él. Tu plan se guarda en tu iPhone: la app escribe un resumen de tus carreras de Apple Health, lo pegas en un chat con tu asistente y pegas en la app el plan que escriba. Los entrenamientos llegan a tu Apple Watch igualmente. Nada sale de tu iPhone si no lo copias o lo compartes tú. Zapatillas, avituallamiento, el registro de enfermedades y lesiones, y el sueño y la recuperación para tu asistente necesitan un servidor.

POR QUÉ ESTÁ HECHA ASÍ
• Tú decides qué ve tu asistente: Recuperación, Cuerpo, Actividad diaria y Nutrición tienen cada una su interruptor.
• Tu historial vive en tu servidor. El desarrollador de Loopback no recibe ningún dato tuyo.

CÓMO FUNCIONA
1. Tu asistente escribe un plan en tu servidor, a partir de tu historial de entrenamiento.
2. Loopback programa cada entrenamiento en tu Apple Watch: calentamiento, intervalos y vuelta a la calma, con alertas de ritmo o de pulso.
3. Corres con la app Entreno, como siempre. En Loopback no hay nada que iniciar.
4. Al terminar, el entrenamiento se sube solo a tu servidor, con ruta, parciales, pulso y técnica de carrera, y se empareja con la sesión planificada.
5. ¿No has hecho una sesión? Di por qué, muévela u omítela, y tu asistente puede ajustar lo que viene después.

EN LA APP
• Tu plan con sus fases, tu progreso y cada entrenamiento planificado paso a paso
• Mueve una carrera, omítela o hazla hoy, con un motivo que tu asistente puede leer
• Una pregunta breve cuando una carrera salió más corta, más larga o distinta del plan
• Registro de enfermedades y lesiones, con seguimiento diario
• Avituallamiento: guarda tus geles y bebidas, anota lo que tomaste, planifica una tirada larga
• Calendario de carreras y sesiones de fuerza, también en el de iOS, y tendencias de kilometraje
• Widgets en la pantalla de inicio y la de bloqueo: tu próxima carrera y los días hasta la competición
• App y complicación para el Apple Watch, con tus próximas carreras y la semana por delante
• Nueve acciones para Siri y Atajos, como «Cuál es mi próxima carrera en Loopback»

APPLE HEALTH
Loopback lee de Apple Health solo los tipos de datos que decides compartir, y los envía solo a tu servidor:
• Entrenamiento (obligatorio): entrenamientos con ruta GPS, frecuencia cardiaca, velocidad, potencia, técnica de carrera y valoración del esfuerzo, y tu año de nacimiento
• Recuperación: sueño, frecuencia cardiaca en reposo y su variabilidad, frecuencia respiratoria, oxígeno en sangre y temperatura de la muñeca
• Cuerpo: peso, composición corporal y VO2 máx.
• Actividad diaria: pasos y energía quemada
• Nutrición: comida y bebida que registras en otras apps
Si compartes Recuperación y registras una lesión, puedes pedir ver tu asimetría y tu velocidad de la marcha. Solo se leen entonces y se quedan en tu iPhone.
Loopback no escribe nada en Apple Health. Tus datos de salud nunca se usan para publicidad y no se guardan en iCloud.

CONVIENE SABER
• Necesitas iOS 26 y un Apple Watch para los entrenamientos. Guía de instalación del servidor: loopback.ardenlab.dev/docs
• Usa HTTPS si la conexión con tu servidor sale de una red en la que confías.
• Loopback no da consejo médico. Si tienes algún problema de salud, habla con un médico antes de empezar a entrenar.
• Código abierto con licencia MIT. Loopback no está afiliado a Anthropic ni a OpenAI.
```

## What's New

Limit: 4000 characters. Asked for from the second version on, in every
listing language
([Platform version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information),
read on 29 December 2026).

For 1.0.1 one sentence was entered on 28 December 2026, the same in English,
Dutch, Portuguese (Portugal) and Spanish (Spain), about the two upload fixes;
the store showed it with version 1.0.1 on 29 December 2026, and the tag
`v1.0.1` has the four texts.

For 1.1, not entered yet. It names what a person will notice coming from
1.0.1: the way in without a server with the new first screen, optional runs
(#257), the race the Race Countdown widget counts down to (#254), the count of
workouts sent under Settings → Sync (#273) and the step that is no longer
called cut short (#275). Its last line is there because 1.0.1 asked for
Loopback Server 0.1.59 and 1.1 asks for 0.1.65. Like the other store texts in
the three languages, the translations follow the app's own words, "resumen"
and "resumo" for the briefing among them.

English:

```text whatsnew
Try Loopback without a server. The app's first screen now offers two ways in: set up with your own Loopback Server, or try without one. Without a server your plan is kept on your iPhone, and you take a briefing of your running to your AI assistant yourself and bring its plan back, by copy and paste.

Also new:
• Optional runs: a run your coach planned as optional says so, and leaving it out doesn't count as missed.
• Race Countdown widget: choose the race to count down to, under Edit Widget.
• Settings → Sync shows how many of your workouts this phone has sent.
• A short step that ran its full time is no longer called cut short.

With a server, this version needs Loopback Server 0.1.65 or newer.
```

Dutch:

```text whatsnew
Probeer Loopback zonder server. Het eerste scherm van de app biedt nu twee manieren om te beginnen: stel in met je eigen Loopback Server, of probeer het zonder. Zonder server wordt je schema op je iPhone bewaard, en neem je zelf een briefing van je hardlopen mee naar je AI-assistent en breng je zijn schema terug, met kopiëren en plakken.

Ook nieuw:
• Optionele runs: een run die je coach als optioneel heeft gepland, zegt dat, en doe je hem niet, dan telt hij niet als gemist.
• Widget Aftellen naar de wedstrijd: kies onder Wijzig widget naar welke wedstrijd hij aftelt.
• Instellingen → Synchronisatie laat zien hoeveel van je trainingen deze telefoon heeft verstuurd.
• Een korte stap die zijn volle tijd liep, heet niet langer ingekort.

Met een server heeft deze versie Loopback Server 0.1.65 of nieuwer nodig.
```

Portuguese (Portugal):

```text whatsnew
Experimenta o Loopback sem servidor. O primeiro ecrã da app oferece agora duas formas de começar: configurar com o teu próprio Loopback Server, ou experimentar sem ele. Sem servidor, o teu plano fica guardado no teu iPhone, e és tu que levas um resumo das tuas corridas ao teu assistente de IA e trazes o plano dele de volta, copiando e colando.

Também novo:
• Corridas opcionais: uma corrida que o treinador planeou como opcional diz que o é, e se não a fizeres, não conta como treino falhado.
• Widget Contagem para a prova: escolhe a prova para a contagem em Editar widget.
• Definições → Sincronização mostra quantos dos teus treinos este telemóvel já enviou.
• Uma etapa curta que cumpriu o tempo todo já não aparece como encurtada.

Com servidor, esta versão precisa do Loopback Server 0.1.65 ou mais recente.
```

Spanish (Spain):

```text whatsnew
Prueba Loopback sin servidor. La primera pantalla de la app ofrece ahora dos formas de empezar: configurar con tu propio Loopback Server, o probar sin él. Sin servidor, tu plan se guarda en tu iPhone, y tú mismo llevas un resumen de tus carreras a tu asistente de IA y traes su plan de vuelta, copiando y pegando.

También nuevo:
• Carreras opcionales: una carrera que tu entrenador planificó como opcional lo dice, y si no la haces, no cuenta como entrenamiento no realizado.
• Widget Cuenta atrás de la carrera: elige la carrera para la cuenta atrás en Editar widget.
• Ajustes → Sincronización muestra cuántos de tus entrenamientos ha enviado este teléfono.
• Un paso corto que cumplió todo su tiempo ya no aparece como acortado.

Con servidor, esta versión necesita Loopback Server 0.1.65 o posterior.
```

## URLs

Checked on 25 December 2026; each answered 200.

| Field | URL | What it holds |
| --- | --- | --- |
| Support URL | `https://loopback.ardenlab.dev/support/` | An email address, the two issue trackers, and answers to common questions. Apple asks that it "lead to actual contact information". |
| Marketing URL (optional) | `https://loopback.ardenlab.dev/` | The landing page. |
| Privacy Policy URL | `https://loopback.ardenlab.dev/privacy/` | The policy, effective 25 December 2026. |

The app links to the same privacy and support addresses, under Settings, and to
the privacy policy on the sign-in screen. They are in
`OpenHealthSync/Models/SiteLinks.swift` and equal the table above.

Since the release the README and the site send people to the App Store for the
app, at `https://apps.apple.com/app/loopback-running-coach/id6833410252`,
which opens the store of the visitor's own country. TestFlight is named for the
beta only. The site is a repository of its own.

## Screenshots

Apple's page, read on 25 December 2026: at least one and at most ten
screenshots per device size, as `.png`, `.jpg` or `.jpeg`, without
transparency
([Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)).
Guideline 2.3.3 wants them to show the app in use.

**iPhone.** `AppStore/screenshots/` holds five at 1320 × 2868, one of the
sizes Apple accepts for the large iPhones. On 25 December 2026 the version page
did not take that size in the set it requires: that set is "iPhone with Dynamic
Island (medium display)", at 1206 × 2622 or 1179 × 2556, and the large display
is an optional set beside it. `AppStore/screenshots/medium/` holds the same
five scaled to 1206 × 2622 for the required set. Both sets are uploaded. The
app is for iPhone only (`TARGETED_DEVICE_FAMILY = 1`), so no iPad set is asked
for. They were retaken from build 52 on 25 December 2026. The map in
the third shows a stretch from the middle of a real run of yours, well away
from where that run started and ended; the run around it and its figures are
made up. `AppStore/README.md` says how it got there.

**Apple Watch.** The app carries a watch app (`LoopbackWatch`), and Apple's
page marks Apple Watch screenshots "Required for Apple Watch apps". I read that
as covering a watch app that comes inside an iPhone app; the page does not say
it in those words. The version page has an Apple Watch set for this app, and
it took 416 × 496 (25 December 2026). One size is enough: Apple accepts 422 × 514,
410 × 502, 416 × 496, 396 × 484, 368 × 448 and 312 × 390 pixels, and the size
you pick has to be the same in every listing language.
`AppStore/screenshots/watch/` holds three plain captures of the watch app at
416 × 496. On the version page they go in under View All Sizes. They
have no alpha channel, which App Store Connect refuses.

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

**Availability.** Set on 25 December 2026 to 174 of the 175 countries or
regions: all except China mainland
([Availability](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/manage-availability-for-your-app-on-the-app-store)).
For China mainland App Store Connect asks this app for two filings, a Security
Assessment and a declaration on AI-generated or synthetic content, and the app
has neither. Its notices about them stay on the version page with China
mainland left out. Adding it later is a tick under Manage Availability, once
the filings exist.

**Release.** Manual release was set, and you released the app on 26 December
2026.

## App Review information

**Sign-in required:** yes. The username and password go in the two fields; the
server address has no field of its own and goes in the notes. It stays yes for
1.1: the way in with a server needs the account, the way without one needs
none.

Where the values come from: the review server is the deployment described in
`deploy/demo/README.md` of the server repository. Its address is the public
hostname you gave it, and the account is `DEMO_ATHLETE_USERNAME` and
`DEMO_ATHLETE_PASSWORD` in that deployment's `.env` file. If you entered them
for TestFlight's beta review they are also in App Store Connect under
TestFlight → Test Information. They do not belong in this repository.

Version 1.1 needs Loopback Server 0.1.65 or later (`requiredServerVersion` in
`ServerHealth.swift`); build 53 needed 0.1.59. On 30 December 2026 the review
server answered 0.1.66 on `/api/health`. That deployment takes the server's latest release at each
nightly reset, so the number moves by itself. A newer patch release is fine:
the app warns about a server older than it needs, or a whole minor version
ahead of it.

**Contact:** your name, phone number and email, entered by you.

**Notes** (limit 4000 bytes). Replace the placeholder in angle brackets:

```text notes
Loopback is the client for Loopback Server, open-source software that each user hosts themselves (https://github.com/aderaaij/loopback-training-server), like the App Store clients of Nextcloud, Jellyfin and Home Assistant. The developer runs no backend for it. For this review I run a demonstration server with made-up data.

NEW IN 1.1: the first screen offers two ways in, Set Up with a Server and Try Without a Server.

WITH A SERVER
Choose Set Up with a Server, then https, and enter:
Server: <address of the review server>
Username and password: as in the sign-in fields of this submission.
The app then asks for Apple Health access, notifications and permission to schedule workouts on Apple Watch. Health data on the test device goes to the review server, which is wiped every night.
Three tabs: Training (plan, planned sessions, calendar), Plans and Trends. Settings is the gear on Training. A device without workouts in Apple Health shows planned sessions only. Putting a workout on Apple Watch needs a paired watch.

WITHOUT A SERVER
No account and no sign-in. The plan is kept in a file on the iPhone and no request leaves the app. The card on the Training tab has Ask for a Plan, a text about the user's running that they copy into a chat with an AI assistant of their own choice, and Paste a Plan, which takes the plan that assistant writes. The text leaves the phone only by the user's own Copy or Share. Settings > Without a Server > Sign Out deletes the file.

APPLE WATCH APP AND WIDGETS
The watch app and its complication show the next planned runs, handed over by the iPhone app. The watch app has no sign-in, makes no network request, reads no Health data and records nothing; its button opens the run in Apple's Workout app. The widgets draw from a file the iPhone app writes (App Group).

ACCOUNT DELETION (5.1.1(v))
The app has no account creation. With a server it signs in to an account that exists on the user's own server, made on that server's web pages by its administrator or a person the administrator invites. The administrator controls it and can delete it with all its data there. The developer has no account system and no access to any user's server. Settings > Account > Sign Out revokes the phone's token on the server and removes it from the device. Without a server there is no account.

HEALTHKIT
Read only: the app writes nothing to Health. Training data (workouts, routes, heart rate, running speed, power and form, effort ratings, year of birth) is required. Recovery, Body, Daily activity and Nutrition are optional, chosen in onboarding or Settings. With a server the data goes to the user's own server and nowhere else. Without one only Training is read, and it stays on the phone. Walking asymmetry and speed are read only when the user asks to see them during an injury, and stay on the phone. Health data is never used for advertising, marketing or data mining, is shared with no third party and is not stored in iCloud.
HealthKit background delivery uploads a workout once it is saved, and the shared daily figures; the app declares no background modes.

LOCAL NETWORK AND ATS
Many servers are on a home or private network, at an address such as http://192.168.1.20:8001 with no public certificate. These addresses are unknown when the app is built, so no exception domains can be listed: hence NSAllowsArbitraryLoads and the local network prompt. The app loads no web content.

OTHER
Camera: only to scan the sign-in QR code of the user's server. Calendar: only if the user switches on "Show in iOS Calendar"; full access, because the app updates and removes the events it added. Photos: add only, to save the picture of a run. Notifications: local only. The privacy policy is linked on the first screen and in Settings. No AI model is in the app and it sends nothing to an AI provider. No purchases, ads, analytics or tracking. Source: https://github.com/aderaaij/loopback-training-app
```


What changed in the notes for 1.1, and why:

- **Two ways in.** The first screen is new, so the notes name it and say which
  of the two the account is for.
- **Without a server** has a paragraph: there is no account in it, nothing
  leaves the app, and the text for the assistant goes out by the user's own
  Copy or Share. A reviewer who taps Try Without a Server lands in a part of
  the app the earlier notes never mentioned.
- **Account deletion and HealthKit** each say what holds without a server: no
  account, and only the Training group read, which stays on the phone. Read in
  the code (`OnboardingModel.declineHealthSharing`), and seen in the simulator
  on 30 December 2026 as far as the Health sheet, which listed eleven topics.
- **The privacy policy** is linked on the first screen too, since the way
  without a server never passes the sign-in screen.
- **Shorter elsewhere** to stay inside 4000 bytes: the comparison with other
  self-hosted clients moved into the first sentence, and the sentences on the
  review server, on a device without workouts and on the local network lost
  words, not facts. The notes are 3,938 bytes with the placeholder in them.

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
- The app on a real iPad. Guideline 2.4.1 says "iPhone apps should run on
  iPad whenever possible", and as far as I know review can happen on one. In
  the iPad (A16) simulator on 25 December 2026 a debug build of the build 53
  branch started in its iPhone-sized window, showed the sign-in screen, and
  with a made-up session reached the Apple Health sheet and the question about
  notifications. Nothing past those was tried there.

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
`NSPrivacyTracking` is false (`OpenHealthSync/PrivacyInfo.xcprivacy`). It was
entered on 25 December 2026 and published before the submission.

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

A third comes with 1.1. Without a server the app writes texts about the
athlete's running, and the athlete copies or shares them into a chat with an
assistant. My reading is that this doesn't change the answer either. The app
transmits nothing, to you or to anyone's code inside it; where the text goes
is the athlete's own act, as with the picture or the GPX file of a run. The
screen shows the text before it is copied, and the privacy page says what it
holds and where it goes (site PR #31). Guideline 5.1.2(i) is about an app
sharing personal data with third parties, third-party AI among them; I did not
read it again for this change, and a reviewer could hold that a text made for
an assistant falls under it. The notes for App Review say plainly how the text
leaves the phone.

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
the app's App Compliance page said the developer "has identified itself as a
non-trader for this app", so a declaration is in place. What follows is for
checking that it is the one you mean.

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
Compliance Requirements. For this app alone: App Compliance → Digital Services
Act → Get Started.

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

Checked again at build 52. None is fixed here. Four points are gone: the app
now asks Apple Health for the running dynamics it sends, Portuguese is
complete, from build 53 the app links to its privacy policy, and since site PR
#27 was merged on 25 December 2026 the privacy page describes what build 53
does. One thing was left out of that page, as my judgement: the heart-rate
zones, which are read with a workout on iOS 27 and only shown.

- **Accounts by invitation.** The account-deletion note rests on the app having
  no account creation. That still holds, but a person can now make their own
  account on a page of the server, and cannot delete it without the
  administrator. See [App Review information](#app-review-information).
- **Pulse is linked into release builds.** Its code is used only in debug
  builds, yet the Release build for the simulator made on 25 December contains
  it: some 29,000 symbols with Pulse in their name, and nothing that calls
  them. I did not look inside an archive made for the store. Unlinking it from Release
  would make "no third-party code" literally true.
- **The Dutch, Portuguese and Spanish store texts have not been read by a
  native speaker**, apart from you for the Dutch as it was on 25 December
  2026. What is new for 1.1 (the promotional text's last sentence, the
  paragraph about trying without a server, the What's New text) nobody has
  read. They follow the app's own words. In bytes all three descriptions are
  over 4,000 now (see [Counts](#counts)); App Store Connect counts
  characters: on 25 December 2026 it took the Portuguese one at 4,118 bytes.
  See [Other languages](#other-languages).
- **A reviewer cannot see a pasted plan without an assistant of their own.**
  What the way without a server shows unaided ends at the text of Ask for a
  Plan. A plan has dates, from the day it is pasted on, so a sample can't be a
  fixed text in the notes. A page on the site that writes a sample plan from
  the visitor's own date, with a button to copy it, would give the reviewer
  one, and the notes a line to point at it; it doesn't exist. The beta review
  of build 57 passed with this way in already in the build.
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
| Promotional text | Your AI assistant writes the plan… | 168 | 168 | 170 characters |
| Promotional text | Training plans from the AI assistant… | 148 | 148 | 170 characters |
| Description | Loopback takes the training plan… | 3933 | 3979 | 4000 characters |
| Keywords, English | marathon,half,10k… | 99 | 99 | 100 bytes |
| Subtitle, Dutch | Self-hosted AI-trainingsschema | 30 | 30 | 30 characters |
| Subtitle, Dutch | Trainingsschema op je Watch | 27 | 27 | 30 characters |
| Keywords, Dutch | hardlopen,hardloopschema… | 97 | 97 | 100 bytes |
| Promotional text, Dutch | Je AI-assistent schrijft het schema,… | 166 | 166 | 170 characters |
| Description, Dutch | Loopback neemt het trainingsschema dat… | 3990 | 4030 | 4000 characters |
| Subtitle, Portuguese | Treino em servidor próprio | 26 | 27 | 30 characters |
| Subtitle, Portuguese | Planos de treino autoalojados | 29 | 29 | 30 characters |
| Keywords, Portuguese | corrida,correr,maratona… | 95 | 96 | 100 bytes |
| Promotional text, Portuguese | O teu assistente de IA… | 165 | 165 | 170 characters |
| Description, Portuguese | O Loopback pega no plano… | 3996 | 4157 | 4000 characters |
| Subtitle, Spanish | Planes de entreno autoalojados | 30 | 30 | 30 characters |
| Subtitle, Spanish | Entrena con tu propio servidor | 30 | 30 | 30 characters |
| Keywords, Spanish | correr,carrera,maratón… | 93 | 96 | 100 bytes |
| Promotional text, Spanish | Tu asistente de IA escribe… | 163 | 168 | 170 characters |
| Description, Spanish | Loopback toma el plan de… | 3989 | 4099 | 4000 characters |
| What's New | Try Loopback without a server… | 704 | 714 | 4000 characters |
| What's New, Dutch | Probeer Loopback zonder server… | 818 | 829 | 4000 characters |
| What's New, Portuguese | Experimenta o Loopback sem servidor… | 816 | 843 | 4000 characters |
| What's New, Spanish | Prueba Loopback sin servidor… | 805 | 826 | 4000 characters |
| Review notes | Loopback is the client for… | 3938 | 3938 | 4000 bytes |
