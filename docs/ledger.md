# Jawhar ledger

The Control Plane keeps this file. Newest entry first under each heading. Private identifiers
(accounts, billing, credentials) stay out of it.

## State census, 2026-12-10

Read live on 2026-12-10 from the cloud agents machine.

| Area | State | How it was read |
|---|---|---|
| Google Play | 1.9.0 (25), "cloud-first architecture", is completed on production, beta, alpha and internal. | Play Developer API, track list (draft edit discarded) |
| App Store | Version 1.9.0 is `REJECTED`. Review submission from 2026-08-15 is `UNRESOLVED_ISSUES`. | App Store Connect API |
| App Store review history | 2026-08-20: Guideline 2.3.10, the description named Android. The text was fixed and a reply sent. 2026-08-28: the reviewer's iPad showed Apple's "Sign Up Not Completed" alert on Sign in with Apple. The entitlement is in the signed binary. The app has never been tested on a real iPhone or iPad, and no reply was sent. | Laptop thread record |
| TestFlight | Builds 27 and 28 are `expired`. The public TestFlight link on the site has no build to install. | App Store Connect API |
| Windows | `v1.9.0.2-windows` (2026-06-28) is the latest GitHub release, with the Inno Setup installer. | `gh release list` |
| Site | jawhar.alphafoundr.com answers 200 on `/`, `/privacy` and `/download`. It deploys to Vercel from `website/` on every push to `main`. | curl |
| jawhar-api | `/health` is ok, gitSha 81f77bc (2026-06-12), model gemini-3.5-flash, minSupportedBuild 1, dataset epoch e1. No server or hifz_core commit since, so production runs main's server code. | curl `/health` |
| Firestore and Cloud Run console | Not read. The machine's gcloud account has no role on the Firebase project. | `gcloud run services list` denied |
| Soak week and Phase 8 | The runbook is still `GATED`: gate 1 (soak clean) and gate 2 (whole fleet on facts plus forced update) are not signed off. Only step 6, Firebase Hosting disabled, is done. The soak window opened in June and has had no recorded check since. | `docs/PHASE8_LOCKDOWN_RUNBOOK.md` |
| Legacy functions | Frozen. `functions/package.json` pins Node 22 and firebase-functions 5.1.1. Whether the deployed functions still run on Node 20, which Google decommissioned on 2026-10-30, is not verified. | repo |
| Toolchain | CI pins Flutter 3.44.6 (July's last green stable; 3.50.x fails resolution). `flutter pub outdated` on 2026-12-10: Firebase two majors behind (firebase_core 3.15 to 5.2, firebase_auth 5.7 to 7.1, cloud_firestore 5.6 to 7.2, app_check 0.3 to 0.5), google_sign_in 6.3 to 7.2 (new API), sign_in_with_apple 7.0 to 8.2, sentry 9.16 to 10.7, flutter_local_notifications 21 to 23, flutter_secure_storage 9 to 11, share_plus 12 to 13, package_info_plus 9 to 10, analyzer pinned at 10.0.1 (14.7 current). Server: firebase_admin_sdk 0.5.3 to 0.6.0. Site on Next 16.2.6 and React 19.2.4. Upgrades belong to module M1. | Quality Gates run 48465653925 log |
| CI | Quality Gates on `main` fails today (run 48455892744): unpinned stable Flutter is now 3.50.2, whose `flutter_test` needs analyzer 13 or later while the app pins analyzer ^10.0.1. Last green run on `main` was 2026-07-17. All workflows still use GitHub-hosted runners. The Boat CI lane pins Flutter. | `gh run list`, run logs |

## GitHub census, 2026-12-10

| Item | State | Decision |
|---|---|---|
| `main` | 9c6a43b, 2026-07-18, clean | The one product branch |
| `feat/windows-installer` | Fully merged into `main` on 2026-06-28; no commits ahead | Delete. The command guard blocks branch deletion by agents, so it waits on Khalid or on GitHub's delete-on-merge setting (turned on 2026-12-10 for future pull requests) |
| `claude/jawhar-cloud-setup-98ne5b` | 7 commits ahead: integration tests, golden tests, Android CI artifact change, a session hook for Claude Code on the web | Tests and the CI change go to `main` through the Boat CI lane. The session hook is left out. The branch tip is kept as tag `archive/claude-jawhar-cloud-setup` before the branch is deleted |
| Open pull requests | None | |
| Releases | Latest `v1.9.0.2-windows`; drafts `v1.9.0.1-windows` and a duplicate `v1.8.0` | Drafts are invisible to users; kept |
| Tags | `v1.1.0` to `v1.9.0.2-windows`; no `v1.9.0` tag (it is the runbook's last step) | Kept |

## Merged branches waiting for deletion

As of 2026-12-10 the remote holds `main` and the two branches below. `feat/windows-installer` is deleted, and the two pull request branches went with GitHub's delete-on-merge setting.

Agents cannot delete remote branches (the command guard blocks it by design). Khalid deletes these.

| Branch | Merged into `main` | Note |
|---|---|---|
| `design/identity-directions` | 2026-12-10 (merged by hand, 4da770b) | Delete |
| `claude/jawhar-cloud-setup-98ne5b` | Content taken into PR #2; tip kept as tag `archive/claude-jawhar-cloud-setup` | Delete |

## Work log

- 2026-12-10. Control Plane started. Census above. Routing kit installed, `CLAUDE.md` and
  `GEMINI.md` added, `AGENTS.md` section 2 brought to today's state and section 8 added.
  Two lanes running: Boat CI with the Flutter snapshot (`ci/boat-runners`) and the rename
  from `quran_app` to `jawhar` (`chore/rename-to-jawhar`).
- 2026-12-10. Rename lane finished: PR #1 (`chore/rename-to-jawhar`, 1257014) rewrites 897
  package imports in 161 Dart files and renames the Windows and Linux binaries; six kept names are
  listed in the PR. Its CI stops at the same Flutter resolution failure as `main`; it is rebased and
  re-run once the Boat CI lane merges. Website old-org links (README, download page, content check)
  wait for Stage C because a push under `website/` deploys the live site.
- 2026-12-10. Stage B documents: audit `docs/design/2026-12-10-current-app-audit.md`, visual brief
  `docs/briefs/2026-12-10-jawhar-visual-direction.md`, relaunch design
  `docs/superpowers/specs/2026-12-10-jawhar-relaunch-design.md`. Fable is exploring two identity
  directions on `design/identity-directions`. Grilling round sent to Khalid.

- 2026-12-10. Projects Pilot added the `jawhar` row to the skills library (library PR 96,
  `4a11afd`); its 20 skills are committed under `.agents/skills` with `.claude/skills` linked to it.
  The app's `.env` is in the agent vault as `jawhar-env`. The runner exception for `ios.yml` and
  `windows.yml` is Khalid's to grant; it is in the Control Plane's round to him.
- 2026-12-10. Identity directions merged to `main` (4da770b): Paper Margin and Cut Stone, five
  screens each, 38 text pairs per direction all at 4.5:1 or more, logos as SVG, OFL fonts. Route
  fable-medium-trial on claudeAgent, about 60 minutes, accepted with no repair round (score 18/20:
  right-to-left mirroring and dark Today and Session screens not drawn). The mock-ups label their
  translation as Abdel Haleem's, which is under copyright: the app's real translation source and its
  licence are checked in module 4 before any store art uses it.
- 2026-12-10. Boat CI merged (PR #2, 0d9c3cb): snapshot `ci-jawhar` with Flutter 3.44.6, Node 22,
  JDK 21, Android SDK and the Firestore emulator; Quality Gates (`verify` on `boat`, `hifz-core` on
  `boat-small`) green in run 48465653925; Android release build green in run 48463549787; deploy
  workflows moved but not run; `ios.yml` and `windows.yml` keep GitHub runners under a
  `# runner-exception:` comment pending Khalid's answer. Gradle heap set to 3 GB on CI after an
  out-of-memory kill at 8 GB. Tests and goldens from the cloud-setup branch came in with it.
  Route opus-medium on claudeAccount2, about 95 minutes, accepted with no repair round.
- 2026-12-10. Main merged into PR #1 (2b1d7b9), with the two merged test files renamed to
  `package:jawhar`; its Quality Gates run on Boat decides the merge.
- 2026-12-10. Rename merged (PR #1, 498c4f2) after a green Boat run on 2b1d7b9. No `package:quran_app` left. Stage A done: census, rename, library standard, Boat CI, GitHub census. Stage B documents on `main`; the grilling round is open.
- 2026-12-10. The laptop checkout is deleted; GitHub and the cloud agents machine hold everything. The Play upload key and `key.properties` are in the agent vault (`jawhar-android-upload-keystore`, `jawhar-android-key-properties`), the app's `.env` as `jawhar-env`. The 40 laptop Antigravity conversation titles were read: build and fix threads from May and June (onboarding mock-ups, tablet layout, memorisation mask, verse references, Play release prep). None changes the relaunch design or its questions.
- 2026-12-10. The skills library took the Boat script changes (library PR 99). Its checker accepts a macOS or Windows runner only with `# runner-exception: <reason> (Khalid, <date>)`. After Khalid answers question 13, write that form into `ios.yml` and `windows.yml` and re-vendor `scripts/ci/check-runner-sizes.mjs` from the library. Until then the current copy keeps CI green.
- 2026-12-12. Favicons redrawn from polygons by `tool/make_favicons.py`: no white tile, the diamond fills the frame, a thin light edge keeps it visible on dark backgrounds. `web/favicon.png` is 32 px (was 16). The site has a 16/32/48 `favicon.ico`, an `icon.svg` whose light edge shows only in dark mode, and a 180 px `apple-icon.png`. The live site jawhar.alphafoundr.com answers every page with Vercel's 402 `DEPLOYMENT_DISABLED` (Payment required), so the site icons go live only when hosting returns (M7).
- 2026-12-12. Site moved off Vercel, which answered every page with 402 `DEPLOYMENT_DISABLED` (Khalid's yes, 2026-12-12). The image `jawhar-site:ada5aa2` runs on apex-temp in `/opt/jawhar-site` (compose project `jawhar-site`, 127.0.0.1:3050, 512 MB cap). Cloudflare Tunnel `jawhar-site` (`f6da90f2-ca9e-4960-9a53-c9c288ab85c6`, remote-managed, systemd `jawhar-site-cloudflared`, token in `/etc/jawhar-site-cloudflared/token`) serves it. DNS record `61a0a104242ddc36bf33ef53fe183f5a` changed from CNAME `caf65458702fd1db.vercel-dns-017.com` (not proxied) to `f6da90f2-….cfargotunnel.com` (proxied). Through Cloudflare, `/`, `/download`, `/privacy`, the icons and `/api/proxy` answer 200, and the proxy still refuses private addresses (403). Deploy with `website/deploy/deploy.sh`. The live Windows app 1.9.0.2 calls `website-lilac-phi-50.vercel.app/api/proxy`, which is still 402. `lib/services/api_client.dart` now points at `jawhar.alphafoundr.com/api/proxy`, and the next Windows build carries the fix. `server/api` CORS still allows the old Vercel origin; that is a Stage C server change.
- 2026-12-22. Stage C started (Khalid). Plan in `docs/superpowers/plans/2026-12-22-jawhar-relaunch.md`: round 1 runs M2 in Figma and the no-screen work of M1, M3, M4, M5 and M6; round 2 builds screens after Khalid picks. The 20 project skills matched the library; `figma-system-builder` and `figma-generate-design` were added (library PR 207). Figma census: `Jawhar App` (May 2026: dashboard, navigation, landing page and research drafts over a Geist kit of 31 component sets, 137 variables), an empty FigJam-style `Untitled`, and four `Quran App` files from 2025 to May 2026. None is a Jawhar design system. The site answers 200 and its content proxy answers 200 for quranenc.com and mp3quran.net.
- 2026-12-22. M1 opened PR 15 (Windows 1.9.0+29, reviewed by the Control Plane, nothing run yet): an upgrade check from 1.9.0.2 runs before any release, the proxy address is now encoded (unencoded, it cut page translations to ten verses on Windows and web), and the release carries over `app-release.apk`, because the site's Android download link answers 404. Boat's shared daily limit was spent by 10:15 UTC and the guard counts GitHub-hosted runs too, so all CI waits for the checkpoint at 00:05 UTC on 2026-12-23.
- 2026-12-22. `ios.yml` disabled on GitHub (`gh workflow disable ios.yml`). M6 found that its lane (`ios/fastlane/Fastfile:62-65`) deletes every distribution certificate on the Apple team, and at least one of the four active ones signs other Alphafoundr apps. No iOS run started since. M6 rewrites the lane on `m6/sign-in-round-1` so it revokes nothing. Enable the workflow (`gh workflow enable ios.yml`) only once that lane is reviewed and merged to `main`.
- 2026-12-22. New working identity "Black and four" (Khalid), in `docs/design/directions/2026-12-22-black-and-four/`: neutral black, white and grey, four jewel colours, HealsFit's button in black. 94 contrast pairs computed, 0 failing. It replaces Paper Margin and Cut Stone. M2 builds it in Figma.
- 2026-12-22. M1 pushed round 1 as drafts, nothing run yet: PR 15 (Windows fix), PR 20 (Flutter 3.50.4 and plugins, stacked on 15), PR 19 (server packages), PR 16 (CORS), PR 17 (`docs/PHASE8_STATUS.md`). Nothing from PR 20 merges before the `v1.9.0.3-windows` tag. PR 20 raises the minimums to iOS 15 and macOS 11.
- 2026-12-22. M5 pushed round 1 as draft PR 22 (juz strength, usage counts switched off, privacy drafts), nothing compiled or run yet. The Control Plane read its uninstall and Android backup changes: they name only `usage_counts.json`. M5 also found that `_getManzilAssignment` in `plan_generator.dart` always returns the first 4 to 6 pages of a juz, so its other pages never come back for review. M3 fixes it in its own commit, because the merge deploys jawhar-api and changes current users' plans.
- 2026-12-22. M5 found that a signed-out app still sent the active profile's age and recent progress, a child's included, to the legacy functions, which refused the call. The Control Plane fixed it on `fix/no-ai-call-signed-out`: no account, no request, local plan. Not run yet. Once it merges, M5 shortens the "Children" paragraph of the privacy draft in PR 22.
- 2026-12-22. M3 pushed round 1 as drafts, nothing compiled or run yet: PR 23 (session engine, database version 9) and PR 25 (manzil coverage). Nothing in the app writes the manzil rotation, so the on-device plan has never assigned long-term review, and a `learning` page left unreviewed for 7 to 10 days also drops out. PR 25 now derives review from page progress instead. Merging either PR deploys jawhar-api.
- 2026-12-22. PR 18 merged: the iOS lane imports the team's shared certificate, reads one named profile and revokes nothing. It has not run. `ios.yml` stays disabled until the Control Plane starts the TestFlight build from an `integrate/` branch that holds this merge, because branches cut earlier still carry the old lane.
- 2026-12-22. M6 pushed round 1 as draft PR 26 (Apple sign-in, first open, account deletion), nothing compiled or run yet. The cause of Apple's "Sign Up Not Completed" is not proven. The best fit is Apple refusing the App ID on its side, and one try on a real iPhone with Apple's logging profile settles it (`docs/testing/apple-sign-in-iphone.md` in PR 26). The Control Plane sent PR 26 back: a first sign-in could replace local bookmarks, werd and reading position with the cloud copy.
- 2026-12-22. A draft PR without `[skip ci]` starts the `hifz-core` job of Quality Gates by itself (`verify`, with the app and server tests, is skipped on drafts). It passed on PRs 15, 16, 17 and 19. On PR 20 it stops at `flutter pub get`: the `ci-jawhar` snapshot has Dart 3.12.2 and the branch needs 3.13, so the snapshot must be rebuilt from that branch before its checks can run. On PR 25's first commit 152 tests passed and 1 outdated fixture failed; f733459 updates it.
- 2026-12-22. The first plan of the day can come from the AI path, whose review pages are not checked against what the person learned. M3 fixes it in a PR stacked on PR 25.
- 2026-12-22. M3: PR 25 at 6b231a0 (newest pages keep half of recent review, overdue pages the rest) and PR 27 at fe2267a, stacked on it (AI plans take review pages from progress). Both diffs read by the Control Plane, neither run. The f733459 run failed because of a rule about relearned pages, now fixed, not because of an old fixture. The order of the round 1 checks and merges is in the plan.
- 2026-12-22. M6 rewrote the sign-in merge in PR 26 (ba664ee, read by the Control Plane, not run): bookmarks and collections are joined, local werd and settings stay. Confirmed on `main`: the legacy sync has one cloud profile per account and one document per page, and it pushes whichever profile is active, so a second profile overwrites the first one's cloud copy. M6 adds the guard in a PR stacked on PR 26. Decided by recommendation: signing in with another account on a shared device never uploads the previous person's data.
- 2026-12-22. M4 round 1 (branch `m4/offline-mushaf`): audio of today's pages on the device, Al-Muyassar bundled for Arabic, the King Fahd Complex Warsh mushaf on every surface, play starts at the first verse of the page, counts with correct plurals, and `scripts/ci/check-reader-text.mjs` against raw verse references. Sources and terms: `docs/decisions/2026-12-22-offline-content-sources.md`. The English translation needs a choice by Khalid.
- 2026-12-22. M4 pushed round 1 as draft PR 29 (offline audio and meaning, Warsh parity, reader text check), no Dart compiled yet. Sources and terms are in `docs/decisions/2026-12-22-offline-content-sources.md` there. The bundled English translation (Abdel Haleem, Oxford University Press) has no permission on record. Decided by recommendation: replace it with the Rowwad translation from QuranEnc.com, in a PR stacked on PR 29. The old file stays in the git history.
- 2026-12-22. M6 pushed draft PR 30 (226a454, stacked on PR 26, read by the Control Plane, no test run): an account's cloud copy accepts only its own profile, and each further account on a device gets its own database file. The first file stays `hifz_data.db` and nothing is deleted. Design accepted. Sent back for three fixes before the merge: clear the previous person's open plan and session at the switch itself and not in the profile screen, stop the switch when setting preferences aside fails, and hold the queue of facts while the owner of the account's cloud copy is unknown.
- 2026-12-22. M4 pushed draft PR 31 (cbf8a7a, stacked on PR 29, now 538f1bc), read by the Control Plane, no Dart compiled or test run: the English translation is Rowwad 1.0.22 with its notes and credit, and the empty English "Brief" tab is hidden. The Control Plane compared the bundled file with QuranEnc again: 6236 verses, 2217 with notes, 0 different. The detailed English tafsir was credited to Ibn Kathir by mistake; it is Ma'arif al-Qur'an, confirmed in the Quran.com resource list. The sample verses in the 2026-12-10 design drafts keep Abdel Haleem's words with his name.
- 2026-12-22. M6 pushed the three fixes to PR 30 (5b8b8e7), read and accepted by the Control Plane, nothing compiled or run. The previous person's plan, session, cards and numbers leave memory in the step that switches the account, a save that already began ends in the file of the person who did the work, and the switch stops when setting preferences aside fails. A trial merge shows conflicts with PR 22 and PR 23; the plan says how to join them.
- 2026-12-22. M2 round 1 pushed as a draft PR: the Figma design system is published, with three layouts each for Today, the session, the mushaf and Progress, in `docs/design/explorations/2026-12-22/`. Binding checks find nothing. Waiting on Khalid's layout picks.
- 2026-12-22. PR 33 merged as the record of M2 round 1 (design system published in Figma, three layouts each for Today, Session, Mushaf and Progress). The Control Plane recommends A on all four and sent M2 six corrections to it: one black block on Today, a half-height verse sheet that keeps the selected verse visible, a 3:1 mark on that verse, due juz above the progress grid, two Arabic tabs with the full credit, and room for the home indicator. The final layouts wait for Khalid. Nothing is approved and `Jawhar · App` stays empty until then.
- 2026-12-22. M2 applied the six corrections to layout A and drew the missing states, pushed as a draft PR, in `docs/design/explorations/2026-12-22-layout-a-corrections/`. The selected verse is marked by a bar beside its lines, because a line under them crossed the marks of the Quran text. Binding, Quran text and contrast checks pass. The layout choice still waits for Khalid.
- 2026-12-22. PR 34 merged: layout A corrected on the six points, with the missing states, read by the Control Plane. The selected verse has a bar beside its lines, because a line under them crossed Quran marks. The new user's Today still has to show the starter plan (round 2). Khalid has not approved a layout yet.
- 2026-12-23. First checkpoint. Windows build of PR 15 (6380f3a) started from `integrate/2026-12-22-windows`: run 51204452972, evidence only, no release. PR 15 marked ready. PR 15, 16, 17, 19 and 24 are tested together on `integrate/2026-12-23-batch-a`: run 51204485685. M1, M3, M4, M5 and M6 were resumed with at most 7 Boat starts each. The guard refused nothing. No database change merges before the tag `v1.9.0.3-windows`.
- 2026-12-23. PR 24, 17 and 16 merged (4b3aac2) after green runs 51204485685 (app, 136 tests) and 51205201832 (server and `hifz_core`). The API deploy 51205694898 passed its tests and stopped at the Google login: "The given credential is rejected by the attribute condition", because the rule still names `khalidouhdane/jawhar`. Production still runs 81f77bc and `/health` is ok. Only an owner of the Google project can change the rule, so it is with Khalid. PR 25 and 27 merged after 155 core, 156 server and 13 app tests passed. PR 19 (server packages) waits until one deploy has worked. No app release goes out from `main` before the server runs the same `hifz_core`.
- 2026-12-23. Windows run 51204452972 failed in "Build Windows App": the compiler on GitHub's current image reports C4238 in the `firebase_auth` package and our build treats plugin warnings as errors. M1 switched off that one warning (2002d5c), and the build was started again on that commit. The upgrade check has not run yet. `main` at 22a77d4 is green (137 app tests, 155 core tests).
- 2026-12-23. Round 1 code is written and green in every module except PR 20. M3: PR 23 at a230ca6, 174 core, 156 server and 138 app tests, and 177, 157 and 142 together with PR 27 on 4b3aac2. M6: PR 26 at 47a7c0d and PR 30 at 9497dc5, full app suites 160 and 169. PR 23 waits for the tag `v1.9.0.3-windows`. PR 30 conflicts with it in four files, and the PR 23 description says how to join them. TestFlight run 51207299031 started from `integrate/2026-12-23-testflight` (83cf0f0). It holds PR 26 without the new `main`, so its `hifz_core` equals the one the live server runs. `ios.yml` is on for this run only and is switched off when it ends.
