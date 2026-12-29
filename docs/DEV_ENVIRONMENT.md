# Dev environment (`tashil-aqar-dev`)

Tashil Aqar has its own dev Firebase project. Use it to test deploys, the web build and
the Gemini gateway without touching production.

| Alias in `.firebaserc` | Project id | Number | Use |
| --- | --- | --- | --- |
| `default` | `demo-tashil-dev` | none | Emulators only. A `demo-*` id never reaches Google services. |
| `dev` | `tashil-aqar-dev` | 169661829655 | Real dev project: deploys, User Test, staging checks. |
| `prod` | `tashil-proptech-os` | 534001947779 | Production. Needs Mohamed's explicit OK. |

`default` stays the emulator-only demo project, as in `docs/LOCAL_DEVELOPMENT.md`: a command
run without `--project` can never reach a real project by accident. Always name the project
for live work: `--project dev` or `--project prod`.

Only the three projects above belong to Tashil Aqar. Do not point this repo at any other
Firebase project.

## Build the web app for dev

`FIREBASE_ENV` picks the Firebase config at build time. Without it the build is prod, so
existing production build commands are unchanged. The dev web config is in
`frontend/lib/firebase_options_dev.dart` (web only; no Android or iOS app is registered in
the dev project yet, and those builds fail instead of falling back to prod).

The dev web API key is a public Firebase browser key restricted to dev referrers. It is not in
the repo; pass it as `DEV_FIREBASE_WEB_API_KEY`. A dev build without it throws at start-up
(`FIREBASE_ENV=dev needs the dev web API key`), and an unknown `FIREBASE_ENV` value throws too.
`tool/build_web.sh` checks `FIREBASE_ENV` before it calls `flutter build web` and refuses any
value other than `prod` or `dev` (TAQ-82), so build with it rather than `flutter build web`.

```bash
cd frontend
tool/build_web.sh --release \
  --dart-define=FIREBASE_ENV=dev \
  --dart-define=DEV_FIREBASE_WEB_API_KEY=<dev web key> \
  --dart-define=RECAPTCHA_SITE_KEY=<dev reCAPTCHA Enterprise site key, once App Check is set up for dev>
```

Take the site key only from the App Check config of the dev web app. Never copy a key-shaped
string out of console or CLI output: that is how dev builds once shipped a wrong key (TAQ-170).
The lookup prints the key alone, or exits 1 when App Check has no reCAPTCHA Enterprise key
for the app:

```bash
cd backend
ACCESS_TOKEN=<OAuth access token for tashil-aqar-dev> \
  node scripts/app_check_site_key.js --project tashil-aqar-dev
```

The script runs no sign-in or gcloud command, so the caller supplies the token. The app id is
read from `frontend/lib/firebase_options_dev.dart`. Under `set -e`, set the define with
`KEY=$(...)` on its own line: a failed lookup then stops the build instead of building with an
empty key.

Check the output for stray keys. The scan accepts the prod keys from `firebase_options.dart`
plus the one dev key you export, and fails on anything else:

```bash
cd backend
DEV_FIREBASE_WEB_API_KEY=<dev web key> npm run check:client-keys:build
```

## Build the Android app for dev (TAQ-252)

Android has two product flavors. `prod` is the store app (`ae.tashilaqar.app` since TAQ-499, built with
`tool/build_android_prod.sh`) and stays the default (`default-flavor: prod` in `pubspec.yaml`). A build without
`--flavor` therefore builds the store app and **stops early** (TAQ-509) unless the prod config
(`frontend/android/app/src/prod/google-services.json`, gitignored, fetched by the script), the
`PROD_FIREBASE_ANDROID_API_KEY` define and, for a release, `frontend/android/key.properties` (the Play upload
keystore, gitignored) are present. `dev` is deliberately not the default: `FIREBASE_ENV` defaults to prod, so a
dev app id with prod Dart options would be worse than a clear failure. The old tracked
`android/app/google-services.json` (com.example client) was removed in TAQ-505 and is gitignored; do not
write `flutterfire configure` output there. `dev` is a separate app:

| | dev flavor |
|---|---|
| applicationId | `com.tashil.aqar.dev` |
| Firebase project | `tashil-aqar-dev` only |
| Firebase Android app id | `1:169661829655:android:03dad92a24d52b2a4c4252` |
| Config file | `frontend/android/app/src/dev/google-services.json` (gitignored, fetched by the script) |
| Dart options | `DevFirebaseOptions.android`, key from `--dart-define=DEV_FIREBASE_ANDROID_API_KEY` |

Build (needs a Firebase CLI login with access to `tashil-aqar-dev`; gcloud config is not touched):

```sh
cd frontend
tool/build_android_dev.sh            # build/app/outputs/flutter-apk/app-dev-debug.apk
tool/build_android_dev.sh --release  # release-mode APK, signed with the debug key; never for Play
```

The script fetches the dev config with `firebase apps:sdkconfig ANDROID … --project tashil-aqar-dev`,
refuses anything that is not `tashil-aqar-dev` / `com.tashil.aqar.dev`, builds
`flutter build apk --flavor dev --dart-define=FIREBASE_ENV=dev --dart-define=DEV_FIREBASE_ANDROID_API_KEY=…`
without printing the key, then runs `tool/verify_android_dev_apk.sh`, which checks the
applicationId, the compiled Firebase resources (project `tashil-aqar-dev`, no prod project or
sender id) and, in release/profile APKs, that the Dart code carries no prod project id. Gradle also
stops a dev build if `src/dev/google-services.json` is missing or not the dev project, so a dev APK
can never fall back to the prod config. A debug APK still contains the prod options class in its
Dart kernel (debug builds are not tree-shaken); `FIREBASE_ENV=dev` selects the dev options at run time.

App Check: debug builds use the Android debug provider. If App Check is enforced on
`tashil-aqar-dev`, register the debug token the app logs on first start in the Firebase console
(App Check → Apps → Manage debug tokens) before using the app.

### iOS builds (TAQ-544)

iOS has one flavor, `prod`: the shared Xcode scheme `prod`, with the same bundle id
(`com.tashil.realestate`) and the same `Debug` / `Profile` / `Release` configurations as `Runner`.
`pubspec.yaml` sets `default-flavor: prod`, so no `--flavor` is needed:

```sh
cd frontend
flutter build ios --simulator --debug   # build/ios/iphonesimulator/Runner.app
flutter build ios --release --no-codesign
```

**These builds use the prod Firebase project.** There is no `dev` scheme yet: `tashil-aqar-dev` has
no iOS app, and `FIREBASE_ENV=dev` stops at start-up on iOS on purpose. Register the app there and
extend `firebase_options_dev.dart` before adding the scheme.

**For the store, build with the script only** (TAQ-545):

```sh
cd frontend
tool/build_ios_prod.sh --no-codesign   # unsigned archive in build/ios_prod/, to check a build
tool/build_ios_prod.sh                 # signed archive and .ipa; needs the team's signing on this Mac
```

Flutter keeps dev dependencies in iOS release builds, so the plain commands above ship `patrol` and
`CocoaAsyncSocket`. The script builds the last commit in a temporary copy without the test plugins, then
`tool/verify_ios_prod_app.sh` checks the result (no test tools, prod bundle id and Firebase project).
It never uploads. `patrol` stays in `pubspec.yaml` and `Podfile.lock` for the Android dev tests.

After adding or removing a plugin, run `pod install` in `frontend/ios` and commit `Podfile.lock`;
`test/taq_544_ios_build_setup_test.dart` fails when a plugin is missing from it.

### Google sign-in on Android (TAQ-526)

Android uses the native account picker (`google_sign_in`, Credential Manager) and signs in with `signInWithCredential`. It never opens `<project>.firebaseapp.com`, which some networks reset. Web keeps the popup; iOS keeps the provider flow until its URL scheme is set up.

What each Firebase project needs for it:

- The app's **SHA-1** is registered (`firebase apps:android:sha:create <appId> <sha1> --project <project>`). Dev (`com.tashil.aqar.dev`) is signed with the debug key, so register the SHA-1 of the debug keystore of the build machine.
- The **Google provider is enabled** in Authentication. That creates the project's web client (`oauth_client` with `client_type` 3 in `google-services.json`). The google-services plugin turns it into `default_web_client_id`, which `google_sign_in` uses as the server client ID, so each flavor reads its own. Re-fetch `src/dev/google-services.json` (`tool/build_android_dev.sh` does) after enabling it. `--dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>` overrides it (client IDs are not secrets).

### Patrol smoke (TAQ-252)

`patrol` is a dev dependency; device tests live in `frontend/patrol_test/` (not run by
`flutter test`). Run them on an emulator against the dev app only:

```sh
dart pub global activate patrol_cli
cd frontend
tool/patrol_android_dev.sh -t patrol_test/firebase_dev_smoke_test.dart --device emulator-5554
```

The smoke test only initializes Firebase and asserts the project is `tashil-aqar-dev`; it does not
sign in or read or write data.

## Deploy to dev

Hosting serves `frontend/build/web`, so build first. Always pass `--project dev`:

```bash
firebase deploy --project dev --only functions
firebase deploy --project dev --only firestore:rules,firestore:indexes,storage
firebase deploy --project dev --only hosting
```

`npm run deploy` in `backend/` is prod-only (`--project prod`); do not use it for dev.
Non-secret function settings such as `VISITOR_IP_TRUSTED_HOPS` or `ENFORCE_APP_CHECK` go in
`backend/.env.tashil-aqar-dev` (Firebase loads `.env.<project id>` on deploy, after `backend/.env`).
Never put a secret in either file; secrets go through Secret Manager.

### Function params in `backend/.env` (TAQ-89)

A non-interactive `firebase deploy --only functions` (CI, agents) fails with "no value for
GEMINI_THINKING_BUDGET" unless every `defineString`/`defineInt` param has a value in a `.env`
file, even if the code has a default. `backend/.env` is committed and holds only those
non-secret params:

| Param | Type | Value | Meaning |
| --- | --- | --- | --- |
| `GEMINI_MODEL` | string | `gemini-3.5-flash` | model the gateway uses |
| `GEMINI_THINKING_BUDGET` | int | `0` | thinking tokens (see below) |
| `GEMINI_ADVISOR_MODEL` | string | `gemini-3.8-flash` | model for the AI market advisor chat (TAQ-527) |
| `GEMINI_ADVISOR_THINKING_LEVEL` | string | `low` | reasoning level for the advisor: `low` or `medium` (`minimal` is rejected by gemini-3.8-flash) |
| `GEMINI_ADVISOR_GLOBAL_DAILY_USER_CAP` | int | `2000` | TAQ-532: signed-in advisor questions per UTC day across all users together (see "Global daily cap" below) |

`backend/test/function_params.test.js` fails if a param used in `backend/` has no value there,
if `.env` holds anything that is not a declared param, or if `backend/.env` becomes gitignored.
When you add a `defineString`/`defineInt`, add its line to `backend/.env`. `GEMINI_API_KEY` is a
secret (`defineSecret`) and stays in Secret Manager. `ENFORCE_APP_CHECK` and
`VISITOR_IP_TRUSTED_HOPS` are plain environment variables, not params, so they are not needed
there.

## Secrets

Secrets live in the dev project's Secret Manager, never in the repo, `.env` files or build
defines.

- `GEMINI_API_KEY`, version 1, is set in dev Secret Manager and bound to `geminiGenerate`.
  Calls from a dev deploy therefore reach the real Gemini API and use real quota.
- Rotate or change it with `firebase functions:secrets:set GEMINI_API_KEY --project dev`, then
  redeploy `functions:geminiGenerate`.
- Test-account passwords are kept in dev Secret Manager too (see below).

### Gemini model (TAQ-89)

The model is a server-side setting, the string param `GEMINI_MODEL` (default
`gemini-3.5-flash`). The app never chooses it: every old model name the app sends
(`gemini-2.5-flash`, `gemini-2.5-flash-lite`, `gemini-2.0-*`, `gemini-3.8-pro`, and so on) runs
on the configured model. To change it for every project, edit `backend/.env`. To change it for
one project, put the value in `backend/.env.<project id>` (for example
`backend/.env.tashil-aqar-dev`), which overrides `backend/.env`; `.env.local` does the same for
the emulator and is gitignored:

```
GEMINI_MODEL=gemini-3.8-flash
```

then redeploy `functions:geminiGenerate`. Allowed values: `gemini-3.5-flash`,
`gemini-3.8-flash`, `gemini-flash-latest`, `gemini-flash-lite-latest`. Anything else is ignored
with a warning and the default is used. To allow a new model, add it to `ALLOWED_MODELS` in
`backend/gemini_gateway.js`.

### AI market advisor (TAQ-527)

The AI market advisor (feature `market_index`) is a conversational Gemini chat with Google Search
grounding. It is the one feature with its own model, reasoning level, request shape and daily cap.

**Model and reasoning.** `GEMINI_ADVISOR_MODEL` (default `gemini-3.8-flash`, the newest Flash the
Gemini API lists for our key that finishes inside the 45 s upstream limit) and
`GEMINI_ADVISOR_THINKING_LEVEL` (`low` default, about 12 s with Search; `medium`, about 22 s;
`minimal` is rejected by gemini-3.8-flash and is not allowed). Gemini 3.x models take a
`thinkingLevel`; the legacy `thinkingBudget` is not sent to them, and a non-3.x advisor model gets no
thinking setting. The global budget of `0` stays for every other feature. Change both in
`backend/.env` or `backend/.env.<project id>` and redeploy `functions:geminiGenerate`; this is the only
place the advisor's model is set. If `GEMINI_ADVISOR_MODEL` is not in `ALLOWED_MODELS` the advisor falls
back to `GEMINI_MODEL` with a warning.

**The server owns the request.** For `market_index` the gateway ignores any system prompt, tools and
`generationConfig` field except `maxOutputTokens` that the app sends. It uses its own system prompt
(`backend/advisor_prompt.js`, scoped to real estate, with the app's country and language picked from
fixed lists), `google_search` as the only tool, and no temperature, topP or topK (Gemini 3.x runs at
its default temperature). The conversation must be a real one or the call fails with `invalid-argument`
before any quota is used: at most **21** contents (10 turns plus the question), each one text part of at
most 4000 characters, starting with the user, alternating user/model, ending with the user.

**Daily cap per caller** (`ADVISOR_DAILY_LIMITS` in `backend/gemini_gateway.js`, UTC day, same
mechanism and same visitor bucket as the valuation cap, readable with `aiQuotaStatus`):

| Caller | Questions per UTC day |
| --- | --- |
| Visitor (App Check / IP bucket) | **5** |
| Signed-in user | **30** |

A question Gemini does not answer with a 200 is handed back, so only answered ones count. The general
per-minute and per-day limits (20 / 200 signed in, 10 / 60 visitor) and the 3000-a-day visitor ceiling
still apply on top.

**Global daily cap on signed-in users (TAQ-532).** The per-user cap alone does not bound the cost when many
accounts are created, so signed-in advisor questions also count against one shared ceiling per UTC day,
**2000** by default. Set it with the param `GEMINI_ADVISOR_GLOBAL_DAILY_USER_CAP` in `backend/.env`
(or `backend/.env.<project>`) and redeploy `functions:geminiGenerate`. The count lives in the
server-only document `AiRateLimits/advisor_users_global`. When it is reached, every signed-in user gets a
`resource-exhausted` error with `details.scope: "global"` and `retry: "day"` until the next UTC midnight;
visitors have their own 3000-a-day ceiling. A question Gemini does not answer with a 200 hands the shared unit
back with the caller's. A missing, zero, negative or non-integer value falls back to 2000.

**Deadline and refunds (TAQ-532, TAQ-536).** Every visitor-reachable AI feature runs on an upstream deadline
fixed by the server, and the client's `deadlineMs` is ignored for it (otherwise a caller could pick a 3.5 s
deadline, abort every call and get each unit refunded while Gemini may still bill it, which dodges the daily
caps and the shared visitor ceiling):

| Feature | Server deadline | App's own wait | Daily cap (user / visitor) |
| --- | --- | --- | --- |
| Advisor (`market_index`) | 45 s | 55 s | 30 / 5 |
| Valuation (`valuation`) | 22 s | 28 s from the tap | 15 / 3 |
| Legal audit (`legal_advisor`) | 32 s | 40 s | general limits |
| Geocoding (`geocoding`) | 7 s | 8 s | general limits |
| Image moderation (`image_moderation`), voice broker (`voice_broker`), semantic search (`semantic_search`) | 45 s | 55 s (default) | general limits |

A call that hits that deadline or loses the connection keeps its unit. Only a real upstream error answer
(non-200) that came back in time is handed back, and for valuation also a 200 that is not a usable valuation
(TAQ-342). An aborted valuation drops its run key, so the same key can run again as a new, counted call; if
the app misses an answer the server did get (it stored it under the key, TAQ-334), the next tap with the same
key gets it for free. The app keeps its run key after a failure and reuses it for the same inputs for 9
minutes (TAQ-334), so that case works; after a server-side abort no answer exists, so the retry is a new call.
`onboarding` and `document_ocr` (role-gated, signed in) still follow the TAQ-409 rule: the server stops a few
seconds before the client's `deadlineMs` and refunds the abort. The deadlines are `ADVISOR_UPSTREAM_TIMEOUT_MS`,
`VALUATION_UPSTREAM_TIMEOUT_MS` and `FEATURE_UPSTREAM_TIMEOUTS_MS` in `backend/gemini_gateway.js`.

**Answer.** The app shows the model id the server answered with (`modelVersion`), the Google Search
sources, and the Google Search Suggestions chips from `groundingMetadata.searchEntryPoint.renderedContent`
(the app reads only the chip links and labels from that HTML, never runs it; a tap opens the Google
search link in the external browser). The app never holds a key.

### Thinking budget and output tokens (TAQ-89)

Gemini 3.x models think before answering, and thinking tokens count against `maxOutputTokens`.
A small limit (a call with 200 used 188 on thinking) returns a cut-off answer. The server
therefore owns both settings:

- `GEMINI_THINKING_BUDGET` (int param, default `0`) is sent as
  `generationConfig.thinkingConfig.thinkingBudget` on every call. `0` turns thinking off, a
  positive number (up to 24576) caps it, `-1` sends no `thinkingConfig` at all (the model's own
  default). An invalid value is ignored and `0` is used. Any `thinkingConfig` from the client is
  dropped. Set it in `backend/.env` (or a per-project `.env.<project id>`) like `GEMINI_MODEL`, then redeploy
  `functions:geminiGenerate`. When you raise it, keep the budget well below the 4096 output cap.
- `maxOutputTokens` from the app is clamped to between 1024 and 4096. The floor is
  `CAPS.minOutputTokens` in `backend/gemini_gateway.js`.

Google's docs describe `thinking_level` as the control for Gemini 3 and later, so check a live
call after any model change. If Gemini rejects `thinkingBudget` for a model, set
`GEMINI_THINKING_BUDGET=-1` as a stopgap (the 1024 floor still limits truncation).

If Gemini answers 404 ("no longer available"), `functions:log --only geminiGenerate` shows an
error entry naming the model (never the key) and callers get the normal "AI service is
unavailable" error. Set `GEMINI_MODEL` to an available model and redeploy.

## Verify the visitor IP rule on dev (TAQ-77)

This is the check described in `docs/SECURITY_SETUP.md` ("Visitor rate limits"), run against
`tashil-aqar-dev`. Dev has a real Gemini key, so calls 1-10 return real answers.

1. Deploy the functions: `firebase deploy --project dev --only functions:geminiGenerate`.
2. Signed out, call it 11 times with a forged header that changes every time:

   ```bash
   URL=https://us-central1-tashil-aqar-dev.cloudfunctions.net/geminiGenerate
   for i in $(seq 1 11); do
     curl -s -X POST "$URL" -H 'Content-Type: application/json' -H "X-Forwarded-For: 10.0.0.$i" \
       -d '{"data":{"feature":"valuation","request":{"contents":[{"parts":[{"text":"Reply with OK"}]}]}}}'
     echo
   done
   ```

   Calls 1-10 return an answer; call 11 must return `RESOURCE_EXHAUSTED`. If it does not, the
   forged header is being trusted: fix `VISITOR_IP_TRUSTED_HOPS`.
3. In the Firestore console for dev, `AiRateLimits` must hold exactly one new `ip_...`
   document (minute count 10).
4. `firebase functions:log --only geminiGenerate --project dev` must show
   `ipSource: "x-forwarded-for"`. If every call says `socket`, the platform is not adding
   the header the way the code assumes.

   The local Functions emulator ignores `X-Forwarded-For` altogether (nothing in front of it adds
   the caller's IP), so locally `ipSource` is always `socket` and all calls share one bucket.
   For a local probe that needs one bucket per forged header, set
   `VISITOR_IP_EMULATOR_TRUST_XFF=true` in `backend/.env.local` (git-ignored). Deployed
   functions ignore it, and it must never be set for dev or prod (`backend/.env`,
   `backend/.env.<project id>`).
5. From a second network (for example a phone hotspot), one call must succeed and create a
   second `ip_...` document. If it is rejected, every visitor shares one bucket (the hop count
   is too high, or a proxy address is being counted).

Record the result on TAQ-77. To clear the buckets between runs, delete the `ip_...` documents
in dev `AiRateLimits` (they only hold counters).

## Test accounts

The dev project has one test account per role, all on the `test.tashilaqar.com` domain:

- `visitor@test.tashilaqar.com`
- `tenant@test.tashilaqar.com`
- `owner@test.tashilaqar.com`
- `agency@test.tashilaqar.com`
- `investor@test.tashilaqar.com`
- `admin@test.tashilaqar.com`
- `superadmin@test.tashilaqar.com`

Passwords exist only in the dev project's Secret Manager. Never write them into the repo, a PR,
a ticket or a build define. Do not delete these accounts.

How the roles map to the backend (`backend/authz.js`, `firestore.rules`, TAQ-91):

| Account | Role claim | Notes |
| --- | --- | --- |
| `visitor@` | none | Signed in with no role: public AI features only, no onboarding or OCR. A real visitor is signed out. |
| `tenant@` | `Tenant` (claim or profile) | |
| `owner@` | `Owner` (claim or profile) | |
| `agency@` | `AgencyAdmin` + `agency_id` claim | |
| `investor@` | `Investor` (claim or profile) | Self-service like Owner and Tenant. Browses, saves, compares, market index, valuation and AI. No publishing, leases or tenants. |
| `admin@` | `Admin` (claim only) | Platform Admin. Moderates listings and reads users and agencies. Only a SuperAdmin can grant it. |
| `superadmin@` | `SuperAdmin` (claim only) | |

### What each role can do (TAQ-91 decisions)

- **Admin** (`/admin`): hide, restore and verify public listings, read all listings, agencies and
  crash telemetry, read users only through the `listUsersForAdmin` callable (an allowlist: uid,
  email, name, profile role, claim role, country and agency; never the IBAN, national ID, phone or
  any private field), and escalate maintenance requests (`status`, `escalated`, `resolution_note`).
  It cannot call `setUserRole`, touch roles or claims, create or change a SuperAdmin, write system
  settings, Remote Config, payments, invoices or secrets, run `seedDatabase` or
  `syncMarketIndexManual`, or delete users. Its role is never read from the profile document, so it
  cannot be self-granted.
- **Listing moderation** lives in `PropertyModeration/{propertyId}` (`hidden`,
  `pre_hide_published`, `updated_by`, `updated_at`). Only Admin and SuperAdmin can create or change
  it, only SuperAdmin can delete it, and no owner, agency or tenant can touch it at all. A missing
  doc means "not hidden". The Admin dashboard writes it in one batch with the public doc, and the
  rules require the two to agree (`getAfter`), so the moderation doc is never written after the
  public doc. `pre_hide_published` records whether the listing was live when hidden; a restore
  brings back that value (and only for a vacant listing), so a listing that was never public is
  never published by a restore. No client write can ever set `is_published` to `true` on the public doc:
  a change to `is_published` or `moderation_hidden` by Admin or SuperAdmin is accepted only in the
  same batch as a `PropertyModeration` write (the rules check that the moderation doc's `updated_at`
  is this request's time) and only to take the listing offline. A restore therefore only lifts the
  hold; `reconcilePropertyModeration` then rebuilds the public doc from the owner's current private
  doc and puts it online only if the listing was live before the hide, the private doc is still
  published and available, the rent is positive and the owner still holds a publishing role. The sync trigger reads `PropertyModeration`, so deleting or
  recreating the public or private doc keeps a hidden listing hidden, and an owner or agency
  cannot delete the public doc of a hidden listing. `reconcilePropertyModeration` takes the
  public doc offline if a hide is written without it. An owner who deletes and recreates the
  private doc under a new id has created a new listing, which needs no moderation.
  Listings hidden before this change have no moderation doc: run
  `node scripts/backfill_property_moderation.js --project <id>` (dry run by default, `--apply` to
  write) once per project. It prints its target project first and refuses any project id that does
  not start with `demo-` unless `--confirm-project=<that id>` is also given (even for a dry run). It records `pre_hide_published: false`, so such a listing is not
  published automatically when restored.
  `holdHiddenListingsOffline` (TAQ-135) unpublishes any public listing that is both published and
  held hidden, whoever wrote it (the marketplace list query filters on `is_published` only); docs that are not
  written again are cleaned once with `node scripts/backfill_hidden_unpublished.js --project <id>` (same
  guard and flags as above; it only sets `is_published: false`).
- **Property owner registry**: ids created before the registry are registered by `backend/scripts/backfill_property_owners.js` (dry run by default; production needs `--prod`, `BACKFILL_PROD_OK` and `--write`). The production run order is in `docs/PROPERTY_REGISTRY_BACKFILL.md`.
- **Maintenance requests** must carry `lease_id`, and that lease must link the request's
  `tenant_id`, `owner_id` and `agency_id` (empty on both sides when the lease has no agency).
  Only the lease's tenant or owner can create one.
- **Rent payments** (`createRentPaymentIntent`, `paymobWebhook`; TAQ-16): only the lease's tenant
  (role `Tenant`) can start a payment, and only for an `active` lease whose `end_date` has not
  passed. The amount is the lease's rent (monthly rent, or annual rent divided by 12); the client may
  omit it or repeat it, and any other value is `invalid-argument`. The call records
  `Transactions/<leaseId>_<YYYY-MM>` as `pending` and returns a Paymob checkout link; a second call
  for the same pending month returns the same link, a paid month is `already-exists`. Only the
  signed Paymob webhook writes `paid` / `failed`, issues the `Paid_Verified` invoice and notifies the
  tenant and owner. `processRentPayment` no longer exists. The gateway is off (`PAYMENTS_ENABLED`)
  until the keys are set; see `docs/SECURITY_SETUP.md`. Errors are clean codes: `unauthenticated`,
  `permission-denied`, `not-found`, `invalid-argument`, `failed-precondition`, `already-exists`,
  `aborted`, `unavailable`. `period` is an optional `YYYY-MM`, from 24 months back to next month
  (the default is the current UTC month). The record is claimed inside a Firestore transaction, so
  concurrent calls for one month start a single Paymob intention.
- **Investor**: browse, save and compare listings, market index, valuation and the AI features that
  are open to any signed-in user. It cannot publish listings and has no access to leases, tenants
  or maintenance. It is accepted at signup and never escalates: the profile document can only ever
  carry `Owner`, `Tenant` or `Investor`.
- **OCR and onboarding** (`document_ocr`, `onboarding` in the Gemini gateway) stay `Owner`,
  `AgencyAdmin`, `Admin` and `SuperAdmin`. Investors do not get them: both features exist to
  list and manage properties, which an Investor cannot do, and OCR processes identity and
  contract documents.
- **Where each lands**: `Admin` -> `/admin`, `SuperAdmin` -> `/super-admin` (it may also open
  `/admin`), `Investor` -> `/` (the marketplace). `/super-admin` stays SuperAdmin-only.
  `/investor-dashboard` no longer has a page (TAQ-460): it redirects to the owner's portfolio
  (`/owner?tab=portfolio`), where the Owner portal's role gate applies.
  `/financial-dashboard` has no page either (TAQ-546): an Owner goes to `/owner?tab=financials`,
  other roles to their home, and a visitor to sign-in.

## Creating the test users

`backend/seed.js` creates users with roles. Two sets:

- Default set (`DEMO_USERS`): `agency@test.com`, `owner@test.com`, `tenant@test.com`. One password
  from `SEED_DEMO_PASSWORD`.
- `--set tashilaqar-test` (TAQ-91): the seven accounts above on `test.tashilaqar.com`. Each
  password comes from its own variable: `SEED_PW_VISITOR`, `SEED_PW_TENANT`, `SEED_PW_OWNER`,
  `SEED_PW_AGENCY`, `SEED_PW_INVESTOR`, `SEED_PW_ADMIN`, `SEED_PW_SUPERADMIN` (at least 8
  characters, never argv). Emulators and `demo-*` projects may leave them unset (random passwords
  are generated and printed). The visitor gets an Auth user with no claim and no role.

Safety: the test set runs only against emulators, `demo-*` projects, or `tashil-aqar-dev` with
`--allow-live-project`. The production project is read from the `prod` alias in `.firebaserc` at
runtime and always refused. Seeded documents carry `demo_seed: true`. Existing accounts keep their
password unless `--reset-passwords` is passed; nothing is deleted.

```bash
# Emulator
firebase emulators:exec --only firestore,auth --project demo-tashil-dev 'node seed.js --set tashilaqar-test'

# Dev (Application Default Credentials for dev; set all seven SEED_PW_* variables first)
node seed.js --set tashilaqar-test --project tashil-aqar-dev --allow-live-project
```

Passwords exist only in Secret Manager or the shell environment. Do not write them to the repo.

## Firestore rules budget (TAQ-101)

A request may evaluate at most 1000 rule expressions, and the full listing check (`listingShapeOk`:
sizes, contact filter, image references, localized maps) of a large listing uses most of them. So:

- A SuperAdmin edit of an existing `/Properties` doc validates only the keys that changed
  (`listingEditOk`, from `diff().affectedKeys()`), not the whole doc. Admin and SuperAdmin
  visibility changes (`is_published`, `moderation_hidden`) take the moderation path first.
  Admin still cannot edit content, only verify and moderate.
- The full check runs once, on a SuperAdmin create. A create also needs the owner's private doc at
  `Users/{owner_id}/properties/{id}` and is refused while `PropertyModeration/{id}` says hidden.
- `backend/test/admin_investor_rules.test.js` holds a maximum-size listing fixture (every text at its
  cap, 30 amenities per language, 20 images). Any rule change must keep its create and edit tests green;
  a budget overrun shows as `maximum of 1000 expressions` in the emulator log.
- TAQ-103/104: edits also validate `agencyNames` (ar/en/hi map, strings up to 200 chars, contact-free),
  `agencyPhone` (phone characters, 30 at most), `agency_id` (id characters) and keep `titles` present;
  an image ref with a space inside a list element is rejected. A create that is live (`is_published`
  true) needs the owner's private doc to be published (`isPublished`) and available (`rentalStatus`).
- Measured headroom (SuperAdmin create, largest fixture): about 50-80 expressions of the 1000 left
  (dev before TAQ-103 had under 27 on the largest fixture). One edit that rewrites every text field,
  all images and every scalar in a single update is still over budget; split it, or edit the fields
  you need. The emulator log must show no `maximum of 1000 expressions` message during `npm test`.
- `createRentPaymentIntent` rejects a `period` earlier than the lease's start month (`startDate`,
  `start_date`, `leaseStartDate` or `lease_start_date`) or later than its end month; a lease with no
  readable dates keeps the 24-month window.

## Follow-ups

- The Admin dashboard covers listings moderation and read-only users and agencies. There is no
  Reports feature or collection in the app yet, so "handle reports" has nothing to act on; add it
  with the reports feature. Maintenance escalation is enforced in `firestore.rules` and tested,
  but has no screen in `/admin` yet.
- `/fast-onboarding` is still limited to `Owner` and `AgencyAdmin` in the Flutter route table (as
  before TAQ-91). The gateway already accepts `Admin` and `SuperAdmin` for onboarding and OCR.
- Online payment is wired to Paymob (UAE) but switched off until the keys exist; Egyptian leases
  cannot be paid online yet (the gateway is the UAE one).
- App Check for dev: register a dev reCAPTCHA Enterprise site key before turning on `ENFORCE_APP_CHECK` in
  dev, as described in `docs/SECURITY_SETUP.md`.
- Mobile: add an Android and an iOS app to `tashil-aqar-dev` and extend
  `firebase_options_dev.dart` before building dev mobile apps.
