# Tests kept on purpose

The main suites are Dart (`test/`, `server/api/test/`, `packages/hifz_core/test/`). The JavaScript gates only see the two Cloud Functions test files.

## Cloud Functions (JavaScript)
- `functions/test/security.test.js`: callable authentication guard. It is 12 lines with one case, so `check-test-health` counts it as a micro-file (1 of 2 JS spec files, 50%). It stays: it guards auth. Fold it into `firestore.rules.test.js` or a wider functions suite when that suite grows.
- `functions/test/firestore.rules.test.js`: Firestore security rules.

## Server and sync (Dart)
- `server/api/test/auth_middleware_test.dart`, `server/api/test/content_token_test.dart`: API auth and content tokens.
- `server/api/test/*_firestore_test.dart`: per-user data access, quotas and write paths.
- `test/quran_auth_service_test.dart`, `test/sync_worker_test.dart`, `test/outbox_service_test.dart`: client auth and offline sync.
- `packages/hifz_core/test/dto_wire_test.dart`: client and server wire contract.
