# Security setup

## App Check

The callables `sendRentalReminder`, `generateRentalInvoiceReceipt`, and `setUserRole` can
require a valid Firebase App Check token. Enforcement is **off by default** because the web
build ships without a reCAPTCHA site key yet; turning it on before a key ships would block every
web user. Sign-in and role checks apply whether or not App Check is enforced.

### What is needed to turn it on

1. **Web: a reCAPTCHA Enterprise site key** for the production web domains (for example
   `tashilaqar.com` and the Firebase Hosting domains). Register the web app in Firebase console
   > App Check with the **reCAPTCHA Enterprise** provider and that key. The app uses
   `ReCaptchaEnterpriseProvider`; a reCAPTCHA v3 provider cannot attest with an Enterprise key.
   Any secret stays in the Firebase / Google Cloud consoles and never goes into this repo. The
   site key is public, but it is passed at build time rather than committed.
2. **iOS**: the app `com.tashil.realestate` (Team ID `TX5G7GZL6T`) is registered for **App
   Attest** in App Check. The app activates `AppleAppAttestWithDeviceCheckFallbackProvider`
   (App Attest, with DeviceCheck on devices that lack it). DeviceCheck is **not** registered in
   the console, so those devices stay unverified until it is. `ios/Runner/Runner.entitlements`
   (Release and Profile) sets `com.apple.developer.devicecheck.appattest-environment` to
   `production`; `ios/Runner/RunnerDebug.entitlements` (Debug) sets it to `development`.
   Enable the App Attest capability on the App ID `com.tashil.realestate` in the Apple
   developer account if it is not already on, or signing fails.
3. **Android**: the app activates `AndroidPlayIntegrityProvider`. Play Integrity is registered
   only for the Firebase app `ae.tashilaqar.app`
   (`1:534001947779:android:6ae6cd3ce53bcb8e7ff7b6`). Since TAQ-499 the prod flavor builds as
   `ae.tashilaqar.app` and a prod release is signed with the upload key from the gitignored
   `android/key.properties` (`tool/build_android_prod.sh`). Play Integrity verifies once the app is
   installed from Google Play and the Play App Signing SHA-256 is added to that Firebase app.
4. **Debug builds** use the App Check debug providers on every platform.
5. **Build with the site key**. Release builds need the define only for web; mobile builds
   ignore it:

   ```bash
   tool/build_web.sh --release --dart-define=RECAPTCHA_SITE_KEY=<site key>   # in frontend/
   tool/build_ios_prod.sh   # not `flutter build ipa`, which ships the test tools (TAQ-545)
   flutter build appbundle --release
   ```

   Get `<site key>` with `node backend/scripts/app_check_site_key.js --project <project id>`
   (TAQ-170; see docs/DEV_ENVIRONMENT.md). It reads the key App Check has registered for the
   web app and fails if there isn't one.

   Without the define, release web builds skip App Check instead of sending tokens made
   with an invalid key.

   The hosting CSP (`firebase.json`, report-only today) already allows what reCAPTCHA
   Enterprise loads (TAQ-155): `https://www.google.com/recaptcha/` and
   `https://www.gstatic.com/recaptcha/` for the script, `https://www.google.com/recaptcha/` and
   `https://recaptcha.google.com/recaptcha/` for its frames, and `https://www.google.com/recaptcha/`
   for its network calls, plus `https://www.recaptcha.net/recaptcha/` as the fallback host Google
   uses where `google.com` is unreachable. `recaptchaenterprise.googleapis.com` is not listed: the
   browser never calls it (assessments are server side). Check the CSP report for violations
   from a release web build with the real key before enforcing the CSP.
   Browsers send those reports to `/csp-report`, which Hosting rewrites to the `cspReport`
   function (TAQ-171). It logs one `csp_violation` line per report, with the directive, the
   blocked origin and path, and the page path, and stores nothing. Read the reports in Cloud
   Logging (`jsonPayload.message="csp_violation"`). Deploy functions with or before hosting,
   because the rewrite needs the function to exist.
6. **Check the metrics** in Firebase console > App Check > APIs: most callable requests
   should be "verified" before enforcing.
7. **Enable enforcement for the callables** by setting `ENFORCE_APP_CHECK=true` for the
   production deploy, for example in `backend/.env.<production project id>`:

   ```bash
   ENFORCE_APP_CHECK=true
   ```

   Then redeploy the functions. Any other value, or no value, keeps enforcement off.

Firestore and Storage App Check enforcement are separate switches in the Firebase console
and are not affected by `ENFORCE_APP_CHECK`.

## Public listings (`firestore.rules`, TAQ-131)

- A visitor can `get` a `/Properties` doc only when it is published and `moderation_hidden` is
  neither `true` nor `'true'`. Owners, their agency and platform staff can always read it.
- List queries check `is_published` only. Rules are not filters: also testing `moderation_hidden`
  would refuse the marketplace query (`is_published == true`), and adding a
  `moderation_hidden == false` filter would drop public docs that lack the field. No write can make
  a doc both published and hidden instead: a SuperAdmin create with both is refused, Admin and
  SuperAdmin visibility changes can only set `is_published` to false, and the sync trigger sets
  `is_published = !moderation_hidden`.

## Listing photos (`storage.rules`)

Photos live under `public/listings/{ownerUid}/{propertyId}/{fileName}`.

- The owner, a SuperAdmin and an Admin can always read and list them.
- Anyone else can read a photo only while `/Properties/{propertyId}` exists, has
  `is_published == true`, `status == 'vacant'` and `moderation_hidden` neither `true` nor the
  string `'true'`, and has `owner_id == ownerUid`. `firestore.rules` treats the string the same
  way (TAQ-131).
  Unpublished, rented, moderation-hidden and deleted listings are refused. The rule costs one
  Firestore read (Storage rules allow two per evaluation).
- Owners cannot upload or replace photos while `PropertyModeration/{propertyId}` has
  `hidden: true`, and `firestore.rules` stops them adding new `imageUrls` / `image` refs to
  `Users/{ownerUid}/properties/{propertyId}` for as long. They can still delete photos and
  remove refs; SuperAdmin and Admin can delete photos for moderation.
- Public listings store Storage photos as tokenless `...?alt=media` URLs: the sanitizer drops
  `&token=` and `firestore.rules` rejects it, so every download goes through these rules.
- Download URLs with `&token=` are bearer links: Cloud Storage serves them without evaluating
  the rules. A token URL handed out while a listing was live keeps working after it goes
  offline unless the token is replaced. The `revokePhotoTokensOnOffline` function
  (`backend/listing_photos.js`, TAQ-109) watches `Properties/{propertyId}`: when a listing stops
  being live by the same check as `listingLive` (unpublished, rented, made unavailable, held by
  moderation, deleted, or handed to another owner) it replaces the `firebaseStorageDownloadTokens`
  of every object under `public/listings/{owner}/{propertyId}/` that has one, and it does so again
  when the listing goes live. The replacement is a single fresh token, which drops the old ones in
  Cloud Storage. The Storage emulator appends instead of replacing, so the emulator test checks
  what is written, not that an old link stops working. The function's service account needs
  `storage.objects.update` on the default bucket (`tashil-functions` has Storage Object Admin there;
  see "Functions runtime service account"). A listing
  that was offline when this function was deployed keeps any token issued earlier until its next
  change of state; revoke those once in the console if needed.
  When a live listing changes owner, the tokens under the old owner's folder and under the new
  owner's folder for that property id are both replaced (TAQ-139), so a link the new owner (or
  anyone holding one for that path) had before the handover does not survive it.
  Tokenless downloads, `getDownloadURL()` and `getMetadata()` all go through the rules.
- The deployed project needs the Storage service agent to have Firestore read access for
  cross-service rules (the console prompts for it on the first rules deploy).

## Visitor rate limits (`geminiGenerate`)

Signed-out visitors may use the public AI features under a per-IP limit (10 calls a minute,
60 a day) and a shared ceiling of 3000 visitor calls a day. Counters live in the server-only
`AiRateLimits` collection; a visitor's bucket id is an HMAC of the IP, never the IP itself.

### Which IP is used

A client can put anything in `X-Forwarded-For`; each proxy only **appends** the address it
received the request from. The function therefore takes the entry `VISITOR_IP_TRUSTED_HOPS`
places from the right (default `1`) and ignores everything to its left. Express's `req.ip` is
not used, because under `trust proxy` it is the left-most, client-chosen entry. With too few
entries, or a malformed one, the TCP peer address is used.

- `1` assumes the callable is reached on its own `cloudfunctions.net` / `run.app` URL and that
  Google's front end appends the caller's IP as the last entry.
- Set `VISITOR_IP_TRUSTED_HOPS=2` (for example in `backend/.env.<project id>`) if an external
  Application Load Balancer or another trusted proxy appends one more entry after the client's.

Behind Firebase Hosting: the app calls the callable on its `cloudfunctions.net` URL, not through
a Hosting rewrite, so the default `1` applies and `firebase.json` has no function rewrite. If a
Hosting `rewrites` rule to the function is ever added, Hosting's own proxy sits in front of
Google's front end and the chain can be longer; do not guess. Deploy it to a non-prod project,
send `X-Forwarded-For: 10.9.9.9` with a known source IP, read `ipSource` and the new `ip_…`
document, and set `VISITOR_IP_TRUSTED_HOPS` to the position (from the right) of your own IP
before sending any production traffic through that route.

Local emulator: the Functions emulator has no front end that appends the caller, so every
`X-Forwarded-For` entry would be client-written. When `FUNCTIONS_EMULATOR=true` the header is
ignored and the TCP peer is used (`ipSource: "socket"`), so all local calls share one bucket and
a forged header cannot pick its own. This is covered by `backend/test/gemini_gateway.test.js`.
A local probe script that needs one bucket per simulated visitor can start the emulator with
`VISITOR_IP_EMULATOR_TRUST_XFF=true` (for example in `backend/.env.local`), which trusts the
last `X-Forwarded-For` entry again, or send each simulated visitor from a different source
address. The switch is read only when `FUNCTIONS_EMULATOR` is exactly `true`, so it never
changes a deployed function (tested in `backend/test/gemini_gateway.test.js`). Never set it on
dev or prod anyway: keep it out of `backend/.env`, every `backend/.env.<project id>` and the
function's runtime environment (`backend/test/project_config.test.js` fails if a committed env
file names it).
The emulator therefore cannot show the per-network behaviour in step 5 below; that needs a deploy.

### Verify on a non-prod deploy before production

Use a Firebase project you own that is **not** `tashil-proptech-os`.

1. Give it a placeholder key; quota is counted before Gemini is called, so a dummy value is
   enough (Gemini then answers "AI is not configured"):

   ```bash
   firebase functions:secrets:set GEMINI_API_KEY --project <staging project>
   firebase deploy --only functions:geminiGenerate --project <staging project>
   ```

2. Signed out, call it 11 times with a forged header that changes every time:

   ```bash
   URL=https://us-central1-<staging project>.cloudfunctions.net/geminiGenerate
   for i in $(seq 1 11); do
     curl -s -X POST "$URL" -H 'Content-Type: application/json' -H "X-Forwarded-For: 10.0.0.$i" \
       -d '{"data":{"feature":"valuation","request":{"contents":[{"parts":[{"text":"ping"}]}]}}}'
     echo
   done
   ```

   Calls 1-10 return `FAILED_PRECONDITION` (or an answer with a real key); call 11 must return
   `RESOURCE_EXHAUSTED`. If it does not, the forged header is being trusted: fix the hop count.
3. In Firestore, `AiRateLimits` must hold exactly one new `ip_…` document (minute count 10).
4. `firebase functions:log --only geminiGenerate --project <staging project>` must show
   `ipSource: "x-forwarded-for"`. If every call says `socket`, the platform is not adding the
   header the way this assumes; stop and investigate.
5. From a second network (for example a phone hotspot) one call must succeed and create a
   second `ip_…` document. If it is rejected instead, every visitor shares one bucket (the hop
   count is too high, or a proxy IP is being counted).

## Gemini model (`geminiGenerate`)

The model is chosen on the server, never by the client. `GEMINI_MODEL` is a string param
(default `gemini-3.5-flash`); set it in `backend/.env` (or a per-project
`backend/.env.<project id>`) and redeploy
`functions:geminiGenerate`. Allowed: `gemini-3.5-flash`, `gemini-3.8-flash`,
`gemini-flash-latest`, `gemini-flash-lite-latest`; any other value falls back to the default.
Retired names the app still sends (all `gemini-2.x`, `gemini-1.5-flash`, `gemini-3.8-pro`, and
similar) run on the configured model. An upstream 404 is logged at error level with the model
name only and returned to the caller as the usual unavailable error. Details and steps are in
`docs/DEV_ENVIRONMENT.md`.

Thinking is also capped on the server. `GEMINI_THINKING_BUDGET` (int param, default `0`) is
added to every request as `generationConfig.thinkingConfig.thinkingBudget`; `-1` sends none; the
client's own `thinkingConfig` is always dropped. `maxOutputTokens` from the client is clamped to
1024-4096, so thinking tokens cannot use up a small limit and cut the answer off. See
`docs/DEV_ENVIRONMENT.md`.

## Committed function params (`backend/.env`)

`backend/.env` is tracked on purpose so non-interactive deploys have a value for every
`defineString`/`defineInt` param. It holds `GEMINI_MODEL`, `GEMINI_THINKING_BUDGET`, `GEMINI_ADVISOR_MODEL` and `GEMINI_ADVISOR_THINKING_LEVEL` only.
It must never hold a secret: `GEMINI_API_KEY` stays in Secret Manager. Git ignores the repo-root
`/.env` and `/.secret*` (anchored with a leading slash, because a bare `.env` pattern would also
ignore `backend/.env`), `backend/.secret*.json` and `backend/.env.*` (per-project override files such
as `backend/.env.<project id>` stay local and are never committed; `backend/.env` and `*.example`
templates are not matched), plus `.secret.local`, `.secret.*.local` and `.env*.local` anywhere.
`npm test` in `backend/` fails if `backend/.env` is missing a param, holds an undeclared name or a
credential-looking value, is ignored by git, or is not tracked.
`check:client-keys` scans only `frontend/lib` and `frontend/web`, so it does not read this file.

## Client AI key check

`npm test` (in `backend/`) fails if `frontend/lib` or `frontend/web` holds a Gemini key, a base64
form of one, or a direct Gemini/Vertex URL. Before shipping a web build, scan the compiled output
too; only the public Firebase `apiKey` values from `firebase_options.dart` may appear in it. The build
scan also reads the gzip (`.gz`) and Brotli (`.br`) copies of those files (TAQ-86):

```bash
cd frontend && tool/build_web.sh --release
cd ../backend && npm run check:client-keys:build
```

## Functions runtime service account (TAQ-177)

`backend/runtime_options.js` makes every function run as `tashil-functions@<project>.iam.gserviceaccount.com`
instead of the default compute account, which has Editor. The email is built from the
`GCLOUD_PROJECT` the Firebase CLI sets when it loads the code for a deploy (the CLI does not expand
the `name@` shorthand when it grants secret access). The CLI also uses that account for the
Eventarc triggers and as the Cloud Scheduler OIDC identity. **Create the account and its roles in a project
before deploying this code there**, or the deploy fails:

```sh
P=<project>; SA=tashil-functions@$P.iam.gserviceaccount.com
gcloud iam service-accounts create tashil-functions --project $P --display-name "Tashil Cloud Functions runtime (TAQ-177)"
for R in datastore.user firebaseauth.admin logging.logWriter monitoring.metricWriter run.invoker eventarc.eventReceiver; do
  gcloud projects add-iam-policy-binding $P --project $P --member serviceAccount:$SA --role roles/$R --condition=None
done
gcloud storage buckets add-iam-policy-binding gs://$P.firebasestorage.app --project $P --member serviceAccount:$SA --role roles/storage.objectAdmin
gcloud secrets add-iam-policy-binding GEMINI_API_KEY --project $P --member serviceAccount:$SA --role roles/secretmanager.secretAccessor
N=$(gcloud projects describe $P --format="value(projectNumber)")
# The deployer may act as the account; the Pub/Sub and Scheduler service agents mint its OIDC tokens.
gcloud iam service-accounts add-iam-policy-binding $SA --project $P --member user:<deployer email> --role roles/iam.serviceAccountUser
for A in gcp-sa-pubsub gcp-sa-cloudscheduler; do
  gcloud iam service-accounts add-iam-policy-binding $SA --project $P --member serviceAccount:service-$N@$A.iam.gserviceaccount.com --role roles/iam.serviceAccountTokenCreator
done
```

Why each role: Firestore reads and writes (`datastore.user`); custom claims, token revocation and
user lookups (`firebaseauth.admin`); the photo-token rotation on the default bucket
(`storage.objectAdmin`, bucket only); `GEMINI_API_KEY` (accessor on that secret only); logs and
metrics; and invoking the Cloud Run services behind the Firestore triggers and the two schedules
(`run.invoker`, `eventarc.eventReceiver`). On the account itself (not the project), the deployer needs
`iam.serviceAccountUser` to deploy functions that run as it, and the Pub/Sub and Cloud Scheduler
service agents need `iam.serviceAccountTokenCreator` to sign the OIDC tokens for trigger pushes
and schedules. The Eventarc service agent needs nothing extra. When `PAYMENTS_ENABLED=true`, also grant the accessor
role on each `PAYMOB_*` secret. Keep Editor on the default compute account until every function in
the project has been redeployed with this code; removing it is a separate step.

## Paymob rent payments (TAQ-16)

Rent is paid through Paymob Unified Checkout (UAE). The app never decides that a payment happened:

1. `createRentPaymentIntent` (callable, the lease's tenant only) loads the lease, takes the amount
   from it, writes `Transactions/{leaseId}_{YYYY-MM}` as `pending`, asks Paymob for an intention
   and returns the checkout URL. The checkout URL (it carries the intention's client secret) is
   kept in `PaymentSessions/{paymobOrderId}`, which no client can read.
2. `paymobWebhook` (HTTPS) receives Paymob's "Transaction Processed" callback. It verifies the
   `hmac` query parameter (HMAC-SHA512 over the 20 documented fields, with `PAYMOB_HMAC_SECRET`),
   finds the payment by the Paymob order id the server stored (not by anything in the body's
   references), checks amount and currency, and only then sets `paid`, issues the `Paid_Verified`
   invoice and notifies the tenant and the owner. Replays and duplicate captures change nothing.
   Failed callbacks set `failed` (a later success on the same order still pays it). Refunds and
   voids are logged for manual review and do not change the payment.
3. Clients cannot write `Transactions` or read `PaymentSessions` (`firestore.rules`).

### Turning it on

The gateway is off: `PAYMENTS_ENABLED` is unset (the default is off). While off, the callable answers
`failed-precondition` and the webhook answers `503`, and deploys do not bind the Paymob secrets, so a
missing secret cannot block a deploy. To enable it for a project:

```
firebase functions:secrets:set PAYMOB_SECRET_KEY --project <project>
firebase functions:secrets:set PAYMOB_PUBLIC_KEY --project <project>
firebase functions:secrets:set PAYMOB_HMAC_SECRET --project <project>
firebase functions:secrets:set PAYMOB_INTEGRATION_ID --project <project>
```

Then, in the git-ignored `backend/.env.<project id>`, set `PAYMENTS_ENABLED=true` and
`PAYMOB_NOTIFICATION_URL=<the deployed paymobWebhook HTTPS URL>`; optional:
`PAYMOB_REDIRECT_URL`, `PAYMOB_BASE_URL` (default `https://uae.paymob.com`),
`PAYMOB_CHECKOUT_URL` (default `https://uae.checkout.paymob.com`), `PAYMOB_CURRENCY` (default
`AED`). In the Paymob dashboard set the integration's transaction processed callback to the same
URL. Use Paymob's test keys on dev and live keys only on prod. Never put any of these keys in
`backend/.env` or anywhere in the repo (`backend/test/project_config.test.js` fails if a tracked
file names them).

Before the first live payment, run a sandbox payment end to end: Paymob's docs do not say how a
`null` field is written into the signed string, and the code treats it as empty (as PHP and
JavaScript's `join` do). A sandbox callback with a wrong-signature result would show it at once.

Deploying this change also stops exporting `processRentPayment`, so the deploy deletes it. A
non-interactive deploy needs `firebase deploy --only functions --force` to confirm the deletion;
run that on dev first and on prod only with Mohamed's approval. Nothing in the app calls the old
function.

### Payment split and manual payments (TAQ-16)

- The platform and agency percentages come from `Settings/payment_split` (`platform_percent`,
  `agency_percent`; the owner gets the rest). Only SuperAdmin can read or write it (rules), the
  functions read it server-side when a payment is created, and the client never sends one. With no
  document the split is 2 / 8 / 90; an invalid document stops payments (`split_invalid`) instead of
  guessing. A payment keeps the split it was created with.
- `recordManualPayment` lets the lease's owner, its managing agency or a SuperAdmin record cash
  or bank-transfer rent (method, reference, paid-on date). It settles the month the same way the
  webhook does (invoice `Paid_Recorded`, receipt and owner notifications) and writes an `auditTrail`
  entry on the transaction. No split is deducted because the money did not pass through the platform.

## Roles and custom claims (TAQ-23, TAQ-27)

Firestore rules and the callables trust the `role` (and `agency_id`) custom claim. Only for a
user with no role claim do the rules read `Users/{uid}`, and then they accept just the
self-service roles (Owner, Tenant, Investor) from it.

- **Self-service roles.** The `mirrorSelfServiceRole` trigger copies a profile's first
  self-service role into the claim. It never replaces an existing role claim and never revokes
  the session; the claim arrives with the user's next token refresh. Existing users get it from
  a one-off backfill, run on each project once the trigger is deployed:

  ```bash
  cd backend
  node scripts/role_claims.js --project <project id> --backfill-self-service          # dry run
  node scripts/role_claims.js --project <project id> --backfill-self-service --apply
  ```

  Once the backfill has run on prod and an hour has passed (every ID token renewed), the
  `profileRole()` fallback can be removed from `firestore.rules` in its own change. That ends
  the per-request profile read.
- **Elevated roles** (Admin, AgencyAdmin) come only from the `setUserRole` callable, which a
  SuperAdmin calls. That callable never grants or removes SuperAdmin and never changes the
  caller's own role (TAQ-186): SuperAdmin is set only from a trusted machine with
  `scripts/role_claims.js`. It revokes the user's refresh tokens when the role or
  agency changes (TAQ-148). Run `node scripts/role_claims.js --project <project id>` for a
  read-only audit of profiles whose role and claim disagree.
- **The first SuperAdmin** is made once per project from a trusted machine with Admin
  credentials. The script refuses if any account already has the SuperAdmin claim:

  ```bash
  cd backend
  node scripts/role_claims.js --project <project id> --bootstrap-superadmin <uid>          # dry run
  node scripts/role_claims.js --project <project id> --bootstrap-superadmin <uid> --apply
  ```

  The account then signs in again to pick up the claim.

## SuperAdmin two-step verification (TAQ-25)

The same switch also covers the platform **Admin** role (TAQ-185): the enrolment button is in the `/admin`
header, and `--require-mfa` accepts an Admin account too.

Off by default. Nothing changes for any account until its SuperAdmin turns it on.

- The switch is a per-account custom claim, `mfa_required`. While it is set on a SuperAdmin,
  `firestore.rules`, `storage.rules` and every callable (`requireRole`) treat that account as
  SuperAdmin only when its ID token shows a second factor
  (`firebase.sign_in_second_factor`). Without one, a callable refuses with
  `permission-denied` and `details.reason == "mfa_required"`. Triggers and other server-side
  lookups don't depend on the claim.
- The app supports an authenticator app (TOTP). Sign-in asks for the 6-digit code whenever the
  account has one enrolled. A SuperAdmin adds one from the dashboard header (the shield icon).

Turning it on (by the account's owner, once per project):

1. In the Firebase console, open Authentication → Sign-in method → Multi-factor authentication.
   That requires Identity Platform. Turn on TOTP there.
2. Sign in to the app as the SuperAdmin and enrol an authenticator app from the dashboard.
3. Run `node backend/scripts/role_claims.js --project <id> --require-mfa <uid>` as a dry run, then
   again with `--apply`. The script refuses an account that isn't a SuperAdmin or has no enrolled
   factor. It also revokes refresh tokens, so the next sign-in uses the second factor.

To turn it off (for example, a lost phone), run `--clear-mfa <uid> --apply`. That removes the
claim without signing anyone out. The enrolled factor itself can then be removed with the
Admin SDK or in the console.

## Audit log (TAQ-193)

`AuditLog/{id}` is a trail of SuperAdmin-level changes. Only the Admin SDK writes it; no client can,
and only a SuperAdmin can read it. It records:

- every role assignment through `applyUserRole` (the `setUserRole` callable, `role_claims.js` and agency approval)
- agency application approvals and rejections
- `--require-mfa` and `--clear-mfa`
- writes to `Settings/*`, through the `auditSettingsChange` trigger

Entries hold uids, roles and small non-personal details only. Each one keeps for a year:
`expire_at` is `created_at` plus 365 days. The `purgeExpiredAuditLog` job deletes expired entries
every day at 03:30 Cairo time. You can also enable a Firestore TTL policy on `AuditLog.expire_at`;
that's optional, and the scheduled purge works without it. To turn it on for one project (TTL
deletes run within about a day of `expire_at`, and the purge job then finds nothing to do):

```bash
gcloud firestore fields ttls update expire_at --collection-group=AuditLog --enable-ttl --project=<project-id>
```

Check it with `gcloud firestore fields ttls list --project=<project-id>`. It is not in
`firestore.indexes.json`, so an indexes deploy never turns it on or off.

## Agency agents (TAQ-169)

`AgencyAgent` is agency staff. The role comes only from a custom claim, granted when the user
accepts an AgencyAdmin's invite and carrying the agency's `agency_id`. `setUserRole` never assigns it.

An agent can:

- read its agency's listings, leases, rent rows, mandates, viewing requests, rental applications
  and maintenance requests
- update maintenance progress
- answer viewing requests (`respondToViewingRequest`)
- work rent rows (`updateRentRow`), but not delete a row or send a legal notice
- send rent reminders
- use the Gemini `onboarding` feature

An agent can't:

- decide rental applications, create leases, record manual payments or issue receipts. Those stay
  with the AgencyAdmin.
- use any mandate callable or `document_ocr`
- read invoices, transactions or `Agencies/{id}/private` (payout details)
- delete anything

### Agency team invites (TAQ-169)

The AgencyAdmin calls `inviteAgencyAgent({email})`. That creates `AgencyInvites/{id}`, which
expires after 7 days. Limits: 20 open invites and 20 agents per agency, and 30 invites a day per
admin.

The invitee signs in with that same email, verified, then calls `acceptAgencyInvite({inviteId})`
or `declineAgencyInvite`. Accepting is refused when:

- the invitee's role isn't self-service. Any non-staff role, or none, is fine.
- the invitee is a party to an open lease or owns a managed property. This is the same check as
  an agency approval.

On accept, `applyUserRole` grants `AgencyAgent` with the agency's `agency_id`, which revokes the
user's tokens, and records `AgencyAgents/{uid}`. `removeAgencyAgent({uid})`, called by the
AgencyAdmin or a SuperAdmin, puts the user back on their earlier self-service role (Tenant if they
had none). Clients can't read or write `AgencyInvites` or `AgencyAgents`. Every invite, join,
revoke and removal is in the audit log.

`listAgencyStock()` (TAQ-197), for an AgencyAgent or AgencyAdmin with an `agency_id` claim,
returns the agency's own properties from its AgencyAdmin's private tree, published or not, for
the agent's read-only Properties tab. It returns only the fields a listing tile shows (titles,
location, type, rent, rooms, status); property value, tenant, contact, payout and photo fields stay
out. The rules for `Users/{uid}/properties` are unchanged.

**Known limit: a removed agent's current ID token (TAQ-200, same as TAQ-158).** Removing an agent
goes through `applyUserRole`, which revokes the agent's refresh tokens, so the app can't mint a new
ID token and every callable that uses `requireFreshAuth` refuses the old one at once. Firestore and
Storage rules can't check revocation, though. An ID token issued before the removal still says
`role: AgencyAgent` with the agency's `agency_id`, so until it expires (at most one hour) it can
still read what an agent reads: the agency's listings, leases, rent rows, mandates and requests.
It can't write any of them, since agents write almost nothing. There's no code change for this.
Closing the window would mean an extra `get()` on `AgencyAgents/{uid}` in every agency rule, plus
a Firestore lookup in storage.rules, for a one-hour window.
