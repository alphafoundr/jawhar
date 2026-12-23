# Phase 8 status: what each gate still needs

Read on 2026-12-22 from the cloud agents machine. This page goes with
`docs/PHASE8_LOCKDOWN_RUNBOOK.md`. No runbook step was run to write it, and every command below only
reads. No gate is signed off. Only step 6 is done.

The steps that change a user's sync path, delete the legacy functions or turn on the deny-all rules
wait for Khalid's yes (question 10 of the relaunch plan).

## What is live today

| What | State on 2026-12-22 | How it was read |
|---|---|---|
| jawhar-api | `/health` is ok, commit 81f77bc (2026-06-12), `minSupportedBuild` 1, dataset epoch e1 | `curl` |
| Legacy functions | `generateDailyPlan` and `generateCalibration` both answer in `europe-west1`. A call without a login gets 401 from the function's own code. A function name that does not exist gets 404. | `curl` |
| Firebase Hosting | Off: `quran-app-e5e86.web.app` answers 404 | `curl` |
| Google Play | Build 25 on all four tracks | Census of 2026-12-10 |
| Last deploys | jawhar-api on 2026-06-12, backend rules and functions on 2026-06-11 | `gh run list` |

```bash
API=https://jawhar-api-556087735735.europe-southwest1.run.app
curl -s $API/health
curl -s -o /dev/null -w '%{http_code}\n' https://quran-app-e5e86.web.app/
for f in generateDailyPlan generateCalibration; do
  curl -s -o /dev/null -w "$f %{http_code}\n" -X POST -H 'Content-Type: application/json' \
    -d '{"data":{}}' https://europe-west1-quran-app-e5e86.cloudfunctions.net/$f
done
gh run list --workflow deploy-api.yml -L 3
gh run list --workflow deploy-backend.yml -L 3
```

## Access that is missing

The Google account on the agents machine has no role on the Firebase project. `gcloud run services
describe` answers `PERMISSION_DENIED`. So commands 1 to 7 and the two in the next section are written
from the code and Google's documentation and have not been run. These read-only roles on `quran-app-e5e86` are enough for
every Google command on this page:

| Role | What it is for |
|---|---|
| `roles/run.viewer` | Settings and revisions of jawhar-api |
| `roles/logging.viewer` | Server errors, request logs, App Check results |
| `roles/cloudfunctions.viewer` | State and runtime of the two legacy functions |
| `roles/datastore.viewer` | Each user's `writePath`. It can read all user data, so give it last |
| `roles/monitoring.viewer` | Firestore read and write counts |
| `roles/firebaserules.viewer` | The rules that are deployed |
| `roles/iam.workloadIdentityPoolViewer` | Which repository may deploy (see the next section) |

Reading Sentry needs a login or a token with read access to the jawhar-api project. The agent vault
has none. The `SENTRY_DSN` in the app's `.env` can only send events.

In the commands below, `P` holds the project flag: `P="--project quran-app-e5e86 --quiet"`.

## Check this before any deploy

The notes in `deploy-api.yml` and `deploy-backend.yml` say Google accepts deploys only from the
repository `khalidouhdane/jawhar`. The repository is now `alphafoundr/jawhar`, and nothing has been
deployed since June. If that condition still stands, the next deploy stops at the Google login step
and production keeps the version it runs. This is not verified, because it needs access.

```bash
gcloud iam workload-identity-pools providers describe github-provider \
  --location global --workload-identity-pool github-pool $P \
  --format='value(attributeCondition,attributeMapping)'
gcloud iam service-accounts get-iam-policy jawhar-deployer@quran-app-e5e86.iam.gserviceaccount.com $P
```

The second command needs `roles/iam.securityReviewer`. Both answers must name `alphafoundr/jawhar`.

## Gate 1: one clean week

Not signed off. The week was meant to start on 2026-06-12, and nobody recorded a check. Google keeps
these logs for 30 days unless the project changed that, so June cannot be read any more. Pick a new
start date and check the seven days after it.

| Still needed | Read with |
|---|---|
| No server error from the AI, analytics or facts endpoints in that week | Command 1 |
| Enough real traffic for a clean week to mean something | Command 2 |
| No new Sentry issue in that week | Sentry, project jawhar-api, filter "first seen" |
| The first facts user's device shows the same progress as the server | That user, on the app's API debug screen |

```bash
# 1. Errors since the start date
gcloud logging read 'resource.type="cloud_run_revision" AND resource.labels.service_name="jawhar-api" AND severity>=ERROR AND timestamp>="<START_ISO>"' \
  $P --limit 100 --format='value(timestamp,severity,jsonPayload.message,textPayload)'
# 2. Number of /v1 requests since the start date (the app's own log line, so each request counts once)
gcloud logging read 'resource.type="cloud_run_revision" AND resource.labels.service_name="jawhar-api" AND logName:"stdout" AND httpRequest.requestUrl:"/v1/" AND timestamp>="<START_ISO>"' \
  $P --limit 10000 --format='value(httpRequest.status)' | sort | uniq -c
```

## Gate 2: every user on the new sync path

Not signed off.

| Still needed | State |
|---|---|
| A count of users on `facts` and on `legacy` | Unknown. The known state is one user on `facts`. Command 3 |
| A first "facts-only" build number | None exists. Every build so far still contains the old sync code |
| `MIN_SUPPORTED_BUILD` set to that number | It is 1 |
| Every active user on that build | Unknown. The runbook speaks of testers, but the app is public on Google Play now |
| An admin who can switch a user | `ADMIN_UIDS` is empty by default, and then nobody can. Command 4 |
| No direct Firestore writes from apps for one release | Command 5 |

App Store and Windows users count too. The Windows app does not offer its own update: it compares
1.9.0 with 1.9.0 and finds nothing newer.

```bash
# 3. Users by sync path. A user without this document is on legacy
curl -s -X POST -H "Authorization: Bearer $(gcloud auth print-access-token)" -H 'Content-Type: application/json' \
  -d '{"structuredQuery":{"from":[{"collectionId":"meta","allDescendants":true}],"select":{"fields":[{"fieldPath":"writePath"}]}}}' \
  https://firestore.googleapis.com/v1/projects/quran-app-e5e86/databases/\(default\)/documents:runQuery \
  | jq -r '.[].document | select(.name | endswith("/meta/server")) | .fields.writePath.stringValue' | sort | uniq -c
# 4. Names of the settings on the running service (names only, no values)
gcloud run services describe jawhar-api --region europe-southwest1 $P --format=json \
  | jq -r '.spec.template.spec.containers[0].env[].name'
# 5. Results of the Firestore rules, last 7 days. "ALLOW" means apps still reach Firestore directly
curl -s -H "Authorization: Bearer $(gcloud auth print-access-token)" -G \
  https://monitoring.googleapis.com/v3/projects/quran-app-e5e86/timeSeries \
  --data-urlencode 'filter=metric.type="firestore.googleapis.com/rules/evaluation_count"' \
  --data-urlencode "interval.startTime=$(date -u -d '7 days ago' +%FT%TZ)" \
  --data-urlencode "interval.endTime=$(date -u +%FT%TZ)" \
  | jq -r '.timeSeries[]? | [.metric.labels.result, ([.points[].value.int64Value | tonumber] | add)] | @tsv'
```

## The steps after the gates

| Step | State | What it still needs |
|---|---|---|
| 1. Deny-all rules | Not started | Both gates. Khalid's yes |
| 2. Tests that prove the denial | Not started | Goes with step 1 |
| 3. App Check on Android | Server only logs | Code first. The runbook sets `APP_CHECK_MODE`, but no code reads that setting, and the middleware is written so that it never refuses. Command 6 shows the results so far |
| 4. Delete the two legacy functions | Both still answer | Gate 2. Khalid's yes. Command 7 shows their runtime, which the census left open |
| 5. Remove the old code | Not started | Step 4 |
| 6. Firebase Hosting off | Done | Checked again today: 404 |
| 7. No secrets in the builds | Cannot pass yet | A way to read Quran content signed out without the built-in key (`docs/decisions/2026-06-12-content-token-fallback.md`) |
| 8. Documents and the `v1.9.0` tag | Not started | Steps 1 to 7 |

```bash
# 6. App Check results in the request logs
gcloud logging read 'resource.type="cloud_run_revision" AND resource.labels.service_name="jawhar-api" AND jsonPayload.appCheck:*' \
  $P --limit 5000 --format='value(jsonPayload.appCheck)' | sort | uniq -c
# 7. State and runtime of the legacy functions
gcloud functions list $P --format='table(name,state,buildConfig.runtime,updateTime)'
```

## Order that unblocks the most

1. Give the read roles, without `roles/datastore.viewer`, and run the deploy check and commands 1, 2,
   4, 6 and 7.
2. Pick the start date of the clean week.
3. After Khalid's yes to question 10, count users by sync path and plan the move.
