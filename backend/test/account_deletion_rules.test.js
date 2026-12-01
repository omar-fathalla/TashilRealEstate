// TAQ-347: the rules side of account deletion. Deletion is server-only: a client cannot remove its
// own profile or the retained records, and a detached record is readable only by the other party.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertFails, assertSucceeds } = require("@firebase/rules-unit-testing");
const { doc, getDoc, setDoc, deleteDoc } = require("firebase/firestore");

const RULES = path.join(__dirname, "../../firestore.rules");
const PSEUDO = "deleted_0123456789abcdef01234567";
let env;

test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: process.env.GCLOUD_PROJECT || "demo-tashil-test",
    firestore: { rules: fs.readFileSync(RULES, "utf8") },
  });
});
test.after(async () => {
  if (env) await env.cleanup();
});

async function seed(entries) {
  await env.withSecurityRulesDisabled(async (c) => {
    for (const [p, data] of Object.entries(entries)) await setDoc(doc(c.firestore(), p), data);
  });
}

test.beforeEach(async () => {
  await env.clearFirestore();
  await seed({
    "Users/userA": { role: "Owner", full_name: "A" },
    "Leases/kept": { owner_id: PSEUDO, tenant_id: "tenantA", status: "expired" },
    "Leases/active": { owner_id: "userA", tenant_id: "tenantA", status: "active" },
    "Invoices/i1": { owner_id: PSEUDO, tenant_id: "tenantA", amount: 1 },
    "Transactions/t1": { owner_id: PSEUDO, tenant_id: "tenantA", amount: 1 },
  });
});

const as = (uid, claims = {}) => env.authenticatedContext(uid, claims).firestore();

test("a user cannot delete their own profile or the retained lease, invoice and payment records", async () => {
  await assertFails(deleteDoc(doc(as("userA", { role: "Owner" }), "Users/userA")));
  await assertFails(deleteDoc(doc(as("userA", { role: "Owner" }), "Leases/active")));
  await assertFails(deleteDoc(doc(as("tenantA", { role: "Tenant" }), "Leases/kept")));
  await assertFails(deleteDoc(doc(as("tenantA", { role: "Tenant" }), "Invoices/i1")));
  await assertFails(deleteDoc(doc(as("tenantA", { role: "Tenant" }), "Transactions/t1")));
});

test("a detached record stays readable by the other party and by nobody else", async () => {
  await assertSucceeds(getDoc(doc(as("tenantA", { role: "Tenant" }), "Leases/kept")));
  await assertSucceeds(getDoc(doc(as("tenantA", { role: "Tenant" }), "Invoices/i1")));
  await assertSucceeds(getDoc(doc(as("tenantA", { role: "Tenant" }), "Transactions/t1")));
  await assertFails(getDoc(doc(as("userA", { role: "Owner" }), "Leases/kept")));
  await assertFails(getDoc(doc(as("stranger", { role: "Tenant" }), "Leases/kept")));
  await assertFails(getDoc(doc(as("stranger", { role: "Tenant" }), "Invoices/i1")));
  await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), "Leases/kept")));
});

test("a client cannot rewrite a lease party to take over a detached record", async () => {
  await assertFails(setDoc(doc(as("stranger", { role: "Owner" }), "Leases/kept"), { owner_id: "stranger", tenant_id: "tenantA", status: "expired" }));
});
