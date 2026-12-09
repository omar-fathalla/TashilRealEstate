# Account deletion: data-removal map (TAQ-347)

What `deleteMyAccount` (`backend/account_deletion.js`) does to every collection and Storage path.
The public text is `account_deletion_en.md` / `account_deletion_ar.md` (page `/delete-account`) and
the Privacy Policy sections 9 and 10. Keep all of them in step with this table.

**Pseudonym:** `deleted_<first 24 hex of sha256("tashil-deleted-account|" + uid)>`. One-way, matches
no Auth user, so no rule ever grants it access. The same uid always gets the same pseudonym.

## Order of checks (nothing is changed until all pass)

1. Signed in with a non-revoked ID token (`requireFreshAuth`) and `confirm: true`.
2. The sign-in is at most 5 minutes old (`auth_time`). The app re-authenticates, then refreshes the token.
3. **Protected account** → `permission-denied`, reason `account_protected`, audit `account_deletion_refused`:
   Auth email domain `test.tashilaqar.com`, `test.com`, `tashil.com`, `tashil.ae`; an address in the
   `PROTECTED_ACCOUNT_EMAILS` environment value (comma separated); role `Admin` or `SuperAdmin`;
   `Users/{uid}` flags `is_demo`, `is_test`, `protected_from_deletion`; claims `demo`, `protected_from_deletion`.
4. **Blockers** → `failed-precondition`, with the reason: `open_leases` (a lease as owner or tenant in
   `pending_tenant_approval` or `active`), `active_mandates` (`PropertyMandates` owned by the user, status
   `active`), `agency_admin` (role `AgencyAdmin`: the agency must be closed with support).

## Map

| Where | Action | Why | Kept for |
|---|---|---|---|
| Firebase Auth user (email, phone, Google, Apple links) | **Deleted**, refresh tokens revoked first | Right to erasure; re-login must fail | not kept |
| `Users/{uid}` and subcollections `properties`, `favorites`, `notifications` | **Deleted** (`recursiveDelete`) | Profile, ID and bank details, private listing silo | not kept |
| `Properties/{id}` where `owner_id` is the user (public listing) | **Deleted** | Listing is personal to the owner | not kept |
| Storage `users/{uid}/**` and `public/listings/{uid}/**` | **Deleted** | Uploaded documents, photos, videos | not kept |
| `PropertyLeaseLocks` where `owner_id` is the user | **Deleted** | Only exists for an open lease, which blocks deletion | not kept |
| `ViewingRequests` where `requester_id` or `owner_id` is the user | **Deleted** | Pre-contract enquiries | not kept |
| `RentalApplications` where `applicant_id` or `owner_id` is the user | **Deleted** | Pre-contract applications | not kept |
| `Leases` with `owner_id` = user and `status` = `draft` | **Deleted** | Never sent; no counterparty | not kept |
| `AgencyApplications/{uid}`, `AgencyAgents/{uid}` | **Deleted** | Agency membership data | not kept |
| `AgencyInvites` where `email` is the user's email | **Deleted** | Invitations to the address | not kept |
| `AiRateLimits` `uid_{uid}`, `team_invite_{uid}`, `req_viewing_{uid}`, `req_application_{uid}` | **Deleted** | Usage counters | not kept |
| `Leases` (other statuses) where `owner_id`, `tenant_id` or `created_by` is the user | **Anonymised**: uid → pseudonym; owner/tenant name, phone, email, ID, bank and payout keys removed; `detached_at` set | Contract record for the other party and the law | 7 years after the lease ends |
| `Invoices` (`tenant_id`, `owner_id`) | **Anonymised** (same rules) | Accounting and tax | 7 years |
| `Transactions` (`tenant_id`, `owner_id`) | **Anonymised**; `auditTrail[].by` equal to the uid → pseudonym | Payment record | 7 years |
| `Maintenance` (`tenant_id`, `owner_id`) | **Anonymised**; tenant photo keys removed | Record of work on the property | 7 years |
| `RentRowStates` (`owner_id`) | **Anonymised** | Rent collection history | 7 years |
| `PropertyOwners/{propertyId}` (`owner_id`) | **Anonymised** (id stays reserved) | Stops another user claiming the id | as long as the id exists |
| `PaymentSessions` | **Kept as is** | No personal data (gateway order and links only), server-only | gateway session life |
| `PropertyModeration` | **Kept as is** | No personal data (hold flags per property id) | as long as the id exists |
| `Telemetry_Crashes` (`uid`, when the reporter was signed in) | **Anonymised** (uid → pseudonym); the technical message and stack stay | Fixing bugs | as long as needed to fix problems (Privacy Policy section 10) |
| `AuditLog` | **Kept**; this deletion writes `account_deleted` with the pseudonym, the role and counts only, no uid, email, name or phone | Security accountability | 365 days, then purged daily by `purgeExpiredAuditLog` |
| Paymob (processor) | Not under our control | Its own legal duties | its policy |

## Idempotency and re-login

- Each step selects by the uid; a step that already ran finds nothing (anonymised docs hold the pseudonym).
- The Auth user is deleted last. If a call stops half way the user still exists and calls again to resume.
  A call for an account that is already gone returns `{ success: true, alreadyDeleted: true }`.
- One `account_deleted` audit entry is written, after `deleteUser`.
- After deletion the old password, provider links and ID tokens fail (tested). The app's email sign-in no
  longer creates an account when the sign-in fails (the old auto-register fallback was removed), so a
  deleted account is never silently recreated.

## Known limits (follow-ups)

- **Retention purge (TAQ-355).** The daily `purgeExpiredLeaseRecords` (03:45 Cairo) deletes a lease, and its
  `Invoices` and `Transactions` (`leaseId`) and `Maintenance` and `RentRowStates` (`lease_id`), once the lease
  `end_date` is more than 7 years ago. It also covers records of people who never deleted their account. Leases
  still `draft`, `pending_tenant_approval` or `active` are never touched. It is a dry run (count, log and one
  `retention_purge_dry_run` audit entry, nothing deleted) unless the function env var `RETENTION_PURGE_MODE=execute`
  is set for that project. A real run writes a `retention_purge` entry with counts only. Each run handles at most
  200 leases, oldest first. Execute mode is off on every project until Mohamed turns it on.
- **AgencyAdmin accounts** stay support-only (decision under t123u, 9 Dec 2026): the agency is closed with support
  (its agents and listings moved or removed), the role is then changed, and the person can delete the account in
  the app. No self-service path for AgencyAdmin is added.
- Free text typed into leases, maintenance requests or applications is kept as written in the retained records.
- An `AgencyAdmin` cannot delete the account in the app; support closes the agency first.
- A phone-only user must sign in again with the SMS code (within 5 minutes) before deleting.
