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
| Toolchain | App on Dart `^3.11` and Flutter stable (unpinned in CI); server on Dart `^3.9`; site on Next 16.2.6 and React 19.2.4. The outdated-package report comes from the Boat CI lane's first run. | repo |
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

Agents cannot delete remote branches (the command guard blocks it by design). Khalid deletes these.

| Branch | Merged into `main` | Note |
|---|---|---|
| `feat/windows-installer` | 2026-06-28 | Projects Pilot sent Khalid the command on 2026-12-10 |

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

