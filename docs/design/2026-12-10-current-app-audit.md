# Current app: design system scorecard and critique

Date: 2026-12-10. App version 1.9.0 (25 on Play, 28 on TestFlight). Reviewed by: independent
reviewer (the Jawhar Control Plane, which did not build these screens). The app was not run: the
cloud agents machine has no Flutter SDK. The critique reads the six store screenshots in
`store_assets/` and the code in `lib/`. Every count below was taken from `lib/` at commit 6167f34.

## Part 1. Design system scorecard

| Layer | Result | Evidence |
|---|---|---|
| Hard gates | UNVERIFIED | Last green Quality Gates run on `main` was 2026-07-17. The Boat CI lane re-runs it. |
| Primitives, colour | 29% | 206 token references against 190 raw `Color(0x…)` literals outside `lib/theme/` and 306 `Colors.*` uses |
| Primitives, type | 42% | 524 typography references against 711 raw `fontSize:` values. Font families in use: Geist (26), Inter (14), GeistMono (2), JetBrains Mono (1), plus the Uthmanic Hafs font |
| Primitives, radius | 36% | 159 radius tokens against 279 raw `BorderRadius.circular(n)` |
| Icons | 92% | 579 Lucide uses against 49 Material `Icons.*` |
| Semantics | Low | 46 inline `isDark ?` branches pick colours in widgets instead of through a semantic token |
| Theme parity | Partial | Light and dark tokens exist for the base scale. Pillar accents have both modes. No parity check runs. |
| Accessibility | FAIL | Computed below |
| Figma parity | 0 | No Figma design system matches the app. Corrected 2026-12-22: six old files exist (`JAWHAR` and `QURAN APP` folders), with drafts and a generic Geist kit |
| Figma coverage | 0% | Same |
| Documentation | FAIL | `DESIGN.md` is a copy of Vercel's public design description, with pillar colours added. It describes Vercel's website, not Jawhar. |

Contrast, computed (WCAG 2.x, AA needs 4.5:1 for body text):

| Pair | Ratio | Result |
|---|---|---|
| Muted text `#999999` on page `#FAFAFA` (light) | 2.73 | Fail |
| Muted text `#666666` on page `#000000` (dark) | 3.66 | Fail |
| Muted text `#666666` on surface `#0A0A0A` (dark) | 3.45 | Fail |
| Memorize accent `#FF5B4F` on its tint `#FFF5F5` | 2.86 | Fail |
| Warning amber `#F5A623` on white | 2.03 | Fail |
| Secondary text `#666666` on page `#FAFAFA` | 5.50 | Pass |

The muted token has 261 call sites in `lib/`.

Lowest broken layer: Figma parity and coverage, with documentation. Route: a Jawhar design system
built in Figma first (`figma-system-builder`, `design-tokens`), then a value-preserving sweep of the
app onto it (`value-preserving-migration`).

## Part 2. Critique

Framing

1. Goal: a memoriser opens the app, sees what today asks of them, does it, and leaves knowing it
   counted. A reader opens the mushaf where they stopped.
2. Scope: Home with today's plan, the mushaf with audio, Practice, Understand, the tafsir sheet.
   Out of scope: onboarding, profile, session screen (no screenshot; read in code only).
3. Reference: `DESIGN.md` (Vercel copy), `docs/brand-strategy.md`, `AGENTS.md` section 5.
4. The task, walked: from Home, "Start Session" and "Resume" are two black buttons of equal weight
   on one screen. A memoriser who also reads hesitates over which one is the day's job.

Verdict: Rework. The app works and the reading surface is good. The identity, the hierarchy and
the accessibility need a new system, not fixes.

- Pass 1, accessibility: 3 findings (A1 to A3)
- Pass 2, hierarchy: 3 findings (H1 to H3)
- Pass 3, content: 4 findings (C1 to C4)
- Pass 4, states: 2 findings (S1, S2)
- Pass 5, system conformance: 2 findings (D1, D2)
- Pass 6, generic tells: 3 findings (G1 to G3)

| ID | Pass | Sev | Where | What | Evidence | Fix |
|---|---|---|---|---|---|---|
| A1 | 1 | P0 | Every screen, muted text | Muted text fails AA in both modes | 2.73:1 light, 3.66:1 dark; 261 call sites | New neutral scale in the new system; sweep |
| A2 | 1 | P1 | Memorize accent, warning | Accent and warning text fail | 2.86:1 and 2.03:1 | New accent chosen with contrast computed |
| A3 | 1 | P1 | Mushaf page strip | Page numbers in the strip are muted grey on grey, below 3:1 | Screenshot 2, pages 232 to 240 | New system |
| H1 | 2 | P1 | Home | Two primary buttons ("Start Session", "Resume") compete | Screenshot 1 | One primary action: today's session; reading becomes a quieter row |
| H2 | 2 | P1 | Home and Practice | Flashcards appear as a carousel on Home and as a grid on Practice; "32 due" competes with the plan | Screenshots 1 and 3 | Reviews belong inside today's plan |
| H3 | 2 | P2 | Practice | A disabled-looking "Mutashabihat" card sits beside a second "Mutashabihat (Similar Verses)" row | Screenshot 3 | One entry |
| C1 | 3 | P1 | Home plan card | Units are in the wrong order and plural is wrong | "min 36", "~min 60", "Pages 582" | Fix the string templates in `l10n` |
| C2 | 3 | P1 | Tafsir sheet | Raw verse reference shown, against `AGENTS.md` section 5 | "Tafsir — 79:1" | `VerseRefFormatter` |
| C3 | 3 | P2 | Mushaf header | English surah name "Joseph" under an Arabic page, while Home says "As-Saffat" | Screenshot 2 | One naming rule per locale |
| C4 | 3 | P2 | Store listing | Screenshots are 600 by 1298 captures framed in a drawn phone, upscaled | `store_assets/` | Regenerate at store sizes from the new design |
| S1 | 4 | P1 | Audio pill | The pill says "Select a verse" while play is enabled; the result of pressing play is unclear | Screenshot 2 | Play starts from the page's first verse |
| S2 | 4 | P2 | Understand "Today's Study Context" | No state for a user without a plan was found in the screenshots | Screenshot 6 | Brief it in the new design |
| D1 | 5 | P1 | `DESIGN.md` | The design document is another company's site description | File header cites `nexu-io/open-design/.../vercel/DESIGN.md` | Write Jawhar's own `DESIGN.md` from the new Figma system |
| D2 | 5 | P2 | Type | Four UI font families and a serif subtitle on Practice cards | Inter 14 uses, JetBrains Mono 1; screenshot 3 | One UI family plus the Quran fonts |
| G1 | 6 | P1 | Whole app | The look is a developer dashboard: black-and-white Geist cards, pill badges, shadow borders. Nothing in it says Quran, memorisation or jewel apart from the logo | All screenshots | New identity (brief in `docs/briefs/2026-12-10-jawhar-visual-direction.md`) |
| G2 | 6 | P2 | Home, Understand, Practice | Every tab is the same skeleton: big title, subtitle, dark hero card, card grid or carousel | Screenshots 1, 3, 6 | Each screen shaped by its task |
| G3 | 6 | P2 | Pillar colours | Blue, pink and red were Vercel's "Develop, Preview, Ship" colours | `DESIGN.md`, `semantic_colors.dart` | Dropped with the new system |

What was fixed: nothing. Every finding changes the system or a screen the relaunch redesigns, so
each one is a proposal carried into the relaunch modules.

Owner decisions needed: the new identity itself (palette, type, motif), through the visual
direction brief and the relaunch design.

What works and is kept: the mushaf page rendering with the Uthmanic font and verse markers, the
plan model (sabaq, sabqi, manzil), the tafsir sheet's brief, detailed and occasion tabs, Lucide
icons, the bottom page strip as an idea.
