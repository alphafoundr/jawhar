# Core screens: Today, session, Quran page, Progress

Khalid chose these layouts on 2026-12-24. Build from these 62 screens, not from Explorations. They are in
[`Jawhar · App`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h), page "Screens", and marked `approved` in
`platform/design/figma-manifest.json`. People, plans and numbers are demo data.

## What was chosen

- Today is a path of four steps. The black card is the step the person is on. It moves down as steps
  finish, and the Review step lists its kinds of cards.
- The session header shows the same four marks with all four names.
- A tapped verse opens a small sheet and the page behind stays bright. Pulled up, the sheet shows tabs
  and notes, and the page dims.
- Progress is the juz grid.
- The main button is black in light mode and white in dark mode. The round play button follows it, on
  the verse sheet and in the audio player.

## Library parts

`Path step`, `Session steps`, `Verse sheet` (heights Small, Half and Full), `Round action`,
`Rating bar`, `Review card`, `Session done`, `Audio player`, `Juz cell`, all in `Jawhar · Design system`.

## Decided while drawing

- Recite ends with one rating for all five verses, because Today says "then rate yourself".
- Done counts review cards, not pages, so it matches Today.
- The review question disappears once the answer is shown.
- A person with no older verses still gets a Review step: "Only your five new verses".

## Screens

| Screen | Figma | Image |
|---|---|---|
| Today · start · light · en | [`3:4457`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4457) | [image](images/today-start-light-en.png) |
| Today · start · dark · en | [`3:4472`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4472) | [image](images/today-start-dark-en.png) |
| Today · start · light · ar | [`3:4487`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4487) | [image](images/today-start-light-ar.png) |
| Today · step 2 · light · en | [`3:4502`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4502) | [image](images/today-step-2-light-en.png) |
| Today · step 2 · dark · en | [`3:4517`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4517) | [image](images/today-step-2-dark-en.png) |
| Today · step 2 · light · ar | [`3:4532`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4532) | [image](images/today-step-2-light-ar.png) |
| Today · device only profile · light · en | [`3:4547`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4547) | [image](images/today-device-only-profile-light-en.png) |
| Today · device only profile · light · ar | [`3:4563`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4563) | [image](images/today-device-only-profile-light-ar.png) |
| Today · done · light · en | [`3:4579`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4579) | [image](images/today-done-light-en.png) |
| Today · done · light · ar | [`3:4597`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4597) | [image](images/today-done-light-ar.png) |
| Today · new user · light · en | [`3:4615`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4615) | [image](images/today-new-user-light-en.png) |
| Today · new user · light · ar | [`3:4626`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4626) | [image](images/today-new-user-light-ar.png) |
| Today · nothing due · light · en | [`3:4637`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4637) | [image](images/today-nothing-due-light-en.png) |
| Today · nothing due · light · ar | [`3:4652`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4652) | [image](images/today-nothing-due-light-ar.png) |
| Session · 1 Understand · light · en | [`3:4670`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4670) | [image](images/session-1-understand-light-en.png) |
| Session · 1 Understand · dark · en | [`3:4687`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4687) | [image](images/session-1-understand-dark-en.png) |
| Session · 1 Understand · light · ar | [`3:4704`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4704) | [image](images/session-1-understand-light-ar.png) |
| Session · 1 Understand · notes open · light · en | [`3:4721`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4721) | [image](images/session-1-understand-notes-open-light-en.png) |
| Session · 2 Memorise · light · en | [`3:4740`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4740) | [image](images/session-2-memorise-light-en.png) |
| Session · 2 Memorise · dark · en | [`3:4761`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4761) | [image](images/session-2-memorise-dark-en.png) |
| Session · 2 Memorise · light · ar | [`3:4782`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4782) | [image](images/session-2-memorise-light-ar.png) |
| Session · 2 Memorise · text hidden · light · en | [`3:4803`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4803) | [image](images/session-2-memorise-text-hidden-light-en.png) |
| Session · 3 Recite · light · en | [`3:4824`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4824) | [image](images/session-3-recite-light-en.png) |
| Session · 3 Recite · dark · en | [`3:4836`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4836) | [image](images/session-3-recite-dark-en.png) |
| Session · 3 Recite · light · ar | [`3:4848`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4848) | [image](images/session-3-recite-light-ar.png) |
| Session · 3 Recite · text shown · light · en | [`3:4860`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4860) | [image](images/session-3-recite-text-shown-light-en.png) |
| Session · 3 Recite · rate yourself · light · en | [`14:7081`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=14-7081) | [image](images/session-3-recite-rate-yourself-light-en.png) |
| Session · 3 Recite · rate yourself · dark · en | [`14:7163`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=14-7163) | [image](images/session-3-recite-rate-yourself-dark-en.png) |
| Session · 3 Recite · rate yourself · light · ar | [`14:7244`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=14-7244) | [image](images/session-3-recite-rate-yourself-light-ar.png) |
| Session · 4 Review · light · en | [`3:4872`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4872) | [image](images/session-4-review-light-en.png) |
| Session · 4 Review · dark · en | [`3:4884`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4884) | [image](images/session-4-review-dark-en.png) |
| Session · 4 Review · light · ar | [`3:4896`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4896) | [image](images/session-4-review-light-ar.png) |
| Session · 4 Review · before answer · light · en | [`3:4908`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4908) | [image](images/session-4-review-before-answer-light-en.png) |
| Session · 4 Review · which surah · light · en | [`14:7321`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=14-7321) | [image](images/session-4-review-which-surah-light-en.png) |
| Session · 4 Review · which surah · light · ar | [`14:7414`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=14-7414) | [image](images/session-4-review-which-surah-light-ar.png) |
| Session · 4 Review · similar verses · light · en | [`14:7510`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=14-7510) | [image](images/session-4-review-similar-verses-light-en.png) |
| Session · 4 Review · similar verses · light · ar | [`14:7603`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=14-7603) | [image](images/session-4-review-similar-verses-light-ar.png) |
| Session · 4 Review · complete the verse · light · en | [`14:7697`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=14-7697) | [image](images/session-4-review-complete-the-verse-light-en.png) |
| Session · 4 Review · complete the verse · light · ar | [`14:7792`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=14-7792) | [image](images/session-4-review-complete-the-verse-light-ar.png) |
| Session · 4 Review · which surah · answered · light · en | [`14:7888`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=14-7888) | [image](images/session-4-review-which-surah-answered-light-en.png) |
| Session · 5 Done · light · en | [`3:4919`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4919) | [image](images/session-5-done-light-en.png) |
| Session · 5 Done · dark · en | [`3:4929`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4929) | [image](images/session-5-done-dark-en.png) |
| Session · 5 Done · light · ar | [`3:4939`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4939) | [image](images/session-5-done-light-ar.png) |
| Mushaf · Reading · light · en | [`3:4952`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4952) | [image](images/mushaf-reading-light-en.png) |
| Mushaf · Reading · dark · en | [`3:4961`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4961) | [image](images/mushaf-reading-dark-en.png) |
| Mushaf · Reading · light · ar | [`3:4970`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4970) | [image](images/mushaf-reading-light-ar.png) |
| Mushaf · Verse sheet · opens small · light · en | [`3:4979`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4979) | [image](images/mushaf-verse-sheet-opens-small-light-en.png) |
| Mushaf · Verse sheet · opens small · dark · en | [`3:4985`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4985) | [image](images/mushaf-verse-sheet-opens-small-dark-en.png) |
| Mushaf · Verse sheet · opens small · light · ar | [`3:4991`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4991) | [image](images/mushaf-verse-sheet-opens-small-light-ar.png) |
| Mushaf · Verse sheet · pulled up · light · en | [`3:4997`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-4997) | [image](images/mushaf-verse-sheet-pulled-up-light-en.png) |
| Mushaf · Verse sheet · pulled up · dark · en | [`3:5004`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-5004) | [image](images/mushaf-verse-sheet-pulled-up-dark-en.png) |
| Mushaf · Verse sheet · pulled up · light · ar | [`3:5011`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-5011) | [image](images/mushaf-verse-sheet-pulled-up-light-ar.png) |
| Mushaf · Verse sheet · full height · light · en | [`3:5018`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-5018) | [image](images/mushaf-verse-sheet-full-height-light-en.png) |
| Mushaf · Reading · audio loading · light · en | [`3:5027`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-5027) | [image](images/mushaf-reading-audio-loading-light-en.png) |
| Mushaf · Reading · audio loading · light · ar | [`3:5036`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-5036) | [image](images/mushaf-reading-audio-loading-light-ar.png) |
| Mushaf · Reading · offline without audio · light · en | [`3:5045`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-5045) | [image](images/mushaf-reading-offline-without-audio-light-en.png) |
| Mushaf · Reading · offline without audio · light · ar | [`3:5054`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-5054) | [image](images/mushaf-reading-offline-without-audio-light-ar.png) |
| Progress · Juz grid · light · en | [`3:5066`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-5066) | [image](images/progress-juz-grid-light-en.png) |
| Progress · Juz grid · dark · en | [`3:5120`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-5120) | [image](images/progress-juz-grid-dark-en.png) |
| Progress · Juz grid · light · ar | [`3:5174`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-5174) | [image](images/progress-juz-grid-light-ar.png) |
| Progress · nothing due · light · en | [`3:5228`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-5228) | [image](images/progress-nothing-due-light-en.png) |
| Progress · nothing due · light · ar | [`3:5280`](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h?node-id=3-5280) | [image](images/progress-nothing-due-light-ar.png) |
