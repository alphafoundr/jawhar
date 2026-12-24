# Jawhar relaunch: plan

Date: 2026-12-22. Owner: the Jawhar Control Plane. Spec:
`docs/superpowers/specs/2026-12-10-jawhar-relaunch-design.md` (modules in section 8, finish line in
section 9). Khalid started Stage C on 2026-12-22 and asked for one thread per module.

## How the work is ordered

Khalid takes part in the design. So the plan has two rounds.

1. **Round 1, now.** M2 builds the design system in Figma and draws the key screens as options. At
   the same time M1, M3, M4, M5 and M6 build everything that has no screen: upgrades, engines,
   offline data, endpoints, sign-in. None of them draws or restyles a screen.
2. **Round 2, after Khalid picks.** M2 finishes the screens and moves the tokens into the app. M3 to
   M6 build their screens from frames marked `approved` in `platform/design/figma-manifest.json`. M7
   (stores and website) starts.

The Control Plane resumes a settled module thread for round 2 with `t3_thread_send`.

## Working decisions

Khalid has not answered the 14 questions of the spec one by one. The recommended answers are the
working assumptions, so building can start. These steps stay closed until he says yes to them:

| Closed step | Question |
|---|---|
| Final identity and screen layouts | 2, 3, 14 |
| Turning usage counts on for real users (the code ships switched off) | 6 |
| Moving existing users to the new sync path, deleting the legacy functions, the deny-all rules | 10 |
| Submitting 2.0 to the App Store or Google Play, and replying to App Review | 12 |
| Children's profiles. The privacy page says the app is not directed at children under 13, but profiles offer ages 7 to 12. Recommended: keep those profiles, never record usage counts for them, and correct the privacy page. Settle before 2.0 is submitted | none, found by M5 |

Open for Control Plane decisions since Stage C began: merges, jawhar-api deploys that pass their
`/health` check, the site, a Windows 1.9.0 fix build, a TestFlight build for testing.

## Threads

| Thread | Module | Model | Database version | Thread id |
|---|---|---|---|---|
| M1 | Platform and release health | Opus 5.6 medium | none | `mcp:launch:527e0591…` |
| M2 | Design system and key screens in Figma | Sonnet 5.6 high | none | `mcp:launch:452ef8f2…` |
| M3 | Today and the session, engine | Opus 5.6 medium | 9 | `mcp:launch:2a3b2244…` |
| M4 | Mushaf and listening, offline data | Opus 5.6 medium | 10 | `mcp:launch:e3f53dd2…` |
| M5 | Progress and measurement, engine and endpoint | Opus 5.6 medium | 11 | `mcp:launch:7218a027…` |
| M6 | Onboarding, account and sign-in | Opus 5.6 medium | none | `mcp:launch:14119805…` |
| M7 | Stores and website | starts in round 2 | none | |

The local database is at version 8. A thread uses only its own number. No app release is cut from
`main` between the first and the last of these merges, because a user who skips a number would miss
its migration. M1's Windows build is cut before them.

### M1, round 1 rows

1. Windows fix build. The Windows app in users' hands (1.9.0.2) fetches Quran content through the
   dead Vercel address. `main` already points to `jawhar.alphafoundr.com/api/proxy`. Prove on the
   GitHub Windows runner that the installer upgrades 1.9.0.2 in place, keeps
   `%APPDATA%\com.example\Jawhar\hifz_data.db`, removes the old `quran_app.exe` and starts. Then
   release it as `v1.9.0.3-windows`. The release becomes `latest`, so carry over every asset that the
   website's download links name.
2. Current stable Flutter and Dart, then the package majors listed in the ledger, except
   `google_sign_in` and `sign_in_with_apple`, which M6 takes after this merges. Update the Boat
   toolchain pins with it. M1 is the only owner of `pubspec.yaml` versions until this merges.
3. Remove the old Vercel origin from the `server/api` CORS list.
4. Phase 8 runbook: write down what each gate still needs, with the exact read-only commands, and
   what access is missing. Execute no runbook step.

### M2, round 1 rows

1. Figma files in the `JAWHAR` folder (`601086470`, team `1164594343267950801`):
   `Jawhar · Design system`, `Jawhar · App`, `Jawhar · Explorations`. The six older files stay
   untouched. Their research pages (`Jawhar App`, page `UX Research`) are input, their look is not.
2. Variables: primitives, semantic colour with light and dark modes, spacing, radius, size, type.
   Values and rules come from `docs/design/directions/2026-12-22-black-and-four/` (Khalid,
   2026-12-22: Cadence's black, white and grey with four own colours, HealsFit's button in black).
   Everything is bound, so a change of value never changes a screen.
3. Core components with their states, and Lucide icons: buttons, top bar, three-tab bar, plan row,
   session steps, Quran frame, verse block, audio player, page strip, segmented control, switch,
   field, sheet, banner, skeleton, empty state, juz cell, session-done moment.
4. A flow page in Explorations: first open, Today, the four session steps, done, and the way back to
   the mushaf and Progress.
5. Three different layouts each for Today, the session, the mushaf with its verse sheet, and
   Progress. The recommended one also in dark and in Arabic, mirrored right to left.
6. Library published, `platform/design/figma-manifest.json` exported, binding checks at zero, PNG
   exports and one overview sheet in `docs/design/explorations/2026-12-22/`.

Quran text in a frame is copied from `docs/design/directions/2026-12-10/quran-page-562.json` and read
back from Figma character by character. It is never typed or generated.

### M3, round 1 rows

1. The session engine in `packages/hifz_core/lib/src/session/`: understand, memorise, recite, review,
   with skip, pause and resume after the app is killed.
2. The review step picks the card type itself and offers similar verses when today's pages have them.
3. One "today" model: sabaq, sabqi, manzil, the werd row, time estimate, done state.
4. The app-side provider and storage (database version 9), recording the day through the outbox.
5. A test that completes a full day signed out and offline.

### M4, round 1 rows

1. Audio for today's pages downloads ahead and plays offline, with a size limit and clean-up.
2. Translation, brief tafsir and occasion of revelation for today's verses are available offline.
3. Warsh works everywhere Hafs does: text, page data, audio, plan. List and close each gap.
4. The bundled English translation (`en_85.json`, Abdel Haleem) is under copyright. Find the terms
   the app uses it under. If there are none, name the best translation whose terms allow bundling.
5. Existing faults: play starts at the page's first verse when none is selected (audit S1), raw verse
   references shown to users anywhere (C2), wrong unit order and plurals (C1).

### M5, round 1 rows

1. Each juz as solid, slipping or due, derived in `packages/hifz_core/lib/src/progress/` from the
   facts that exist today.
2. Usage counts: an event list, `jawhar-api` endpoint, client recorder and opt-out setting. No
   personal data, no Quran content. Switched off by configuration on both sides.
3. The admin read endpoint for daily active users, sessions finished and install to first session.
4. Draft texts for the privacy policy and both stores' data forms.

### M6, round 1 rows

1. The cause of the App Review failure "Sign Up Not Completed" with Sign in with Apple on iPad, and
   its fix.
2. `google_sign_in` and `sign_in_with_apple` majors, after M1 row 2 merges.
3. First-open logic: language, riwaya, optional plan, optional sign-in last. No new screens.
4. Account deletion from the app to the server, checked end to end against the emulator.
5. A TestFlight build with the fix, and a five-minute test script for a real iPhone.

### Checks and merges of round 1, in order

The first run is at 2026-12-23 00:05 UTC. Each PR body lists its own commands. A step starts when the
one above it is green. Steps 2 and 3 may run beside step 1.

1. PR 15, Windows 1.9.0.3: `windows.yml` from `integrate/2026-12-22-windows`. M1 reads the log and
   the screenshots, then the Control Plane tags `v1.9.0.3-windows`.
2. PR 24 (signed-out requests), then PR 25 and PR 27 together (long-term review). Neither changes the
   database. Merging PR 25 deploys jawhar-api and is the first deploy since June: check the Google
   login step first, then `/health`, then one real plan.
3. PR 16 (old Vercel origin), PR 17 (Phase 8 status), PR 19 (server packages). PR 16 and PR 19 deploy
   jawhar-api, one at a time.
4. After the Windows tag: PR 20 (Flutter 3.50), with the `ci-jawhar` snapshot rebuilt from its branch
   first.
5. PR 23 (session, database 9), then PR 29 (offline content, Warsh) with PR 31
   (English translation) stacked on it, PR 22 (usage counts, off), PR 26 (sign-in) and
   PR 30 stacked on it (one cloud owner and one database file per account), each with the new `main`
   merged in. PR 30 is read and accepted at 5b8b8e7. It conflicts with PR 22
   (`main.dart`, `session_provider.dart`) and PR 23 (`main.dart`, `hifz_database_service.dart`,
   `outbox_service.dart`), so M6 merges the new `main` into it last. The version 9 migration stays
   inside `HifzDatabaseService._openFile`, which runs it for every account's file. New code of PR 23
   that waits between reads and writes takes `pinned()`, and its providers drop their rows when
   `HifzDatabaseService.file` changes.
6. TestFlight from an `integrate/` branch that holds PR 26 and the merged iOS lane. Enable `ios.yml`
   for that run. Khalid then tries Sign in with Apple on a real iPhone.

### Round 2, approved so far

- Khalid approved the juz grid for Progress on 2026-12-24. M5 builds it, and first moves the design
  tokens and IBM Plex into the app from `platform/design/figma-manifest.json`. M2 no longer owns that step.
- New screens stay behind the compile-time switch `NEW_DESIGN`, off by default, until all four key
  screens are in. A 1.9.x fix can then still be cut from `main`.
- Khalid approved Today, the session, the verse sheet and the Quran page on 2026-12-24. The source is
  `docs/design/screens/core/README.md`.
- M3 builds Today, the three-tab bar and the session. It owns `app_shell.dart` and the shared parts in
  `lib/widgets/jawhar/`: the main button, the path step, the rating bar and the tab bar.
- M4 builds the Quran page, the verse sheet and the audio player. It uses M3's shared parts only after
  they are in `main`, and keeps the round button in its own files.
- New wording: M3 adds at the end of both `l10n` files, M4 directly before `juzGridTitle`.
- The first-open screens wait for Khalid's pick in M2's thread. M6 writes no screen before it.
- The app icon and store art follow the black and white diamond. M7 does that work.
- M3, before the app reads the server's plan: the server regenerates its copy of today's plan after any
  session fact. After a juz review, that copy moves to the next lines for someone learning part of a page.
- After Khalid approves the Mushaf index and the settings (`docs/design/explorations/2026-12-24-index-and-settings/`
  on PR 41), M4 builds the index and M6 the settings. In Arabic, no label stays in English.
- M4, before 2.0: Quran pages with the 15 lines of print. In the same work, pause marks no longer touch the
  basmala above the first line, and Arabic quotations in the English tafsir stand at the right.
- A native reader checks the Arabic texts that start with `juzGrid` in `lib/l10n/app_ar.arb` before 2.0.

### Round 2 additions found in round 1

- M6: the optional plan setup asks which juz the person already knows and stores them through
  `OutboxService.replaceRotationAndEnqueue`. Today nothing in the app writes that list.
- M3: connect `sessionStarted()` and `sessionFinished()` to `onStarted` and `onFinished` of
  `DailySessionProvider` once PR 22 is merged.

- M4: switches for mobile data and for clearing downloaded audio. Warsh pages are seen on a device and
  read by someone who recites Warsh before 2.0.
- M6, in that same merge: `QuranReadingProvider` reads the riwaya again when `localDataChanged` fires.
  Today a sign-in that finishes outside the profile and setup screens shows the previous person's
  riwaya until restart.
- M2 and M6: show which profile is saved on this device only (`HifzProfileProvider.isDeviceOnly`, text
  `profileDeviceOnly`). No screen says so yet.
- M2: Today for a new user (PR 34) opens on "Set up a plan", but plan setup is optional and PR 26 gives
  every new user a starter plan. Redraw it with the starter portion and "Begin today's session", and
  setup as a smaller row below.
- M3: add an optional `notes` to `VerseMeaning` when PR 23 is resumed. M4 then fills it, and the session
  opens the notes on a tap. Until then the notes follow the translation as plain text (PR 31).
- Database numbers 10 and 11 are not used. The next migration after M3's 9 takes 10.

## Rules for every thread

- Read `AGENTS.md`, the spec, this plan and `docs/delegation.md` in the skills library first. Start
  with a census of your rows: what exists, what is missing, with file and line.
- Work in your own worktree and branch. Open a draft pull request, push often, never force-push,
  never mark it ready and never start a workflow. The Control Plane runs CI and merges, `windows.yml`
  and `ios.yml` included: the command guard refuses a start from a worker branch.
- This machine has no Flutter or Dart. Run analysis and the changed tests with
  `node ~/alphafoundr-skills/scripts/boat-check.mjs -- <command>`. The project has 40 starts a day for
  all threads: plan for at most 7 each, and put several checks in one command.
- Do the work yourself. At most one delegate at a time, by the routes in `docs/delegation.md`.
- Shared files: `packages/hifz_core/lib/hifz_core.dart` and `server/api/lib/app.dart` take one added
  line per new module. The golden fixtures in `hifz_core` do not change. New wording goes at the end
  of both `l10n` files.
- Frozen: `functions/**`, `firestore.rules`, App Check enforcement. The offline core loop never waits
  on a network. Real users' data is never deleted or overwritten.
- Nothing waits on a key, an account or an answer. Build the real adapter and the offline one, log
  "decided by recommendation", continue.
- Report in at most 300 words: rows closed and open, checks with results, pushed SHA, what waits, then
  a `Not verified:` line.

## Control Plane's own work

Merge order: M1 row 1, M1 row 2, then M3, M4, M5, M6 as they finish. Batch finished branches for one
CI run. Show Khalid the round 1 designs as soon as M2 reports. Keep `docs/ledger.md`.
