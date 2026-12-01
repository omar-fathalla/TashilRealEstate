/**
 * TAQ-347: in-app account deletion (Google Play requires it).
 *
 *   deleteMyAccount   the signed-in user, who signed in within the last 5 minutes
 *
 * The caller re-authenticates in the app, then calls this with `{ confirm: true }`. The server
 * checks, in this order, and changes nothing until every check passes:
 *   1. a fresh, non-revoked ID token (requireFreshAuth) and a sign-in no older than 5 minutes;
 *   2. the account is not protected (demo, QA and test accounts, staff roles);
 *   3. nothing blocks it (an open lease, an active mandate, or an agency owner).
 * Then it removes or detaches the data (see the map in docs/legal/ACCOUNT_DELETION.md), deletes the
 * Firebase Auth user last, and writes one audit entry that holds only a one-way pseudonym.
 *
 * Idempotent: every step selects by the user's uid, and a step that already ran finds nothing. If a
 * call stops half way, the user (whose Auth user still exists) calls again and it resumes. A call
 * for an account that is already gone succeeds with `alreadyDeleted`.
 */
const crypto = require("crypto");
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const logger = require("firebase-functions/logger");
const { initializeApp, getApps } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { FieldValue, FieldPath, getFirestore } = require("firebase-admin/firestore");
const { getStorage } = require("firebase-admin/storage");

if (!getApps().length) initializeApp();

const { requireFreshAuth } = require("./authz");
const { appCheckEnforced } = require("./config");
const { writeAuditLog } = require("./audit_log");

const ENFORCE_APP_CHECK = appCheckEnforced();
const RECENT_LOGIN_SECONDS = 5 * 60;
const PAGE = 400;
const MAX_PAGES = 100;
const OPEN_LEASE_STATUSES = ["pending_tenant_approval", "active"];

// Demo, QA and test accounts are never deleted, whatever the caller sends. The match is on the
// verified Auth email domain (seed.js and DemoData use these), on the exact addresses in the
// PROTECTED_ACCOUNT_EMAILS environment value, and on flags the server sets on the profile or claims.
const PROTECTED_DOMAINS = ["test.tashilaqar.com", "test.com", "tashil.com", "tashil.ae"];
const STAFF_ROLES = ["Admin", "SuperAdmin"];

// Personal keys removed from the records that are kept. Lists name the known keys; the pattern also
// catches a tenant_/owner_ prefixed name, contact, ID or bank key a client wrote that no list knows.
const PII_MEDIA = ["photos", "images", "imageUrls", "attachments", "image", "evidence_urls"];
const PII_PAYOUT = ["payout_iban", "payoutIban", "payout_bank_name", "payoutBankName"];
const PII_SUFFIX = "(name|phone|mobile|email|contact|address|national|emirates|passport|id_?number|iban|bank)";
const sidePattern = (prefixes) => new RegExp(`^(${prefixes})_?${PII_SUFFIX}`, "i");
const TENANT_KEY = sidePattern("tenant|renter|applicant|requester");
const OWNER_KEY = sidePattern("owner|landlord|lessor");

const snake = (key) => key.replace(/([a-z0-9])([A-Z])/g, "$1_$2").toLowerCase();
const keysMatching = (data, pattern, extra = []) => [
  ...new Set([...Object.keys(data || {}).filter((k) => pattern.test(snake(k))), ...extra]),
];
/** Scrub rules for [detach]: a function of the doc data, returning the keys to drop. */
const tenantPii = (data) => keysMatching(data, TENANT_KEY);
/** A maintenance request also carries the photos the tenant took of their home. */
const tenantMaintenancePii = (data) => keysMatching(data, TENANT_KEY, PII_MEDIA);
const ownerPii = (data) => keysMatching(data, OWNER_KEY, PII_PAYOUT);

const deps = {
  now: () => Date.now(),
  /** Deletes every Storage object under [prefix]. Tests replace it. */
  deleteFiles: async (prefix) => {
    await getStorage().bucket().deleteFiles({ prefix, force: true });
  },
};

const opts = { enforceAppCheck: ENFORCE_APP_CHECK, maxInstances: 5, timeoutSeconds: 300, memory: "512MiB" };

/** A stable stand-in for a deleted uid. It matches no Auth user, so rules never grant it anything. */
function pseudonymOf(uid) {
  return `deleted_${crypto.createHash("sha256").update(`tashil-deleted-account|${uid}`).digest("hex").slice(0, 24)}`;
}

function protectedEmails() {
  return String(process.env.PROTECTED_ACCOUNT_EMAILS || "")
    .split(",")
    .map((s) => s.trim().toLowerCase())
    .filter(Boolean);
}

/** Why this account may not be deleted, or "". Checked before anything is changed. */
function protectedReason(user, profile, role, claims) {
  const email = String((user && user.email) || "").trim().toLowerCase();
  const domain = email.includes("@") ? email.split("@").pop() : "";
  if (email && protectedEmails().includes(email)) return "protected_email";
  if (domain && PROTECTED_DOMAINS.includes(domain)) return "protected_domain";
  if (STAFF_ROLES.includes(role)) return "staff_role";
  if (profile && (profile.is_demo === true || profile.is_test === true || profile.protected_from_deletion === true)) return "protected_profile";
  if (claims && (claims.demo === true || claims.protected_from_deletion === true)) return "protected_claim";
  return "";
}

/** Why deleting now would harm someone else, or "". */
async function blockerFor(db, uid, role) {
  if (role === "AgencyAdmin") return "agency_admin";
  const leases = db.collection("Leases");
  const [asOwner, asTenant, mandates] = await Promise.all([
    leases.where("owner_id", "==", uid).where("status", "in", OPEN_LEASE_STATUSES).limit(1).get(),
    leases.where("tenant_id", "==", uid).where("status", "in", OPEN_LEASE_STATUSES).limit(1).get(),
    db.collection("PropertyMandates").where("owner_id", "==", uid).where("status", "==", "active").limit(1).get(),
  ]);
  if (!asOwner.empty || !asTenant.empty) return "open_leases";
  if (!mandates.empty) return "active_mandates";
  return "";
}

/** Runs [step] over pages of [query] until none is left. The step must remove each doc from the query. */
async function eachPage(db, query, step) {
  let total = 0;
  for (let i = 0; i < MAX_PAGES; i++) {
    const snap = await query.limit(PAGE).get();
    if (snap.empty) break;
    const batch = db.batch();
    snap.docs.forEach((d) => step(batch, d));
    await batch.commit();
    total += snap.size;
    if (snap.size < PAGE) break;
  }
  return total;
}

const removeAll = (db, query) => eachPage(db, query, (batch, d) => batch.delete(d.ref));

/** Replaces the user's uid in [field] with the pseudonym and drops the personal fields listed. */
function detach(db, name, field, uid, pseudonym, scrub = null, extra = null) {
  return eachPage(db, db.collection(name).where(field, "==", uid), (batch, d) => {
    const update = { [field]: pseudonym, detached_at: FieldValue.serverTimestamp() };
    for (const key of scrub ? scrub(d.data()) : []) if (d.get(key) !== undefined) update[key] = FieldValue.delete();
    if (extra) Object.assign(update, extra(d.data()));
    batch.update(d.ref, update);
  });
}

/** Payment audit trails name the acting uid (`by`); the user's entries get the pseudonym. */
function trailExtra(uid, pseudonym) {
  return (data) => {
    if (!Array.isArray(data.auditTrail)) return {};
    return { auditTrail: data.auditTrail.map((e) => (e && e.by === uid ? { ...e, by: pseudonym } : e)) };
  };
}

async function removeAccountData(db, uid, email, pseudonym) {
  const counts = {};
  const userRef = db.collection("Users").doc(uid);

  // Listings: the public doc, the private silo, the id's moderation hold stays (it holds no personal
  // data and keeps the id from being reclaimed), the registry row is detached.
  const silo = await userRef.collection("properties").get();
  const listingIds = new Set(silo.docs.map((d) => d.id));
  const publicOwned = await db.collection("Properties").where("owner_id", "==", uid).get();
  publicOwned.docs.forEach((d) => listingIds.add(d.id));
  let listings = 0;
  for (const id of listingIds) {
    const pub = db.collection("Properties").doc(id);
    const snap = await pub.get();
    if (snap.exists && snap.get("owner_id") === uid) {
      await pub.delete();
      listings++;
    }
  }
  counts.listings = listings;
  counts.registry = await detach(db, "PropertyOwners", "owner_id", uid, pseudonym);
  counts.locks = await removeAll(db, db.collection("PropertyLeaseLocks").where("owner_id", "==", uid));

  // Requests the user sent or received.
  counts.viewing_requests = (await removeAll(db, db.collection("ViewingRequests").where("requester_id", "==", uid)))
    + (await removeAll(db, db.collection("ViewingRequests").where("owner_id", "==", uid)));
  counts.applications = (await removeAll(db, db.collection("RentalApplications").where("applicant_id", "==", uid)))
    + (await removeAll(db, db.collection("RentalApplications").where("owner_id", "==", uid)));

  // Leases: an unsigned draft the user made is removed; every other lease is kept and detached.
  counts.draft_leases = await removeAll(db, db.collection("Leases").where("owner_id", "==", uid).where("status", "==", "draft"));
  counts.leases = (await detach(db, "Leases", "owner_id", uid, pseudonym, ownerPii))
    + (await detach(db, "Leases", "tenant_id", uid, pseudonym, tenantPii))
    + (await detach(db, "Leases", "created_by", uid, pseudonym));
  counts.invoices = (await detach(db, "Invoices", "tenant_id", uid, pseudonym, tenantPii))
    + (await detach(db, "Invoices", "owner_id", uid, pseudonym, ownerPii));
  counts.transactions = (await detach(db, "Transactions", "tenant_id", uid, pseudonym, tenantPii, trailExtra(uid, pseudonym)))
    + (await detach(db, "Transactions", "owner_id", uid, pseudonym, ownerPii, trailExtra(uid, pseudonym)));
  counts.maintenance = (await detach(db, "Maintenance", "tenant_id", uid, pseudonym, tenantMaintenancePii))
    + (await detach(db, "Maintenance", "owner_id", uid, pseudonym, ownerPii));
  counts.rent_rows = await detach(db, "RentRowStates", "owner_id", uid, pseudonym);
  // Crash reports may carry the signed-in uid (rules allow only the reporter's own).
  counts.crash_reports = await detach(db, "Telemetry_Crashes", "uid", uid, pseudonym);

  // Agency membership and invitations.
  counts.agency_rows = 0;
  for (const ref of [db.collection("AgencyAgents").doc(uid), db.collection("AgencyApplications").doc(uid)]) {
    const snap = await ref.get();
    if (snap.exists) {
      await ref.delete();
      counts.agency_rows++;
    }
  }
  if (email) counts.invites = await removeAll(db, db.collection("AgencyInvites").where("email", "==", email));

  // Usage counters keyed by uid.
  for (const id of [`uid_${uid}`, `team_invite_${uid}`, `req_viewing_${uid}`, `req_application_${uid}`]) {
    await db.collection("AiRateLimits").doc(id).delete();
  }

  // The profile and everything under it (private listings, saved listings, notifications).
  await db.recursiveDelete(userRef);

  // Files.
  await deps.deleteFiles(`users/${uid}/`);
  await deps.deleteFiles(`public/listings/${uid}/`);
  return counts;
}

const deleteMyAccount = onCall(opts, async (request) => {
  const auth = await requireFreshAuth(request);
  const data = request.data || {};
  if (data.confirm !== true) {
    throw new HttpsError("invalid-argument", "Confirm the deletion.", { reason: "confirm_required" });
  }
  const authTime = Number(auth.token && auth.token.auth_time);
  if (!Number.isFinite(authTime) || deps.now() / 1000 - authTime > RECENT_LOGIN_SECONDS) {
    throw new HttpsError("failed-precondition", "Sign in again, then delete the account.", { reason: "recent_login_required" });
  }

  const uid = auth.uid;
  const pseudonym = pseudonymOf(uid);
  let user;
  try {
    user = await getAuth().getUser(uid);
  } catch (err) {
    if (err && err.code === "auth/user-not-found") return { success: true, deleted: true, alreadyDeleted: true };
    throw err;
  }

  const db = getFirestore();
  const profileSnap = await db.collection("Users").doc(uid).get();
  const profile = profileSnap.exists ? profileSnap.data() : {};
  const claims = user.customClaims || {};
  const role = String(claims.role || profile.role || "");

  const protectedWhy = protectedReason(user, profile, role, claims);
  if (protectedWhy) {
    await writeAuditLog({ action: "account_deletion_refused", details: { subject: pseudonym, role, why: protectedWhy } });
    throw new HttpsError("permission-denied", "This account cannot be deleted.", { reason: "account_protected" });
  }
  const blocker = await blockerFor(db, uid, role);
  if (blocker) {
    throw new HttpsError("failed-precondition", "This account cannot be deleted yet.", { reason: blocker });
  }

  const email = String(user.email || "").trim().toLowerCase();
  const counts = await removeAccountData(db, uid, email, pseudonym);
  try {
    await getAuth().revokeRefreshTokens(uid);
  } catch (err) {
    logger.warn("revokeRefreshTokens before delete failed", { error: err && err.message });
  }
  try {
    await getAuth().deleteUser(uid);
  } catch (err) {
    if (!err || err.code !== "auth/user-not-found") throw err;
  }
  await writeAuditLog({ action: "account_deleted", details: { subject: pseudonym, role, ...counts } });
  return { success: true, deleted: true };
});

module.exports = { deleteMyAccount, pseudonymOf, protectedReason, blockerFor, deps, PROTECTED_DOMAINS, RECENT_LOGIN_SECONDS };
