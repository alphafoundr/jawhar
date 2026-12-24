# Mushaf index and settings

Drawn on 2026-12-24 as one recommended layout for each screen. Khalid has not approved them, so do not build from them yet.
Figma: [Explorations, page "Index and settings · round 5"](https://www.figma.com/design/WY6m4wGO0C0Ho3brWoOYj2?node-id=58-8140).

## Mushaf index

It replaces the look of `lib/screens/read_index_screen.dart`.

- One card holds "Continue reading" and the daily reading goal. "Resume" is the only main button.
- With nothing read and no goal, the card only offers to set the goal.
- The search field shows in the Surah tab only, because the code searches surahs only.
- In English a row ends with the surah's Arabic name. In Arabic the row shows Arabic names and digits only.
- States: surahs, juz, hizb, first visit, goal done, no result, loading.

## Settings

It replaces the look of `lib/screens/profile_screen.dart`. The three tabs stay: General, Memorisation, Account.

- Language, reading and appearance change on the page itself. Everything else is a row.
- Memorisation lists the profiles from the profile switcher, so switching and adding a profile stay
  reachable. The library's "Device only label" sits under each profile where `HifzProfileProvider.isDeviceOnly` is true.
- Deleting the account uses the app's current text and its "erase this device" switch. Sign out, reset
  progress and delete profile use the same sheet with their own current text. Those three are not drawn.
- States: general, memorisation, device only, no profile, signed in, signed out, sync failed, delete account.

## Words that changed

- "Day streak" is "Active days". The number counts active days, and the product has no streaks.
- "Accountability & Sharing" is "Sharing".
- The Arabic for the reading goal is "هدف القراءة اليومي". "الورد اليومي" is too close to "ورد اليوم" on Today.
- The three tabs are "General", "Memorisation" and "Account". They were "Settings", "Hifz" and "Account".
- The longer descriptions under rows are now a short value at the end of the row, or gone.

## What M2 would remove, still drawn

- The bookmarks number on the Memorisation tab. General shows the same number.
- The line "Made with love. A modern Quran companion."

## Problems found in the code

- "Memorized" on the Hifz tab shows `activeDays`, the same value as the streak card.
- The hizb and juz page tables disagree. Hizb 13 starts on page 122 and juz 7 on 121. Hizb 21 starts on 202 and juz 11 on 201.
- The search field does nothing in the Juz and Hizb tabs.
- "No Hifz Profile", "bookmarks", "Juz N", "Page N", "Hafs" and "Warsh" stay in English in the Arabic app.

## Proposed library parts

`Index row`, on the same page. `mark/apple` and `mark/google` come from "Onboarding · round 4". Everything
else is a published part, or a layout made from published colours, spacing and text styles.

The published "Device only label" cuts the dots under its Arabic text. These drawings switch the clipping
off. The library part needs the same fix.

## Structure references on Mobbin

- [Spotify, chapters](https://mobbin.com/screens/fd498ff8-14d9-4eb1-ab2e-3210802ed6b3)
- [Fable, contents](https://mobbin.com/screens/a52dd380-49fa-4ad8-9e61-dad04a724cb5)
- [Mindvalley, settings](https://mobbin.com/screens/f84303db-a8d3-47de-a759-c9356cff6033)
- [Medium, settings](https://mobbin.com/screens/27183b82-5d42-4502-b596-537dd97683e5)

## Screens

- [index-surahs-light-en](images/index-surahs-light-en.png), Figma `59:8147`
- [index-juz-light-en](images/index-juz-light-en.png), Figma `59:8301`
- [index-hizb-light-en](images/index-hizb-light-en.png), Figma `59:8456`
- [index-first-visit-light-en](images/index-first-visit-light-en.png), Figma `59:8611`
- [index-goal-done-light-en](images/index-goal-done-light-en.png), Figma `59:8744`
- [index-no-result-light-en](images/index-no-result-light-en.png), Figma `59:8886`
- [index-loading-light-en](images/index-loading-light-en.png), Figma `59:8970`
- [index-surahs-dark-en](images/index-surahs-dark-en.png), Figma `59:9100`
- [index-juz-dark-en](images/index-juz-dark-en.png), Figma `59:9246`
- [index-hizb-dark-en](images/index-hizb-dark-en.png), Figma `59:9401`
- [index-first-visit-dark-en](images/index-first-visit-dark-en.png), Figma `59:9556`
- [index-goal-done-dark-en](images/index-goal-done-dark-en.png), Figma `59:9689`
- [index-no-result-dark-en](images/index-no-result-dark-en.png), Figma `59:9831`
- [index-loading-dark-en](images/index-loading-dark-en.png), Figma `59:9913`
- [index-surahs-light-ar](images/index-surahs-light-ar.png), Figma `59:10043`
- [index-juz-light-ar](images/index-juz-light-ar.png), Figma `59:10210`
- [index-hizb-light-ar](images/index-hizb-light-ar.png), Figma `59:10365`
- [index-first-visit-light-ar](images/index-first-visit-light-ar.png), Figma `59:10520`
- [index-goal-done-light-ar](images/index-goal-done-light-ar.png), Figma `59:10653`
- [index-no-result-light-ar](images/index-no-result-light-ar.png), Figma `59:10795`
- [index-loading-light-ar](images/index-loading-light-ar.png), Figma `59:10879`
- [index-surahs-dark-ar](images/index-surahs-dark-ar.png), Figma `59:11009`
- [index-juz-dark-ar](images/index-juz-dark-ar.png), Figma `59:11155`
- [index-hizb-dark-ar](images/index-hizb-dark-ar.png), Figma `59:11310`
- [index-first-visit-dark-ar](images/index-first-visit-dark-ar.png), Figma `59:11465`
- [index-goal-done-dark-ar](images/index-goal-done-dark-ar.png), Figma `59:11598`
- [index-no-result-dark-ar](images/index-no-result-dark-ar.png), Figma `59:11740`
- [index-loading-dark-ar](images/index-loading-dark-ar.png), Figma `59:11822`
- [settings-general-light-en](images/settings-general-light-en.png), Figma `61:10890`
- [settings-memorisation-light-en](images/settings-memorisation-light-en.png), Figma `61:11045`
- [settings-device-only-light-en](images/settings-device-only-light-en.png), Figma `61:11153`
- [settings-no-profile-light-en](images/settings-no-profile-light-en.png), Figma `61:11258`
- [settings-signed-in-light-en](images/settings-signed-in-light-en.png), Figma `61:11300`
- [settings-signed-out-light-en](images/settings-signed-out-light-en.png), Figma `61:11414`
- [settings-sync-failed-light-en](images/settings-sync-failed-light-en.png), Figma `61:11512`
- [settings-delete-account-light-en](images/settings-delete-account-light-en.png), Figma `61:11635`
- [settings-general-dark-en](images/settings-general-dark-en.png), Figma `61:11774`
- [settings-memorisation-dark-en](images/settings-memorisation-dark-en.png), Figma `61:11929`
- [settings-device-only-dark-en](images/settings-device-only-dark-en.png), Figma `61:12037`
- [settings-no-profile-dark-en](images/settings-no-profile-dark-en.png), Figma `61:12142`
- [settings-signed-in-dark-en](images/settings-signed-in-dark-en.png), Figma `61:12182`
- [settings-signed-out-dark-en](images/settings-signed-out-dark-en.png), Figma `61:12296`
- [settings-sync-failed-dark-en](images/settings-sync-failed-dark-en.png), Figma `61:12392`
- [settings-delete-account-dark-en](images/settings-delete-account-dark-en.png), Figma `61:12512`
- [settings-general-light-ar](images/settings-general-light-ar.png), Figma `61:12647`
- [settings-memorisation-light-ar](images/settings-memorisation-light-ar.png), Figma `61:12802`
- [settings-device-only-light-ar](images/settings-device-only-light-ar.png), Figma `61:12910`
- [settings-no-profile-light-ar](images/settings-no-profile-light-ar.png), Figma `61:13015`
- [settings-signed-in-light-ar](images/settings-signed-in-light-ar.png), Figma `61:13057`
- [settings-signed-out-light-ar](images/settings-signed-out-light-ar.png), Figma `61:13171`
- [settings-sync-failed-light-ar](images/settings-sync-failed-light-ar.png), Figma `61:13269`
- [settings-delete-account-light-ar](images/settings-delete-account-light-ar.png), Figma `61:13392`
- [settings-general-dark-ar](images/settings-general-dark-ar.png), Figma `61:13531`
- [settings-memorisation-dark-ar](images/settings-memorisation-dark-ar.png), Figma `61:13686`
- [settings-device-only-dark-ar](images/settings-device-only-dark-ar.png), Figma `61:13794`
- [settings-no-profile-dark-ar](images/settings-no-profile-dark-ar.png), Figma `61:13899`
- [settings-signed-in-dark-ar](images/settings-signed-in-dark-ar.png), Figma `61:13939`
- [settings-signed-out-dark-ar](images/settings-signed-out-dark-ar.png), Figma `61:14053`
- [settings-sync-failed-dark-ar](images/settings-sync-failed-dark-ar.png), Figma `61:14149`
- [settings-delete-account-dark-ar](images/settings-delete-account-dark-ar.png), Figma `61:14269`
