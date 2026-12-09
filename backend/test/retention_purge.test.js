// TAQ-355: scheduled purge of lease records 7 years after the lease ends. Dry run by default.
const test = require("node:test");
const assert = require("node:assert/strict");

if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST) {
  throw new Error("Run through `npm test` so the Firestore and Auth emulators are attached.");
}

const fns = require("../index");
const purge = require("../retention_purge");
const { getFirestore } = require("firebase-admin/firestore");

const db = getFirestore();
const projectId = process.env.GCLOUD_PROJECT;
const NOW = Date.parse("2026-12-09T10:00:00Z");

test.beforeEach(async () => {
  await fetch(`http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${projectId}/databases/(default)/documents`, { method: "DELETE" });
});

async function seedLease(id, endDate, status, extra = {}) {
  await db.collection("Leases").doc(id).set({ owner_id: "o1", tenant_id: "t1", status, end_date: endDate, ...extra });
  await db.collection("Invoices").doc(`inv_${id}`).set({ leaseId: id, tenant_id: "t1" });
  await db.collection("Transactions").doc(`${id}_2019-01`).set({ leaseId: id, tenant_id: "t1" });
  await db.collection("Maintenance").doc(`m_${id}`).set({ lease_id: id, tenant_id: "t1" });
  await db.collection("RentRowStates").doc(`${id}_2019-01`).set({ lease_id: id, owner_id: "o1" });
}

const count = async (name) => (await db.collection(name).get()).size;
const auditEntries = async (action) => (await db.collection("AuditLog").where("action", "==", action).get()).docs.map((d) => d.data());

test("TAQ-355: the cutoff is exactly 7 years back and a lease ending on it is kept", () => {
  assert.equal(purge.cutoffDate(NOW), "2019-12-09");
});

test("TAQ-355: only the exact value 'execute' turns deletion on", () => {
  assert.equal(purge.purgeMode({}), "dry-run");
  assert.equal(purge.purgeMode({ RETENTION_PURGE_MODE: "" }), "dry-run");
  assert.equal(purge.purgeMode({ RETENTION_PURGE_MODE: "true" }), "dry-run");
  assert.equal(purge.purgeMode({ RETENTION_PURGE_MODE: "dry-run" }), "dry-run");
  assert.equal(purge.purgeMode({ RETENTION_PURGE_MODE: " Execute " }), "execute");
});

test("TAQ-355: a dry run counts the expired lease and its records and deletes nothing", async () => {
  await seedLease("old", "2019-12-08", "completed");
  const result = await purge.runRetentionPurge({ nowMs: NOW, mode: "dry-run" });
  assert.equal(result.mode, "dry-run");
  assert.deepEqual(result.counts, { leases: 1, invoices: 1, transactions: 1, maintenance: 1, rent_rows: 1, skipped_open: 0, skipped_bad_date: 0, failed: 0 });
  for (const name of ["Leases", "Invoices", "Transactions", "Maintenance", "RentRowStates"]) assert.equal(await count(name), 1, name);
  const [entry] = await auditEntries("retention_purge_dry_run");
  assert.equal(entry.details.leases, 1);
  assert.equal(entry.details.mode, "dry-run");
  assert.equal((await auditEntries("retention_purge")).length, 0);
});

test("TAQ-355: execute removes the expired lease with its records and keeps everything else", async () => {
  await seedLease("old", "2019-12-08", "completed");
  await seedLease("edge", "2019-12-09", "completed");
  await seedLease("recent", "2024-05-01", "completed");
  const result = await purge.runRetentionPurge({ nowMs: NOW, mode: "execute" });
  assert.equal(result.counts.leases, 1);
  assert.equal((await db.collection("Leases").doc("old").get()).exists, false);
  assert.equal((await db.collection("Invoices").doc("inv_old").get()).exists, false);
  assert.equal((await db.collection("Transactions").doc("old_2019-01").get()).exists, false);
  assert.equal((await db.collection("Maintenance").doc("m_old").get()).exists, false);
  assert.equal((await db.collection("RentRowStates").doc("old_2019-01").get()).exists, false);
  for (const id of ["edge", "recent"]) {
    assert.equal((await db.collection("Leases").doc(id).get()).exists, true, id);
    assert.equal((await db.collection("Invoices").doc(`inv_${id}`).get()).exists, true, id);
  }
  const [entry] = await auditEntries("retention_purge");
  assert.equal(entry.details.mode, "execute");
  assert.equal(entry.details.invoices, 1);
});

test("TAQ-355: an open lease is never purged, even with an old end date", async () => {
  await seedLease("a", "2015-01-01", "active");
  await seedLease("b", "2015-01-01", "pending_tenant_approval");
  await seedLease("c", "2015-01-01", "draft");
  const result = await purge.runRetentionPurge({ nowMs: NOW, mode: "execute" });
  assert.equal(result.counts.leases, 0);
  assert.equal(result.counts.skipped_open, 3);
  assert.equal(await count("Leases"), 3);
  assert.equal(await count("Invoices"), 3);
});

test("TAQ-355: a lease without a readable end date is skipped", async () => {
  await db.collection("Leases").doc("nodate").set({ status: "completed" });
  await db.collection("Leases").doc("odd").set({ status: "completed", end_date: "2015/01/01" });
  const result = await purge.runRetentionPurge({ nowMs: NOW, mode: "execute" });
  assert.equal(result.counts.leases, 0);
  assert.equal(await count("Leases"), 2);
});

test("TAQ-355: records of another lease stay when one lease is purged", async () => {
  await seedLease("old", "2018-03-01", "completed");
  await db.collection("Invoices").doc("other_inv").set({ leaseId: "other" });
  await purge.runRetentionPurge({ nowMs: NOW, mode: "execute" });
  assert.equal((await db.collection("Invoices").doc("other_inv").get()).exists, true);
});

test("TAQ-355: the audit entry holds counts only, no uid, name or amount", async () => {
  await seedLease("old", "2018-03-01", "completed", { tenant_name: "Secret Name", tenant_phone: "+201000000000" });
  await purge.runRetentionPurge({ nowMs: NOW, mode: "execute" });
  const [entry] = await auditEntries("retention_purge");
  const text = JSON.stringify(entry.details) + String(entry.target_uid) + String(entry.actor_uid);
  assert.doesNotMatch(text, /Secret|\+2010|o1|t1/);
  assert.equal(entry.actor_role, "system");
});

test("TAQ-355: the job is scheduled daily and runs a dry run when no mode is set", async () => {
  assert.ok(fns.purgeExpiredLeaseRecords.__endpoint.scheduleTrigger, "expected a schedule trigger");
  assert.equal(fns.purgeExpiredLeaseRecords.__endpoint.scheduleTrigger.schedule, "45 3 * * *");
  delete process.env.RETENTION_PURGE_MODE;
  await seedLease("old", "2000-01-01", "completed");
  await fns.purgeExpiredLeaseRecords.run({});
  assert.equal(await count("Leases"), 1);
  assert.equal((await auditEntries("retention_purge_dry_run")).length, 1);
});
