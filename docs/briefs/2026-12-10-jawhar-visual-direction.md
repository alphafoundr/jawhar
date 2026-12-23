# Jawhar visual direction: design brief

Status: DRAFT · Owner: Khalid (decisions), Jawhar Control Plane (brief) · Date: 2026-12-10

> 2026-12-22, Khalid: the look is now black, white and grey with four own colours, and HealsFit's
> gradient button in black. `docs/design/directions/2026-12-22-black-and-four/README.md` wins over the
> "warm like paper" character, fork 1 and the "avoid" list below wherever they disagree. The journey,
> states, content and accessibility rules here still hold.

This brief decides what the new identity must do. It invents no values: palette, type scale and
components are decided in Figma by the design module, from at most two directions explored against
this brief. The audit behind it is `docs/design/2026-12-10-current-app-audit.md`.

## 1. Goal

- User goal: open the app and see the Quran and today's portion, not an interface. Finish the day's
  memorisation and leave knowing it counted.
- Business goal: an identity that is clearly Jawhar's own and reads as a Quran companion at a glance
  in a store listing, unlike the current black-and-white developer-dashboard look copied from Vercel.
- Success looks like: a person shown the store screenshots without the name can say it is a Quran
  memorisation app; every text pair passes WCAG AA in light and dark; one Figma library is the source
  of every colour, type style and component in the app and the site.

## 2. Who and when

A self-directed memoriser, most often 18 to 35, who memorises alone or with a teacher they see
weekly. They open the app once or twice a day, often after Fajr or at night, on a phone held in one
hand, sometimes on a tablet propped on a stand, rarely on a Windows laptop. They read Arabic script
well; their interface language is English or Arabic. Many recite in Hafs; a meaningful share in North
and West Africa recite in Warsh.

## 3. Journey covered by the identity

| # | Step | Where | Entry | Exit |
|---|---|---|---|---|
| 1 | Discover | Store listing, website | Search, a friend's link | Install |
| 2 | First open | Splash, onboarding | Install | Today or the mushaf |
| 3 | Today | Today screen | App open, a reminder notification | Session or mushaf |
| 4 | Session | Session screen: understand, memorise, recite, rate | Today | Today, with the day marked done |
| 5 | Read and listen | Mushaf with the audio player | Today, the index, a bookmark | Anywhere |
| 6 | Look back | Progress | Today, the profile | Today |
| 7 | Night and focus | Dark theme, session focus mode | System setting, session start | Same screen |

Notifications and the home-screen icon are part of the identity and are covered.

## 4. State matrix

The identity must define how each state looks; each screen's own brief in the relaunch modules fills
its rows. These rows are the identity-level answers every screen inherits.

| State | What the user sees | What they can still do | How they recover | Component |
|---|---|---|---|---|
| default | The page or today's portion first, controls quiet | Everything | n/a | Screen templates from the new library |
| loading | Text skeletons in the page's own layout, never a spinner over the mushaf | Read cached pages | Automatic | Skeleton component (new) |
| empty | One sentence and one action, in the screen's voice | Start the action | Take it | Empty-state component (new) |
| no results | Says what was searched and offers the nearest match | Edit the search | Edit | Search field states |
| partial data | Cached content shown with a quiet "offline" mark | Keep working; the offline core loop never blocks | Sync later | Status mark (new) |
| validation error | Inline under the field, never a toast | Correct it | Correct | Field states |
| network / service error | Sync-only messages; the loop keeps working | Everything offline | Retry automatically | Banner (new) |
| permission / signed out | Everything works signed out; sign-in is offered only for sync | Everything local | Sign in | Account row |
| long content | Tafsir and long surah names wrap; nothing truncates Quran text | Scroll | n/a | Type styles |
| mobile | Primary layout, one hand, thumb-reach primary action | Everything | n/a | Layout grid |
| keyboard | Windows and tablet with keyboard: visible focus ring, arrow keys turn pages | Everything | n/a | Focus token |
| success | Session done: a calm confirmation with what changed | Close, or review | n/a | Completion component (new) |
| recovery after failure | A failed sync shows once and clears itself after success | Everything | Automatic | Banner |

## 5. Forks

| Fork | Options | Recommended | Why | Class | Status |
|---|---|---|---|---|---|
| Overall character | A: keep black and white, fix it · B: a new identity with colour and texture | B | The audit's P1 finding G1: the current look reads as a developer tool | DEFAULT | DEFAULT (Control Plane, 2026-12-10), confirmed in the grilling round |
| Number of directions | 1 · 2 · 3+ | 2 | Three or more raises genericness | DEFAULT | DEFAULT (Control Plane, 2026-12-10) |
| Logo | Keep the diamond · evolve it · replace it | Evolve it | The diamond carries the name (jawhar, jewel) and is already on the stores | DEFAULT | Open in the grilling round |
| Arabic-first or English-first layout | Equal · Arabic-first | Equal, mirrored correctly | The app ships both locales | DEFAULT | DEFAULT (Control Plane, 2026-12-10) |
| Quran script fonts | Keep KFGQPC Hafs and the Warsh font · change | Keep | They render correctly today and match printed mushafs | DEFAULT | DEFAULT (Control Plane, 2026-12-10) |

No fork here collects data, moves money or changes access.

## 6. Content

| Item | Source | Placeholder if unsourced |
|---|---|---|
| Quran text | The bundled Hafs and Warsh text the app ships | none: always real text |
| Surah names, page and juz numbers | App data | none |
| Tafsir and translation excerpts | The sources the app cites (for example Al-Mukhtasar fi Tafsir) | none |
| Reciter names and photos | The app's reciter list; photos only where the app already shows them | `[Reciter]` |
| User names, streaks, progress numbers in mock-ups | Invented demo profile, labelled as a demo | `[Name]` |
| Quotes, reviews, download counts | None exist | Never shown |

## 7. Character and references

- Character: quiet and reverent, not religious decoration. Warm like paper and ink, not cold like a
  dashboard. Precise like a well-set mushaf, not gamified. The Quran text is the brightest thing on
  every screen; the interface steps back.
- Avoid: green-and-gold mosque clichés, arabesque wallpaper, crescent icons, confetti, streak flames,
  XP, cartoon mascots, gradients on Quran text, the current shadow-bordered black cards and pill
  badges, any Vercel colour.
- References, each for one quality, none as a template:
  - A printed Madinah mushaf: the page margin and the frame around the text; how little sits on the page.
  - A well-made e-reader in night mode: low-glare dark, warm text, no pure black.
  - A jeweller's loupe and a cut stone: one facet of light used once, for the moment that matters
    (a finished session), never as wallpaper.

## 8. Constraints

Flutter on Android, iOS, Windows, and web for the site only. WCAG 2.2 AA in both themes, computed.
Arabic and English with correct right-to-left mirroring. The mushaf renders offline. Fonts must be
licensed for app embedding. App Store rule 2.3.10: no other platform named in store art. The repo is
public: nothing private in the Figma file names or the brief.

## 9. Out of scope

The navigation and feature cuts (decided in the relaunch design), the session's flow logic, the
website's copy, native rewrites.

## 10. Prerequisites

A Figma file for Jawhar in the Alphafoundr team. Two Fable explorations against this brief, each
producing: palette with light and dark values and computed contrast, a type pairing for UI with the
Quran fonts, the logo evolution, and three key screens (Today, Session, Mushaf) at phone size.

## 11. Acceptance criteria

- [ ] Two directions explored; Khalid picks one or a mix
- [ ] Every text pair at 4.5:1 or more, large text and controls at 3:1 or more, in both themes
- [ ] One UI font family plus the Quran fonts
- [ ] Figma library with variables for colour (light and dark), type, spacing, radius, and the core
      components; `DESIGN.md` rewritten from it
- [ ] Store screenshots regenerated from the new screens
- [ ] Reviewed by `design-critique` with an independent reviewer
