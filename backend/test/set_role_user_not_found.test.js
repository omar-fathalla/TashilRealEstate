// TAQ-251: setUserRole / applyUserRole report an unknown uid as not-found, not INTERNAL.
const test = require("node:test");
const assert = require("node:assert/strict");
const { getFirestore } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");

if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST) {
  throw new Error("Run through `npm test` so the Firestore and Auth emulators are attached.");
}

const fns = require("../index");
const { applyUserRole } = require("../roles");

const db = getFirestore();
const projectId = process.env.GCLOUD_PROJECT;
const root = { uid: "root", token: { uid: "root", role: "SuperAdmin" } };

async function clearAll() {
  await fetch(`http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${projectId}/databases/(default)/documents`, { method: "DELETE" });
  await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/emulator/v1/projects/${projectId}/accounts`, { method: "DELETE" });
}

function isNotFound(err) {
  assert.equal(err.code, "not-found", `got ${err.code}: ${err.message}`);
  assert.equal(err.message, "No user with this uid.");
  assert.equal(err.details && err.details.reason, "user_not_found");
  return true;
}

test.beforeEach(clearAll);

test("TAQ-251: applyUserRole with an unknown uid throws not-found", async () => {
  await assert.rejects(applyUserRole({ uid: "no-such-user-251", role: "Owner", actorUid: "root" }), isNotFound);
});

test("TAQ-251: setUserRole with an unknown uid throws not-found and writes nothing", async () => {
  await assert.rejects(fns.setUserRole.run({ data: { uid: "no-such-user-251", role: "Investor" }, auth: root }), isNotFound);
  assert.equal((await db.collection("Users").doc("no-such-user-251").get()).exists, false);
  const audit = await db.collection("AuditLog").where("target_uid", "==", "no-such-user-251").get();
  assert.equal(audit.size, 0);
});

test("TAQ-251: AgencyAdmin for an unknown uid on a real agency is also not-found", async () => {
  await db.collection("Agencies").doc("agency-251").set({ name: "Agency 251" });
  await assert.rejects(
    fns.setUserRole.run({ data: { uid: "no-such-user-251", role: "AgencyAdmin", agencyId: "agency-251" }, auth: root }),
    isNotFound,
  );
});

test("TAQ-251: an invalid role is still invalid-argument, even for an unknown uid", async () => {
  await assert.rejects(fns.setUserRole.run({ data: { uid: "no-such-user-251", role: "Wizard" }, auth: root }), (err) => {
    assert.equal(err.code, "invalid-argument");
    return true;
  });
});

test("TAQ-251: a real user still gets the role", async () => {
  const user = await getAuth().createUser({ email: "taq251@example.test" });
  const res = await fns.setUserRole.run({ data: { uid: user.uid, role: "Investor" }, auth: root });
  assert.equal(res.role, "Investor");
  assert.equal((await getAuth().getUser(user.uid)).customClaims.role, "Investor");
});
