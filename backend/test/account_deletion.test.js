// TAQ-347: in-app account deletion. Emulator only; the accounts here are throwaway.
const test = require("node:test");
const assert = require("node:assert/strict");
const { getFirestore } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");

if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST) {
  throw new Error("Run through `npm test` so the emulators are attached.");
}

const fns = require("../index");
const deletion = require("../account_deletion");
const db = getFirestore();
const projectId = process.env.GCLOUD_PROJECT || "demo-tashil-test";
const AUTH = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const PASSWORD = "Throwaway#1234";

let removedPrefixes;

async function rejects(promise, code, reason) {
  await assert.rejects(promise, (e) => {
    assert.equal(e.code, code, e.message);
    if (reason) assert.equal(e.details && e.details.reason, reason);
    return true;
  });
}

async function signIn(email, password = PASSWORD) {
  const res = await fetch(`http://${AUTH}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  return { ok: res.ok, body: await res.json() };
}

/** Creates a throwaway account, signs it in, and returns the request auth the callable sees. */
async function account(uid, email, role = "Owner", extraClaims = {}) {
  await getAuth().createUser({ uid, email, password: PASSWORD, emailVerified: true });
  await getAuth().setCustomUserClaims(uid, { role, ...extraClaims });
  await db.doc(`Users/${uid}`).set({ role, full_name: `Name ${uid}`, phoneNumber: "+971500000000", iban: "AE000000000000000000001" });
  const { body } = await signIn(email);
  const token = await getAuth().verifyIdToken(body.idToken);
  return { idToken: body.idToken, auth: { uid, token } };
}

const call = (a, data = { confirm: true }) => fns.deleteMyAccount.run({ data, auth: a.auth });

test.beforeEach(async () => {
  deletion.deps.now = () => Date.now();
  removedPrefixes = [];
  deletion.deps.deleteFiles = async (prefix) => {
    removedPrefixes.push(prefix);
  };
  delete process.env.PROTECTED_ACCOUNT_EMAILS;
  for (const c of ["Users", "Properties", "PropertyOwners", "PropertyLeaseLocks", "PropertyMandates", "Leases", "Invoices", "Transactions", "Maintenance", "RentRowStates", "Telemetry_Crashes", "ViewingRequests", "RentalApplications", "AgencyAgents", "AgencyApplications", "AgencyInvites", "AiRateLimits", "AuditLog"]) {
    await db.recursiveDelete(db.collection(c));
  }
  await fetch(`http://${AUTH}/emulator/v1/projects/${projectId}/accounts`, { method: "DELETE" });
});

test("a signed-out caller, a missing confirmation and a stale sign-in are refused and change nothing", async () => {
  const a = await account("own1", "own1@throwaway.example");
  await rejects(fns.deleteMyAccount.run({ data: { confirm: true } }), "unauthenticated");
  await rejects(call(a, {}), "invalid-argument", "confirm_required");
  await rejects(call(a, { confirm: "yes" }), "invalid-argument", "confirm_required");
  deletion.deps.now = () => Date.now() + (deletion.RECENT_LOGIN_SECONDS + 60) * 1000;
  await rejects(call(a), "failed-precondition", "recent_login_required");
  assert.ok((await getAuth().getUser("own1")).uid);
  assert.ok((await db.doc("Users/own1").get()).exists);
});

test("every QA and demo account is protected server-side and nothing is touched", async () => {
  const qa = ["owner", "visitor", "tenant", "agency", "investor", "admin", "superadmin"];
  for (const local of qa) {
    const a = await account(`qa-${local}`, `${local}@test.tashilaqar.com`, local === "admin" ? "Admin" : local === "superadmin" ? "SuperAdmin" : "Owner");
    await db.doc(`Properties/p-${local}`).set({ owner_id: a.auth.uid });
    await rejects(call(a), "permission-denied", "account_protected");
    assert.ok((await getAuth().getUser(a.auth.uid)).uid, local);
    assert.ok((await db.doc(`Users/${a.auth.uid}`).get()).exists, local);
    assert.ok((await db.doc(`Properties/p-${local}`).get()).exists, local);
  }
  assert.deepEqual(removedPrefixes, []);
  const refused = await db.collection("AuditLog").where("action", "==", "account_deletion_refused").get();
  assert.equal(refused.size, qa.length);
});

test("other demo domains, staff roles, the env list and profile or claim flags are protected", async () => {
  const cases = [
    ["d1", "agency@test.com", "Owner", {}],
    ["d2", "someone@tashil.com", "Owner", {}],
    ["d3", "someone@tashil.ae", "Tenant", {}],
    ["d4", "staff@throwaway.example", "Admin", {}],
    ["d5", "boss@throwaway.example", "SuperAdmin", {}],
    ["d7", "flagged@throwaway.example", "Owner", { protected_from_deletion: true }],
  ];
  for (const [uid, email, role, claims] of cases) {
    const a = await account(uid, email, role, claims);
    await rejects(call(a), "permission-denied", "account_protected");
    assert.ok((await getAuth().getUser(uid)).uid, uid);
  }
  const p = await account("d6", "profile@throwaway.example");
  await db.doc("Users/d6").update({ is_demo: true });
  await rejects(call(p), "permission-denied", "account_protected");
  const e = await account("d8", "listed@throwaway.example");
  process.env.PROTECTED_ACCOUNT_EMAILS = "other@x.example, Listed@Throwaway.example";
  await rejects(call(e), "permission-denied", "account_protected");
  assert.equal(deletion.protectedReason({ email: "real.person@gmail.com" }, {}, "Owner", {}), "");
});

test("an open lease, an active mandate or an agency owner blocks the deletion", async () => {
  const t = await account("ten1", "ten1@throwaway.example", "Tenant");
  const o = await account("own1", "own1@throwaway.example", "Owner");
  await db.doc("Leases/l1").set({ owner_id: "own1", tenant_id: "ten1", status: "active" });
  await rejects(call(t), "failed-precondition", "open_leases");
  await rejects(call(o), "failed-precondition", "open_leases");
  await db.doc("Leases/l1").update({ status: "pending_tenant_approval" });
  await rejects(call(t), "failed-precondition", "open_leases");
  await db.doc("Leases/l1").update({ status: "expired" });
  await db.doc("PropertyMandates/p1").set({ owner_id: "own1", status: "active", agency_id: "ag1" });
  await rejects(call(o), "failed-precondition", "active_mandates");
  const ag = await account("adm1", "adm1@throwaway.example", "AgencyAdmin", { agency_id: "ag1" });
  await rejects(call(ag), "failed-precondition", "agency_admin");
  for (const uid of ["ten1", "own1", "adm1"]) assert.ok((await getAuth().getUser(uid)).uid);
});

test("deleting an owner removes the profile and listings, detaches the records, and keeps other users intact", async () => {
  const o = await account("own1", "own1@throwaway.example", "Owner");
  await account("ten1", "ten1@throwaway.example", "Tenant");
  const pseudo = deletion.pseudonymOf("own1");
  assert.match(pseudo, /^deleted_[0-9a-f]{24}$/);
  assert.ok(!pseudo.includes("own1"));
  assert.notEqual(pseudo, deletion.pseudonymOf("ten1"));

  await db.doc("Users/own1/properties/p1").set({ id: "p1", owner_id: "own1" });
  await db.doc("Users/own1/favorites/p9").set({ property_id: "p9" });
  await db.doc("Users/own1/notifications/n1").set({ title: "x" });
  await db.doc("Properties/p1").set({ id: "p1", owner_id: "own1", is_published: true });
  await db.doc("Properties/p-other").set({ id: "p-other", owner_id: "ten1" });
  await db.doc("PropertyOwners/p1").set({ owner_id: "own1" });
  await db.doc("PropertyModeration/p1").set({ moderation_hidden: false });
  await db.doc("Leases/done").set({ owner_id: "own1", tenant_id: "ten1", created_by: "own1", status: "expired", owner_name: "Owner Name", owner_phone: "+971500000000", ownerEmiratesId: "784-1", payout_iban: "AE070331234567890123456", payout_bank_name: "Bank", tenant_name: "Tenant Name", imageUrls: ["p.jpg"], monthly_rent: 5000 });
  await db.doc("Leases/draft").set({ owner_id: "own1", tenant_id: "ten1", status: "draft" });
  await db.doc("Invoices/i1").set({ owner_id: "own1", tenant_id: "ten1", ownerName: "Owner Name", tenantName: "Tenant Name", amount: 5000 });
  await db.doc("Transactions/t1").set({ owner_id: "own1", tenant_id: "ten1", amount: 5000, auditTrail: [{ action: "created", by: "ten1" }, { action: "paid", by: "own1" }, { action: "x", by: "paymob_webhook" }] });
  await db.doc("Maintenance/m1").set({ owner_id: "own1", tenant_id: "ten1", description: "leak", tenant_name: "Tenant Name" });
  await db.doc("RentRowStates/r1").set({ owner_id: "own1" });
  await db.doc("Telemetry_Crashes/c1").set({ message: "boom", isFatal: false, platform: "web", uid: "own1" });
  await db.doc("Telemetry_Crashes/c2").set({ message: "boom", isFatal: false, platform: "web", uid: "ten1" });
  await db.doc("ViewingRequests/v1").set({ owner_id: "own1", requester_id: "ten1", requester_name: "T", message: "hi" });
  await db.doc("ViewingRequests/v2").set({ owner_id: "someone", requester_id: "own1", requester_name: "O" });
  await db.doc("RentalApplications/a1").set({ owner_id: "someone", applicant_id: "own1", applicant_name: "O" });
  await db.doc("AgencyInvites/inv1").set({ email: "own1@throwaway.example", status: "pending" });
  await db.doc("AgencyInvites/inv2").set({ email: "keep@throwaway.example", status: "pending" });
  await db.doc("AiRateLimits/uid_own1").set({ valuationCount: 3 });
  await db.doc("AiRateLimits/uid_ten1").set({ valuationCount: 1 });

  const res = await call(o);
  assert.equal(res.deleted, true);

  // Gone.
  await assert.rejects(getAuth().getUser("own1"), (e) => e.code === "auth/user-not-found");
  for (const p of ["Users/own1", "Users/own1/properties/p1", "Users/own1/favorites/p9", "Users/own1/notifications/n1", "Properties/p1", "PropertyLeaseLocks/p1", "Leases/draft", "ViewingRequests/v1", "ViewingRequests/v2", "RentalApplications/a1", "AgencyInvites/inv1", "AiRateLimits/uid_own1"]) {
    assert.equal((await db.doc(p).get()).exists, false, p);
  }
  assert.deepEqual(removedPrefixes.sort(), ["public/listings/own1/", "users/own1/"]);

  // Kept, detached, scrubbed.
  assert.equal((await db.doc("PropertyOwners/p1").get()).get("owner_id"), pseudo);
  assert.equal((await db.doc("PropertyModeration/p1").get()).exists, true);
  const lease = (await db.doc("Leases/done").get()).data();
  assert.equal(lease.owner_id, pseudo);
  assert.equal(lease.created_by, pseudo);
  assert.equal(lease.tenant_id, "ten1");
  assert.equal(lease.owner_name, undefined);
  assert.equal(lease.owner_phone, undefined);
  assert.deepEqual([lease.ownerEmiratesId, lease.payout_iban, lease.payout_bank_name], [undefined, undefined, undefined]);
  assert.deepEqual(lease.imageUrls, ["p.jpg"], "the property photos on a lease are not personal data");
  assert.equal(lease.tenant_name, "Tenant Name");
  assert.equal(lease.monthly_rent, 5000);
  const inv = (await db.doc("Invoices/i1").get()).data();
  assert.deepEqual([inv.owner_id, inv.ownerName, inv.tenant_id, inv.amount], [pseudo, undefined, "ten1", 5000]);
  const tx = (await db.doc("Transactions/t1").get()).data();
  assert.equal(tx.owner_id, pseudo);
  assert.deepEqual(tx.auditTrail.map((e) => e.by), ["ten1", pseudo, "paymob_webhook"]);
  assert.equal((await db.doc("Maintenance/m1").get()).get("owner_id"), pseudo);
  assert.equal((await db.doc("RentRowStates/r1").get()).get("owner_id"), pseudo);
  assert.equal((await db.doc("Telemetry_Crashes/c1").get()).get("uid"), pseudo);
  assert.equal((await db.doc("Telemetry_Crashes/c2").get()).get("uid"), "ten1");

  // Other users untouched.
  assert.ok((await getAuth().getUser("ten1")).uid);
  assert.ok((await db.doc("Users/ten1").get()).exists);
  assert.ok((await db.doc("Properties/p-other").get()).exists);
  assert.ok((await db.doc("AgencyInvites/inv2").get()).exists);
  assert.ok((await db.doc("AiRateLimits/uid_ten1").get()).exists);

  // One audit entry, with a pseudonym and counts only.
  const audit = await db.collection("AuditLog").where("action", "==", "account_deleted").get();
  assert.equal(audit.size, 1);
  const entry = audit.docs[0].data();
  assert.equal(entry.details.subject, pseudo);
  assert.equal(entry.actor_uid, null);
  assert.equal(entry.target_uid, null);
  const text = JSON.stringify(entry);
  assert.ok(!text.includes("own1"), "the audit entry names no uid or email");
  assert.equal(entry.details.draft_leases, 1);
});

test("deleting a tenant detaches their side of the records and removes what they sent", async () => {
  const t = await account("ten1", "ten1@throwaway.example", "Tenant");
  const pseudo = deletion.pseudonymOf("ten1");
  await db.doc("Leases/done").set({ owner_id: "own1", tenant_id: "ten1", status: "expired", tenant_name: "Tenant Name", tenant_phone: "+20100", property_title: "Flat" });
  await db.doc("Maintenance/m1").set({ owner_id: "own1", tenant_id: "ten1", description: "leak", photos: ["a.jpg"], tenant_name: "Tenant Name" });
  await db.doc("RentalApplications/a1").set({ owner_id: "own1", applicant_id: "ten1", applicant_name: "T" });
  await call(t);
  const lease = (await db.doc("Leases/done").get()).data();
  assert.deepEqual([lease.tenant_id, lease.tenant_name, lease.tenant_phone, lease.owner_id, lease.property_title], [pseudo, undefined, undefined, "own1", "Flat"]);
  const m = (await db.doc("Maintenance/m1").get()).data();
  assert.deepEqual([m.tenant_id, m.photos, m.tenant_name, m.description], [pseudo, undefined, undefined, "leak"]);
  assert.equal((await db.doc("RentalApplications/a1").get()).exists, false);
});

test("idempotent: a stopped call resumes, a repeat succeeds, and one audit entry is written", async () => {
  const o = await account("own1", "own1@throwaway.example", "Owner");
  await db.doc("Users/own1/properties/p1").set({ id: "p1" });
  await db.doc("Properties/p1").set({ id: "p1", owner_id: "own1" });
  await db.doc("Leases/done").set({ owner_id: "own1", tenant_id: "ten1", status: "expired", owner_name: "O" });

  deletion.deps.deleteFiles = async () => {
    throw new Error("storage unavailable");
  };
  await assert.rejects(call(o), /storage unavailable/);
  assert.ok((await getAuth().getUser("own1")).uid, "the Auth user stays until the data is gone");
  assert.equal((await db.collection("AuditLog").where("action", "==", "account_deleted").get()).size, 0);

  deletion.deps.deleteFiles = async (prefix) => removedPrefixes.push(prefix);
  const first = await call(o);
  assert.equal(first.deleted, true);
  const second = await call(o);
  assert.deepEqual(second, { success: true, deleted: true, alreadyDeleted: true });
  assert.equal((await db.doc("Leases/done").get()).get("owner_id"), deletion.pseudonymOf("own1"));
  assert.equal((await db.collection("AuditLog").where("action", "==", "account_deleted").get()).size, 1);
});

test("after deletion the old credentials and the old ID token no longer work", async () => {
  const o = await account("own1", "own1@throwaway.example", "Owner");
  assert.equal((await signIn("own1@throwaway.example")).ok, true);
  await call(o);
  const again = await signIn("own1@throwaway.example");
  assert.equal(again.ok, false);
  assert.match(again.body.error.message, /EMAIL_NOT_FOUND/);
  await assert.rejects(getAuth().verifyIdToken(o.idToken, true));
  await assert.rejects(getAuth().getUserByEmail("own1@throwaway.example"), (e) => e.code === "auth/user-not-found");
});
