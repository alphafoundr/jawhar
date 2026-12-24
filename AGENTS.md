# AGENTS.md — Agent Instructions for the Jawhar Repository

Read this before changing anything. It is the distilled, hard-won context from
the 2026-06 cloud-first migration (v1.9) plus the project's standing
conventions. The commit history is detailed; this file is the map.

---

## 1. Architecture snapshot (post-v1.9 migration, June 2026)

**Jawhar is cloud-first: the Flutter app is UI + local cache; the backend owns
truth.**

```
Flutter app (Android / iOS / Windows / Web)
  • UI + SQLite cache (hifz_data.db) + uid-partitioned outbox
  • packages/hifz_core runs locally as the offline fallback
        │  HTTPS /v1 + Firebase ID token
        ▼
jawhar-api — Dart shelf on Cloud Run (europe-southwest1)
  • single write path: POST /v1/me/facts (transactional, per-fact idempotent)
  • plan/SRS/streak/analytics derived server-side via hifz_core
  • Vertex AI (service-account auth, NO API keys) for AI plan/calibration
  • QF content tokens served server-side (POST /v1/content/token)
        ▼  Admin SDK
Firestore (project quran-app-e5e86)
```

Key directories:

| Path | What it is |
|---|---|
| `packages/hifz_core/` | Pure-Dart shared brain: SRS engine, plan generation, fact DTOs, derivations. Used by BOTH app and server. The JSON golden fixtures in `test/fixtures/` are the cross-language parity spec — never break them casually. |
| `server/api/` | The jawhar-api Cloud Run service (shelf). All `/v1` handlers, FirestoreGateway, middleware (auth, rate limit, App Check log-only, CORS, body limit). |
| `lib/services/outbox_service.dart`, `sync_worker.dart`, `write_path_store.dart` | Client outbox: facts queue, drains, backfill, per-user `writePath` gating. |
| `functions/` | **Legacy TS callables — FROZEN.** Still deployed as the AI rollback path during the soak. Do not modify; demolition is runbook-gated. |
| `website/` | Next.js marketing site at jawhar.alphafoundr.com. It runs as the Cloudflare Worker `jawhar-site` since 2026-12-13, and `npm run deploy:cf` in `website/` deploys it (`website/deploy/README.md`); a push deploys nothing. Its `/api/proxy` serves Quran content to the Windows and web app. Download links use `releases/latest/download/*` (version-independent). |
| `docs/PHASE8_LOCKDOWN_RUNBOOK.md` | The gated demolition-day checklist (deny-all rules, functions deletion, App Check enforcement, v1.9.0 tag). |
| `docs/decisions/` | Committable architecture decision records. |

The detailed migration roadmap (`docs/CLOUD_FIRST_MIGRATION_ROADMAP.md`) is
**deliberately gitignored** (contains operator/billing identifiers); ask the
repo owner for it when working on this machine.

### Names kept on purpose

- Windows `CompanyName` (`com.example`) and `ProductName` (`Jawhar`) in
  `windows/runner/Runner.rc` determine the path used by
  `path_provider_windows`. Keep `%APPDATA%\com.example\Jawhar` reachable so
  upgrades can open `hifz_data.db` and drain the unsynced outbox.
- Inno Setup's effective `AppId` is `Jawhar`, inherited from `AppName` in
  `windows/installer/jawhar.iss`. Setup uses it to find the previous
  installation and its uninstall record.
- Android's `applicationId` and namespace are `com.alphafoundr.jawhar`.
  The application ID identifies the installed app and its private data,
  and the namespace keeps generated Android classes in their existing
  package.
- The iOS bundle ID is `com.alphafoundr.jawhar`. It identifies the app to
  iOS and the App Store and ties it to its provisioning and entitlements.
- macOS `PRODUCT_BUNDLE_IDENTIFIER` is `com.example.quranApp`. It keeps
  the app's bundle identity and preferences stable.
- Linux `APPLICATION_ID` is `com.example.quran_app`. GTK uses it to
  register the app and match it to desktop entries.
- Firebase project ID `quran-app-e5e86` identifies the existing Auth and
  Firestore project. Keep its Firebase app registrations, including the
  legacy Android client in `google-services.json`.
- Database filenames and SharedPreferences keys let upgrades find stored
  data and settings. Android Keystore aliases select the existing signing
  keys needed for install upgrades.

## 2. Current state & hard gates (as of 2026-12-24)

Read live state before acting; the ledger `docs/ledger.md` records the latest census.

- Google Play: 1.9.0 (25) is live on production, beta, alpha and internal.
- App Store: 1.9.0 (28) was rejected twice (2026-08-20 metadata, fixed;
  2026-08-28 Sign in with Apple "Sign Up Not Completed" on the reviewer's
  iPad). The submission is still open with unresolved issues, and TestFlight
  has build 29 for internal testers since 2026-12-23. The public TestFlight link serves no build.
- Windows: v1.9.0.3-windows is the latest GitHub release, with the installer and the Android APK.
  A tag on a `[skip ci]` commit starts no run. Start `windows.yml` from an `integrate/` branch with
  `release_tag=<tag>`: it publishes to that tag and refuses code that differs from it.
- jawhar-api on Cloud Run runs commit 2b0385a (2026-12-24). Google accepts deploys from `alphafoundr/jawhar` only.
- The Phase 8 runbook is still gated: neither gate is signed off; only step 6
  (Firebase Hosting disabled) is done.
- **FROZEN until the runbook says otherwise:** `functions/**`,
  `firestore.rules` (the deny-all flip is a runbook step), App Check
  enforcement (log-only is the ceiling), the final `v1.9.0` tag.
- The first user runs `writePath: facts` (flag lives at
  `users/{uid}/meta/server.writePath`; rollback = set it back to `legacy`).
  Other users remain on `legacy` until rollout.
- Versioning: **this architecture era is v1.9.x. v2.0 is reserved for the
  design/UX overhaul** (admin panel, analytics dashboards, possible native
  Compose/Swift clients on this same backend).
- Relaunch: Stage C runs since 2026-12-22 (Khalid) from
  `docs/superpowers/plans/2026-12-22-jawhar-relaunch.md`, with the spec in
  `docs/superpowers/specs/2026-12-10-jawhar-relaunch-design.md`. The plan's "Working decisions" table
  lists what stays closed until Khalid says yes: submitting 2.0 to a store, moving existing users to
  the new sync path, deleting the legacy functions, and turning usage counts on.
  A push to `main` under `server/**` or `packages/hifz_core/**` deploys jawhar-api, so only the
  Control Plane merges those paths. The site is a Cloudflare Worker since 2026-12-13 and deploys only
  through `npm run deploy:cf` in `website/`.
- Figma: the design system and screens live in the `JAWHAR` folder of the Alphafoundr team, as
  `Jawhar · Design system`, `Jawhar · App` and `Jawhar · Explorations`. Older files there and in
  `QURAN APP` are drafts and are not a source. `DESIGN.md` still describes Vercel's site: do not
  build new screens from it.
- Real users' data is never deleted or overwritten (Khalid, 2026-12-10).

## 3. Invariants — violate these and things break in production

1. **The offline core loop is sacred.** Memorization, reviews, reading, and
   plan generation must work with zero network. Anything that blocks offline
   (including the `minSupportedBuild` force-update gate) may block **sync
   only**, never the loop.
2. **`/health`, never `/healthz`.** Google Front End intercepts the literal
   path `/healthz` on `*.run.app` hosts and returns its own 404 before the
   container sees it. Never name an endpoint `/healthz`.
3. **Facts are idempotent and uid-scoped.** uid comes ONLY from the verified
   ID token, never the body. Byte-identical replay returns `applied: false`.
   Numeric bounds (page 1–604, status 0–3, rating 0–3) are enforced in the
   typed handlers — they replaced the Firestore rules validators.
4. **Deploying server/api requires the staged build context** (vendor
   `packages/hifz_core`, append a `dependency_overrides` path, strip
   `resolution: workspace` with CRLF-tolerant seds). The canonical recipe is
   the "Stage build context" step in `.github/workflows/deploy-api.yml`.
   A bare `gcloud run deploy --source server/api` cannot resolve hifz_core.
   **No app release from `main` before the server runs the same `hifz_core`.**
5. **Cloud Run env discipline:** deploys use `--update-env-vars` /
   `--update-secrets` (never `--set-`), so out-of-band vars (SENTRY_DSN,
   GEMINI_MODEL, the QF content secret mount) survive.
6. **Manzil rotation** is server-persisted; mutate it only via
   `OutboxService.replaceRotationAndEnqueue` (the raw DB mutators bypass
   sync). **`PUT /v1/me/profiles` must not get client callers** until the
   facts-refold precondition in the runbook is implemented.
7. **Build/run flags:** every `flutter run/build/test` needs
   `--dart-define-from-file=.env` (see §6).
8. Windows builds: `windows/CMakeLists.txt` carries the MSVC
   experimental-coroutine silencer and CI sets
   `CMAKE_POLICY_VERSION_MINIMUM=3.5` — both compensate for runner-image
   drift; remove only when the Firebase C++ SDK / plugins catch up.
9. iOS CI: fastlane is **pinned in `ios/Gemfile`** (2.236.0 corrupted ASC
   keys — fastlane/fastlane#30065) and **cocoapods must stay in that
   Gemfile** (`pod` breaks under `bundle exec` otherwise). **The lane never
   creates or revokes a certificate.** Other apps on the Apple team sign with
   the same one. It imports that certificate from the secrets
   `IOS_DISTRIBUTION_P12_BASE64` and `IOS_DISTRIBUTION_P12_PASSWORD` (vault
   entries `alphafoundr-ios-distribution-p12` and
   `alphafoundr-ios-distribution-credentials`), and reads the profile
   `Jawhar App Store (shared distribution)`. When either is missing or expired
   it stops. Until 2026-12-22 it revoked every distribution certificate, so
   never run `ios.yml` on a ref older than that change. A plain `v*` tag
   starts it too.

10. **One cloud slot per account, one data set per account.** The client writes
   to `users/{uid}` only through `AccountSlot`, which refuses every profile but
   the slot's owner. `DeviceAccount` decides whose data is on the device: each
   account has its own database file, and preferences are set aside on a
   switch. A provider that keeps rows in memory drops them when
   `HifzDatabaseService.file` changes, and work that waits between a read and
   a write takes `HifzDatabaseService.pinned()` first. A new preference key is
   set aside too, unless `LocalStorageService` lists it as a device setting.
   Anything a person leaves outside the database and the preferences, such as
   a file, is deleted in `eraseDevice` in `main.dart`.

## 4. Testing & CI map

| Suite | Command | Gate |
|---|---|---|
| App | `flutter test` (root) | 5% coverage floor (`tool/check_coverage.dart`) |
| hifz_core | `dart test` in `packages/hifz_core` | **80% coverage gate** — domain logic lives here |
| Server | `dart test` in `server/api`; full suite via `firebase emulators:exec --only firestore "cd server/api && dart test"` | Contract tests incl. replay/kill-mid-drain/A→B isolation |
| Local emulator | needs JDK 21+ (`JAVA_HOME` → Temurin, not the Android Studio JBR) | |

Workflows: `quality.yml` (every push: analyze + all suites),
`deploy-backend.yml` (functions+rules+indexes via WIF), `deploy-api.yml`
(jawhar-api → Cloud Run, gated by a post-deploy `/health` git-SHA check),
`android/ios/windows.yml` (tag-triggered releases).

**Releases: use ONE plain `v*` tag** (e.g. `v1.9.0`) so all three platform
workflows attach artifacts to a single GitHub release — the website's
`releases/latest/download/*` links depend on every asset living in one
release. Platform-suffixed tags (`v*-android` etc.) exist for single-platform
respins only and require manual asset consolidation afterwards.

Secrets plumbing (GitHub Actions): `ENV_FILE` is the **raw** `.env` text
(BOM-free, LF). When setting secrets from Windows, write the value to a
no-trailing-newline temp file and `gh secret set NAME < file` from bash —
PowerShell pipes append `\r` and corrupt them.

## 5. Verse reference formatting (UX standard)

A reader may use Hafs or Warsh. Take text, numbers and pages from `MushafText`, and change the riwaya
only with `switchRewaya` or `applyRewaya`, so the reciter follows. `scripts/ci/check-reader-text.mjs`
refuses Hafs-only lookups.

Never display raw verse references (`12:87`) to users. Always use
`VerseRefFormatter.format(...)` from
`lib/utils/verse_ref_formatter.dart`, passing the current locale
(`AppLocalizations.of(context)!.localeName`):

- `VerseRefFormat.full` — `Surah Yusuf, Verse 87` / `سورة يوسف، الآية ٨٧`
  (share sheets, titles, long descriptions)
- `VerseRefFormat.standard` — `Yusuf · Verse 87` / `يوسف · الآية ٨٧`
  (cards, list subtitles, snackbars)
- `VerseRefFormat.compact` — `Yusuf · 87` / `يوسف · ٨٧`
  (badges, overlays, player labels)

## 6. Environment configuration

Core auth, APIs, and services configure via `.env` at the repo root
(gitignored). **Every** compile/run/test must pass
`--dart-define-from-file=.env`:

```bash
flutter run --dart-define-from-file=.env
flutter build apk --dart-define-from-file=.env
flutter test --dart-define-from-file=.env
```

Missing the flag breaks authentication, cloud sync, and content loading.
Secrets policy: QF preprod credentials are deleted (do not reintroduce);
the QF content secret's compiled-in fallback exists only for signed-out
reading (see `docs/decisions/2026-06-12-content-token-fallback.md`); the
desktop Google OAuth client is installed-app type (id is a plain constant
by design).

## 7. Versioning practice

The current product era is **v1.9.x**. Version numbers are semantic for users, not just CI counters:

- **v1.9.0** is the stable feature baseline (post-cloud-first migration).
- **Patch/fix releases** on the 1.9.0 baseline only bump the Flutter **build number** in `pubspec.yaml` (e.g. `version: 1.9.0+25` → `1.9.0+26`). Do not advance `1.9.0` to `1.9.1` for bug fixes or build-pipeline corrections.
- **1.9.1, 1.9.2, …** are reserved for meaningful feature releases on the path toward 2.0.
- **v2.0** is reserved for the major design/UX overhaul (admin panel, analytics dashboards, possible native Compose/Swift clients on this same backend). It is not a routine version bump.

When cutting a single-platform respin, prefer a tag like `v1.9.0.1-windows` (or `v1.9.0+N-windows`) rather than advancing the user-facing version for a build-only fix.

## 8. Agents, routing and CI

- `CLAUDE.md` and `GEMINI.md` import this file. Change rules here, not there.
- Delegated work follows the Alphafoundr routing pool
  (`alphafoundr-skills/docs/model-task-pool.md`). `.claude/agents`,
  `.claude/routing` and `.claude/settings.json` are the library's routing kit;
  check it with `node <alphafoundr-skills>/scripts/install-routing-kit.mjs . --check`.
- Project skills are the `jawhar` row of `alphafoundr-skills/scoped-skills.txt`.
  Edit a skill in the library, never in this repo.
- CI runs on Boat runners in the `alphafoundr` org from the `ci-jawhar`
  snapshot (`alphafoundr-skills/docs/ci-runners.md`). Two workflows keep
  GitHub-hosted runners because Boat has no such machines: `ios.yml` (macOS,
  for Xcode and fastlane) and `windows.yml` (Windows, for the MSVC build and
  Inno Setup). Each carries a `# runner-exception:` comment.
- Before a merge, the Control Plane runs `node ~/alphafoundr-skills/scripts/direct-ci.mjs quality.yml` on the pushed commit, and GitHub skips its copy of the same files.
- The cloud agents machine is shared and has no Flutter SDK. Do not install
  one there. Analysis, tests and builds run on CI.
- The progress ledger is `docs/ledger.md`. Add a line when you finish work.

