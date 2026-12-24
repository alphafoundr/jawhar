# First open: three directions

Drawn on 2026-12-24 for Khalid to choose from. Nothing here is approved, so do not build from it yet.
Figma: [Explorations, page "Onboarding · round 4"](https://www.figma.com/design/WY6m4wGO0C0Ho3brWoOYj2?node-id=53-8140).

- A asks one question per screen: language, reading, plan, sign in. Every screen has a choice already
  made, so four taps reach Today. This is the recommended one. It follows the order of
  `lib/services/first_open_flow.dart`.
- B puts language, reading and time each day on one page. It takes one tap. It leaves out where to
  start, known juz and days, so those move to settings.
- C asks for language and reading, then opens the first session. The plan and the sign-in come after
  that session. The code's step order would have to change.

All three show "I already have an account" on the first screen, for a person with a new phone.

## Structure references on Mobbin

- [Duolingo, onboarding](https://mobbin.com/flows/b0b4f93f-5637-46ec-9d77-49ecda6b991d): one question per screen, account last.
- [Matter](https://mobbin.com/screens/4c5156d6-25d3-4e6e-9484-323be438829a): choice rows with a title and a detail.
- [Bluesky](https://mobbin.com/screens/9b7444cf-8bc7-4615-bb0e-b080dbbf92ae): back button beside a segmented progress bar.

## Proposed library parts

`Choice row`, `First open bar`, `Juz choice`, `mark/apple` and `mark/google`. They sit in "Proposed components" on the
same page and move to the library with the chosen direction.

## The plan step

It also asks which juz the person already knows, as the relaunch plan requires for M6. In B this moves to
settings. In C it comes after the first session.

## Screens

- [a1-language-light-en](images/a1-language-light-en.png), Figma `54:8198`
- [a2-reading-light-en](images/a2-reading-light-en.png), Figma `54:8271`
- [a3-plan-light-en](images/a3-plan-light-en.png), Figma `54:8323`
- [a4-sign-in-light-en](images/a4-sign-in-light-en.png), Figma `54:8401`
- [a1-language-dark-en](images/a1-language-dark-en.png), Figma `54:8459`
- [a2-reading-dark-en](images/a2-reading-dark-en.png), Figma `54:8528`
- [a3-plan-dark-en](images/a3-plan-dark-en.png), Figma `54:8580`
- [a4-sign-in-dark-en](images/a4-sign-in-dark-en.png), Figma `54:8658`
- [a1-language-light-ar](images/a1-language-light-ar.png), Figma `54:8714`
- [a2-reading-light-ar](images/a2-reading-light-ar.png), Figma `54:8787`
- [a3-plan-light-ar](images/a3-plan-light-ar.png), Figma `54:8839`
- [a4-sign-in-light-ar](images/a4-sign-in-light-ar.png), Figma `54:8917`
- [b-one-page-light-en](images/b-one-page-light-en.png), Figma `54:8976`
- [b-one-page-dark-en](images/b-one-page-dark-en.png), Figma `54:9041`
- [b-one-page-light-ar](images/b-one-page-light-ar.png), Figma `54:9106`
- [c1-two-choices-light-en](images/c1-two-choices-light-en.png), Figma `54:9172`
- [c2-after-first-session-light-en](images/c2-after-first-session-light-en.png), Figma `54:9239`
- [a3a-starting-place-light-en](images/a3a-starting-place-light-en.png), Figma `55:8992`
- [a3b-days-light-en](images/a3b-days-light-en.png), Figma `55:9101`
- [a3c-juz-you-know-light-en](images/a3c-juz-you-know-light-en.png), Figma `56:9419`
- [a4a-sign-in-did-not-finish-light-en](images/a4a-sign-in-did-not-finish-light-en.png), Figma `55:9193`
- [a4b-returning-person-light-en](images/a4b-returning-person-light-en.png), Figma `55:9238`
- [a3a-starting-place-dark-en](images/a3a-starting-place-dark-en.png), Figma `55:9282`
- [a3b-days-dark-en](images/a3b-days-dark-en.png), Figma `55:9389`
- [a3c-juz-you-know-dark-en](images/a3c-juz-you-know-dark-en.png), Figma `56:9559`
- [a4a-sign-in-did-not-finish-dark-en](images/a4a-sign-in-did-not-finish-dark-en.png), Figma `55:9479`
- [a4b-returning-person-dark-en](images/a4b-returning-person-dark-en.png), Figma `55:9521`
- [a3a-starting-place-light-ar](images/a3a-starting-place-light-ar.png), Figma `55:9564`
- [a3b-days-light-ar](images/a3b-days-light-ar.png), Figma `55:9673`
- [a3c-juz-you-know-light-ar](images/a3c-juz-you-know-light-ar.png), Figma `56:9697`
- [a4a-sign-in-did-not-finish-light-ar](images/a4a-sign-in-did-not-finish-light-ar.png), Figma `55:9765`
- [a4b-returning-person-light-ar](images/a4b-returning-person-light-ar.png), Figma `55:9810`
