# Usage counts

Status: built and switched off, on 2026-12-22. Turning them on is Khalid's decision (question 6 of
the relaunch spec).

## What is counted

Four events, listed in `packages/hifz_core/lib/src/dto/usage_events.dart`:

| Event | Sent | Answers |
|---|---|---|
| `app_installed` | Once, on the first start of a new install | How many installs |
| `app_active` | At most once a day | How many installs are active a day |
| `session_started` | When a session opens | How many sessions start, and which installs reach a first one |
| `session_finished` | When a session is saved | How many sessions finish |

An event carries a random event id, its name and its day. There is no time of day. A request adds one
random install number. The server refuses a request that holds any other field.

The counts are per install. One person with a phone and a tablet counts twice.

## Children

While the active profile is a child's (under 13), the app records nothing and sends nothing. This covers
opening the app, sessions, and events queued before the profile became active. Those wait on the device
and expire like any other. The age comes from the birthday, or from the stored age and age group when an
older profile has no birthday. The rule is `_isChildActive` in `lib/services/usage_counts_service.dart`.

Two cases are still counted. A new install is counted when the app first opens, before any profile
exists. A profile without a known age is counted, because it holds the default age of 25. The totals
therefore leave out children who have a profile.

## The install number

The app makes it at random. It is never linked to an account: requests carry no account token and the
endpoint reads none. It changes on reinstall and after one year, and it is deleted when the person
opts out or erases the device. It sits in its own file, `usage_counts.json`, because Android backs up
`hifz_data.db` and would bring the number back after a reinstall. For that reason database version 11 is not used.

An install that existed before counts are turned on counts as active, never as new. The same holds for
a person who opts out and in again, for an erased device, and for a reinstall that Android restores
from a backup.

## Where counts go and how long they stay

| Place | Content | Kept |
|---|---|---|
| Device queue | At most 200 events | Until sent, at most 14 days |
| Firestore `usage_events` | One raw event with its install number and day | 30 days |
| Firestore `usage_days` | Totals of a day, no install number | No limit |

The raw event exists so that a resend counts once and a first session can be matched to its install.
"Reached a first session" therefore means within 30 days of the install. It is credited to the install
day, so the last 30 days of that figure still grow.

The server deletes expired raw events at most once an hour while events arrive, and each time the
admin report is read. Firestore also keeps its own creation time on a document until it is deleted.

An opt-out sends nothing, so raw events sent before it stay up to 30 days.

## Reading the counts

`GET /v1/admin/usage?days=30` with an ID token whose uid is in `ADMIN_UIDS`. From 1 to 90 days.

## Abuse limits

The endpoint is public, so anyone can send false counts. Per server instance it takes 30 requests a
minute from one network address and 300 in all, 16 KB a request and 50 events a batch. The address is
used in memory only.

## Before turning them on

1. Khalid says yes.
2. The settings screen has the switch (`UsageCountsService.optedOut`, `setOptedOut`) and the first open
   tells people about it. Both are round 2 screens. Without them people cannot refuse.
3. The privacy policy draft beside this file is live, and both store forms are updated.
4. Cloud Run's own request log holds the network address of every caller. Exclude this path:

   ```bash
   gcloud logging sinks update _Default --project=quran-app-e5e86 \
     --add-exclusion='name=usage-events,filter=resource.type="cloud_run_revision" AND resource.labels.service_name="jawhar-api" AND httpRequest.requestUrl:"/v1/events"'
   ```

5. Firestore deletes expired raw events even when no request arrives:

   ```bash
   gcloud firestore fields ttls update expiresAt --collection-group=usage_events \
     --enable-ttl --project=quran-app-e5e86
   ```

6. `ADMIN_UIDS` holds the uid that reads the report.
7. The server is on: `gcloud run services update jawhar-api --update-env-vars USAGE_COUNTS_ENABLED=true`
   with the region and project of `deploy-api.yml`.
8. The app build has `--dart-define=USAGE_COUNTS=true`.

To stop, set `USAGE_COUNTS_ENABLED=false`. The server then refuses events, and the apps drop them.

## Consent in the EU

The French regulator CNIL lets an app count its audience without asking first when it informs people,
lets them refuse, uses the number for audience counts only, does not combine it with other data, keeps
it to one publisher, and limits its life to 13 months
([sheet 16](https://www.cnil.fr/en/sheet-ndeg16-use-analytics-your-websites-and-applications), read on
2026-12-22). It says other countries may differ. The design follows these conditions once steps 2 to 4
are done. A lawyer has not reviewed it.
