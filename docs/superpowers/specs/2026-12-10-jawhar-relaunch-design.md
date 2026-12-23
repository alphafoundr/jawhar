# Jawhar relaunch: design

Date: 2026-12-10. Author: the Jawhar Control Plane, for Khalid. Status: in execution since
2026-12-22; section 12 says what is decided and what is still open.

Sources: `docs/ledger.md` (state census of 2026-12-10), `docs/design/2026-12-10-current-app-audit.md`
(design system scorecard and critique), `docs/briefs/2026-12-10-jawhar-visual-direction.md` (visual
brief), `docs/product-strategy.md`, `docs/brand-strategy.md`, `docs/roadmap.md`, `AGENTS.md`, the
code at commit 6167f34. The repository is public: this document carries no private figures.

## 1. What Jawhar does today

Jawhar is a Quran memorisation app with a full mushaf inside it. Version 1.9.0 is live on Google Play
(production track) and on Windows (GitHub release with an installer). On iOS it was submitted and
rejected twice; the open rejection is a Sign in with Apple failure on the reviewer's iPad, and the app
has never run on a real iPhone or iPad. The public TestFlight link on the website serves no build,
because builds 27 and 28 expired.

What a person can do in it:

- Read the Madani mushaf in Hafs or Warsh, page by page, with a page strip, search and bookmarks.
- Listen to 40+ reciters with the verse highlighted as it plays.
- Open a verse's translation, a brief or detailed tafsir, and its occasion of revelation.
- Set up a memorisation profile; get a daily plan of sabaq (new), sabqi (recent) and manzil (old)
  that adapts to how sessions go; run a timed session with repetition counts and a self-rating.
- Review with six flashcard types on a spaced-repetition schedule, and practise similar verses
  (mutashabihat).
- Track a daily reading portion (werd), see weekly analytics, share a progress PDF.
- Sign in with Google or Apple to sync across devices through the jawhar-api service; everything
  works signed out and offline.

The engineering under it is sound and recent: an offline-first app, a shared pure-Dart core
(`hifz_core`) that both the app and the server run, an idempotent facts write path, a Cloud Run API,
and contract tests. The cloud-first migration stopped halfway: the soak week that should have gated
the switch-over opened in June and was never closed, so two write paths, the legacy Cloud Functions
and an open Firestore rule set are all still live.

## 2. Who it is for

The strategy documents name five segments: serious independent memorisers (50%), casual readers
(20%), returning huffaz (15%), parents and teachers (10%), exploratory learners (5%). These numbers
are targets, not measurements: the app records no product analytics, so nobody can say today who
uses Jawhar or what they do in it. The facts ledger on the server could answer part of it, and the
admin panel planned in June was meant to.

The person the product is built for, by every sign in the code, is the self-directed memoriser who
wants a plan: someone memorising alone or with a weekly teacher, who struggles most with revision.
Revision is most of hifz, and the plan engine (sabaq, sabqi, manzil with calibration) is the deepest
and least copyable thing Jawhar has.

## 3. What users do in it

Unknown, and that is the first weakness. There are no usage events, no funnel, no retention numbers,
and no store reviews collected in the repo. The relaunch measures before it cuts deeper: module 5
adds privacy-respecting usage counts and the admin view, and the first month of 2.0 data decides the
second round of cuts.

## 4. Where it is weak

Product

1. Too many products in one. About 40 features across five tabs (Home, Read, Understand, Practice,
   Profile), 74,000 lines of Dart, one maintainer. The "Read, Understand, Memorize" framework explains
   the sprawl but does not reduce it: every tab looks equally important, so none is.
2. The differentiator is in the wrong place. "Memorisation with meaning" is the thesis, but meaning
   lives in a separate Understand tab and a sheet you open by choice. Nothing in the daily session
   asks the memoriser to understand today's verses before memorising them.
3. Practice is a games menu. Six flashcard types and two mutashabihat entries compete with the plan
   on Home and have their own tab, though reviewing is part of the plan's sabqi and manzil.
4. Thin features are named like big ones. "Accountability partners" and "teacher mode" are a share
   sheet and a PDF. "AI plans" are a deterministic plan engine with a calibration call to a model;
   the label promises more than it does and the brand voice says not to sound like that.
5. Claims nobody can check. "The first Quran memorisation companion built on understanding",
   "desktop-first moat", segment percentages: none has evidence behind it.

Release and operations

6. iOS is not launched, and nobody has tested it on a device.
7. The migration is half done: legacy functions still deployed as a rollback (their Node runtime may
   be past Google's decommission date of 2026-10-30), `firestore.rules` still open, App Check
   log-only, most users still on the legacy write path.
8. CI broke while idle: the newest Flutter no longer resolves the project's dependencies, so the
   test workflow on `main` fails at dependency resolution today. The Boat CI lane pins Flutter.
9. Store presence is weak: upscaled screenshots in a drawn phone frame, listing copy from June.

Design

10. The design was never made for Jawhar. `DESIGN.md` is Vercel's public design description; the
    colours are Vercel's workflow colours. Muted text fails contrast in both themes (2.7:1 and
    3.7:1 against 4.5:1). Figma holds only drafts from 2025
    and May 2026 (corrected 2026-12-22). Token adoption is 29% for colour and 42% for type.
    Details: the audit.

## 5. What Jawhar should become

One sentence: **the daily hifz companion that makes you understand today's verses before you
memorise them, and never lets you lose what you memorised.**

Three changes carry it.

1. **The day is the product.** The app opens on Today: today's sabaq, sabqi and manzil, one button to
   start. The session is the core loop: understand (translation and brief tafsir of today's new
   lines, with the occasion when there is one), memorise (listen, repeat, count), recite (self-test,
   rate), review (the due cards for these pages, folded into sabqi and manzil). Understanding is a
   step of the session, not a tab.
2. **Revision you can trust.** The plan engine stays the heart. Flashcards stop being a menu and
   become the review step's tool, picked by the engine. Progress shows what is solid, what is
   slipping and what is due, per juz, not weekly charts.
3. **The mushaf stays first class.** Reading and listening are still free, complete and offline. They
   are where most people start and where the day's portion opens.

Navigation becomes three tabs: **Today**, **Mushaf**, **Progress**, with settings and account behind
the profile button. Understand and Practice are removed as tabs; their content moves into the session
and the mushaf's verse sheet.

Positioning stays "Memorize with Meaning". The marketing story becomes the session, not the feature
list: understand it, memorise it, keep it.

Version: this is 2.0, the design and experience release that `AGENTS.md` reserved.

### Cut, fold or keep

| Today | Decision | Where it goes |
|---|---|---|
| Understand tab (Today's Study Context, Stories, Themes, surah browser) | Fold | Session's understand step; Stories and Themes become reading lists in the mushaf index if usage data later shows demand |
| Practice tab, six card types | Fold | The review step uses the engine's choice of type; a "practise anyway" entry stays in Progress |
| Mutashabihat practice | Keep, move | Offered inside review when today's pages have similar verses |
| Accountability partners, teacher mode | Rename and shrink | "Share progress" in Progress |
| Weekly analytics | Replace | Progress per juz: solid, slipping, due |
| Werd (daily reading portion) | Keep | A row on Today for people without a memorisation plan |
| "AI plan" wording | Drop the label | "Adaptive plan" |
| Web app build | Cut as a product | The website stays; the Flutter web target is not shipped (Firebase Hosting is already off) |
| Linux and macOS targets | Cut | Not shipped today; kept compiling only if free |
| Windows | Keep | Maintained, not leading |
| Showcase and API debug screens | Remove from release builds | Debug builds only |

## 6. Outside connections, and the adapter rule

Nothing in the relaunch waits on a provider, a key or an account. Every outside connection has a real
adapter and an offline or sandbox adapter chosen by configuration, and the offline core loop never
depends on one.

| Connection | Real adapter | Sandbox or offline adapter |
|---|---|---|
| jawhar-api (facts, plan, analytics, AI calibration, content token) | Cloud Run `/v1` | `hifz_core` running locally (exists) |
| Vertex AI plan calibration | Server-side, service-account auth | Deterministic calibration in `hifz_core` (exists) |
| Quran Foundation content API (translations, tafsir) | Server-issued content token | Bundled translations and cached tafsir (partly exists; module 3 completes it for the session's understand step) |
| Audio (mp3quran, quranicaudio) | Streaming | Downloaded audio for today's pages (new in module 4) |
| Firebase Auth (Google, Apple) | Live | Signed-out mode (exists) |
| Product analytics (new) | Server-side event counts through jawhar-api | Local no-op recorder, switched by configuration and by the user's opt-out |
| App Store Connect, Google Play | APIs with the stored service credentials | Dry-run listing and build checks |
| Sentry | DSN | No-op |

## 7. What stays out, and waits on nobody

- Native Kotlin or Swift clients: not in 2.0. The `/v1` contract and the `hifz_core` golden fixtures
  stay stable so they stay possible.
- Recitation checking by speech recognition: out (Tarteel's ground, per the brand strategy).
- Paid features, ads, subscriptions: none in 2.0.
- Social features beyond sharing progress: none in 2.0.
- New languages beyond English and Arabic: decided in the grilling round.

## 8. Modules

Seven modules, each owned by one thread in its own worktree until its census is at 0. The plan
(Stage C) assigns thread ids, file ownership and the order.

| # | Module | Owns | Finishes when |
|---|---|---|---|
| M1 | Platform and release health | Toolchain upgrade (Flutter, Dart, packages, Gradle, Xcode settings), the Phase 8 runbook to its end (soak gates, facts write path for every user, legacy functions deleted, deny-all rules, App Check on Android, `v1.9.0` tag), the deploy workflows on Boat, the Windows upgrade path | The runbook's exit criteria are all ticked and CI is green on a current Flutter |
| M2 | Design system and identity | The chosen direction built in Figma (variables for colour, type, spacing, radius in light and dark; core components), `DESIGN.md` rewritten from it, the app's theme layer, a value-preserving sweep of the 190 raw colours and 711 raw font sizes onto tokens, contrast checks in CI | Token adoption at 100% outside the theme layer, every text pair passes AA in both themes in a CI check, Figma and code agree on every variable |
| M3 | Today and the session | The Today screen, the session with its four steps (understand, memorise, recite, review), the review step's card choice, mutashabihat inside review, werd on Today, removal of the Understand and Practice tabs | A memoriser can do a full day signed out and offline, from Today through all four steps, and the day is recorded |
| M4 | Mushaf and listening | The reading screen and tablet layout in the new system, the verse sheet (translation, tafsir, occasion), audio player, offline audio for today's pages, Hafs and Warsh parity, bookmarks | Reading, the verse sheet and audio work offline for downloaded pages in both riwayat, on phone and tablet |
| M5 | Progress and measurement | Progress per juz (solid, slipping, due), share progress, opt-out usage counts through jawhar-api, the admin view for Khalid, privacy policy and store data-safety updates | Progress screen shipped; the admin view shows daily active users, sessions completed and the funnel from install to first session, with no personal data |
| M6 | Onboarding, account and sign-in | First-open flow (language, riwaya, optional plan setup, optional sign-in last), Sign in with Apple verified on a real device, Google sign-in, account deletion, the profile and settings sheet | A new person reaches their first session in under three minutes, signed out; Apple and Google sign-in pass on real devices |
| M7 | Store presence and the website | App Store launch of 2.0, Play listing and screenshots from the new screens, the website rebuilt on the new identity, download links, the TestFlight link kept alive | 2.0 is live on the App Store and Google Play with new listings, and the website shows the new identity |

Shared dependencies, each with one owner who ships it first: the theme layer and tokens (M2; M3, M4,
M5 and M6 build on its interface and use placeholder tokens until it lands), the jawhar-api events
endpoint (M5), the toolchain pin (M1, first).

## 9. Finish line

The relaunch is done when all of these are true at `main`'s head:

1. CI on Boat is green on a current stable Flutter, and `quality.yml` runs the app, `hifz_core` and
   server suites.
2. The Phase 8 runbook's exit criteria are all ticked and `v1.9.0` is tagged.
3. The Figma library is the source of every colour, type style, spacing and radius value; a CI check
   shows 0 drift between Figma variables and the code tokens and 0 raw colour or font-size literals
   outside the theme layer.
4. Every text and control pair passes WCAG 2.2 AA in light and dark, checked in CI.
5. The app has three tabs (Today, Mushaf, Progress) and no Understand or Practice tab.
6. A full day (understand, memorise, recite, review) completes signed out and offline, covered by an
   integration test on CI.
7. Reading, the verse sheet and audio work offline for downloaded pages in Hafs and Warsh.
8. Progress shows each juz as solid, slipping or due, and share progress works.
9. Usage counts reach the admin view with no personal data, users can opt out, and the privacy
   policy and both stores' data forms say so.
10. Sign in with Apple and Google pass on a real iPhone and a real Android phone.
11. 2.0 is live on the App Store and Google Play with screenshots of the new screens, and the
    Windows installer upgrades 1.9 in place without losing local data.
12. The website shows the new identity and its download links work.
13. A design critique by an independent reviewer on the shipped screens has no P0 or P1 open.
14. The final defensive security review of the branch has no open finding.

## 10. Stop list

Stop and ask Khalid only for: a step that deletes or overwrites real users' data; a force-push;
anything sent to a person outside the run (App Review replies included); a new public address; and
the first submission of 2.0 to each store. Everything else, merges and deploys included, is the
Control Plane's.

## 11. Grilling round

Business questions only, each with a recommended answer. Asked in the Control Plane thread on
2026-12-10. "Yes" accepts the recommendation.

1. Who 2.0 is for. Design 2.0 for the self-directed memoriser who wants a daily plan. Readers keep a
   complete, free mushaf but are not the design target.
2. Navigation and cuts. Three tabs (Today, Mushaf, Progress). The Understand and Practice tabs go;
   their content moves into the session and the verse sheet, as in section 5's table. "AI plan"
   becomes "adaptive plan" and "accountability partners" becomes "share progress".
3. Identity. Replace the black-and-white look with a new identity of Jawhar's own. Keep the name and
   "Memorize with Meaning", evolve the diamond logo, and Khalid picks one of the two directions now
   being explored.
4. iOS timing. Do not release 1.9 on the App Store. Fix Sign in with Apple, keep TestFlight alive
   with a fresh 1.9 build, and launch iOS with 2.0.
5. Real-device test. Khalid, or someone he names, runs a five-minute Sign in with Apple test on a
   real iPhone when the fresh TestFlight build is up.
6. Usage counts. Collect anonymous usage counts (sessions started and finished, screens opened,
   install-to-first-session funnel) through jawhar-api, with no personal data and no Quran content,
   an opt-out in settings, and the privacy policy and store forms updated.
7. Money. Jawhar stays free in 2.0: no ads, no subscription, no paid features, no donation prompt.
8. Languages. English and Arabic only in 2.0. French and others wait for usage data.
9. Warsh. Warsh is a full equal of Hafs in 2.0: plans, sessions, offline text and audio.
10. Legacy sync. Move every user to the new sync path and delete the legacy Cloud Functions. Old app
    versions keep working offline but must update to sync, through the existing update banner.
11. Platforms. Android and iOS lead; Windows stays supported with its installer; the Flutter web app,
    macOS and Linux are not shipped. The website stays.
12. Store submissions and App Review. The Control Plane submits 2.0 to both stores and answers App
    Review messages without asking each time, once the finish line checks pass, and reports what it
    sent.
13. Runners outside Boat. `ios.yml` keeps a GitHub macOS runner and `windows.yml` a GitHub Windows
    runner, because Boat has neither machine. Both run only on release tags or by hand.
14. Identity pick. Two directions are in `docs/design/directions/2026-12-10/` (`comparison.png`).
    Paper Margin: the printed mushaf's margin, a serif, lapis blue on paper. Cut Stone: the cut jewel,
    a light sans, garnet on limestone. Recommended: Paper Margin, with Cut Stone's thin cut-corner
    motif kept for the single "session done" moment. It is the calmer of the two, its blue cannot be
    confused with the error red, and it matches the character "quiet, warm like paper and ink".

## 12. Answers

2026-12-22. Khalid asked to update the whole project end to end and to launch one thread per module,
which starts Stage C. He did not answer the questions one by one. The recommended answers are working
assumptions. The plan `docs/superpowers/plans/2026-12-22-jawhar-relaunch.md` lists the steps that
stay closed until he says yes: identity and layouts, usage counts on, the user migration with the
legacy deletions, and the 2.0 store submissions.

2026-12-22, question 14. Khalid replaced both directions with a new one: Cadence's black, white and
grey with four own colours for status and card types, and HealsFit's gradient button in shades of
black. Values and rules: `docs/design/directions/2026-12-22-black-and-four/`. Final screens still wait
for his approval.
