# Privacy policy: draft changes for usage counts

Status: draft of 2026-12-22. Not live. The live page is `website/app/privacy/page.js`. Publish these
texts, with a new date, before counts are turned on.

## Add to "Information we collect"

> Usage counts: the app counts four things: that it was installed, that it was used on a given day, that
> a memorization session started, and that a session finished. Each count carries the day and a random
> number that the app makes for that installation. The number is not linked to your account and is
> replaced after one year or when you reinstall. Counts never include your name, your email, your
> location, or which pages or verses you read. You can turn counts off in Settings. The app then deletes
> the number and stops sending counts. The app takes no counts while a profile of a child under 13 is
> active.

## Add to "How data is used"

> We use usage counts to learn how many people use Jawhar, how many finish a session, and how many reach
> a first session after installing. We do not use them for advertising and do not share them.

## Add to "Security and retention"

> We delete individual usage counts after 30 days and keep only daily totals, which contain no
> installation number. Counts sent before you turn them off are deleted on the same schedule. Your
> network address reaches our server with every request, as with any internet service. We use it to limit
> abuse and do not store it with the counts.

## Replace the "Children" section

Both sentences there are untrue today: the app offers profiles for children, and sync stores them.

> Jawhar is a general-audience app, and a memorization profile can be made for a child. The child's
> profile, sessions and progress are stored on your device. They are synced to our cloud database only
> when the account owner signs in. The synced profile includes the name and birthday entered for it.
>
> When the app is online it asks our backend for a daily plan and for suggestions. These requests carry
> the age or age group, learning preferences and recent progress of the active profile, and never its
> name. Our backend refuses them when nobody is signed in. Crash reports and device backups work the same
> way for every profile. We take no usage counts while the profile of a child under 13 is active.

### Shorter version, for when signed-out requests have stopped

Publish this one instead once an app that contains pull request 24 is released. From that version on,
the app asks for no plan and no suggestion without an account. Versions released before it still send
those requests, so do not publish it earlier.

> Jawhar is a general-audience app, and a memorization profile can be made for a child. The child's
> profile, sessions and progress are stored on your device. The app sends them to our servers only when
> an account owner is signed in, to sync them and to prepare daily plans and suggestions. The synced
> profile includes the name and birthday entered for it. Plan and suggestion requests never include the
> name. Crash reports and device backups work the same way for every profile. We take no usage counts
> while the profile of a child under 13 is active.

Checked against the code on 2026-12-22:

- Sync writes need a signed-in account (`cloud_sync_service.dart`, `sync_worker.dart`). Signing in sends
  the active profile with its name and birthday, and work done before signing in follows.
- "Stays on the device unless the account owner signs in" is not true on its own. `AIPlanService` and
  `AICalibrationService` called the legacy function without checking for an account. The function answered
  "unauthenticated", but the age and recent sessions had left the device by then. Pull request 24, merged
  on 2026-12-23, checks for an account first in both services. Released apps do not have it yet.
- Android's own backup copies the app database to the device owner's Google account.

## Arabic, for the first-open notice and the settings row

> إحصاءات الاستخدام: يحسب التطبيق عدد مرات التثبيت وأيام الاستخدام والجلسات التي بدأت واكتملت، برقم
> عشوائي غير مرتبط بحسابك. لا يُرسل اسمك ولا بريدك ولا موقعك ولا الصفحات أو الآيات التي تقرؤها. يمكنك
> إيقافها في أي وقت.

## English, for the same two places

> Usage counts: the app counts installs, days of use, and sessions started and finished, with a random
> number that is not linked to your account. It never sends your name, email, location, or the pages or
> verses you read. You can turn this off at any time.

## Found on the live page, not part of this change

- It covers Android, Windows and the web. It does not name iOS or Sign in with Apple, which 2.0 needs.
- The stores' rules for apps used by children have not been checked against the new "Children" section.
