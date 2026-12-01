const test = require("node:test");
const assert = require("node:assert");
const { parseArgs, isQaListing, buildPlan, allowedDocPath, stillQa } = require("../scripts/cleanup_qa_leftovers");

test("cleanup_qa_leftovers refuses every project except exactly tashil-aqar-dev", () => {
  assert.strictEqual(parseArgs(["--project", "tashil-aqar-dev"]).execute, false);
  for (const p of ["tashil-proptech-os", "tashil-aqar", "tashil-aqar-dev2", "demo-x", ""]) {
    assert.throws(() => parseArgs(["--project", p]), /Refusing/);
  }
  assert.throws(() => parseArgs([]), /Refusing/);
  assert.throws(() => parseArgs(["--project", "tashil-aqar-dev", "--execute"]), /--plan/);
});

test("only QA titles match; seed and demo titles never do", () => {
  assert.ok(isQaListing({ title: "QA-RETEST4-e66c 10p" }));
  assert.ok(isQaListing({ titles: { en: "QA-TAQ252 flat" } }));
  assert.ok(isQaListing({ title: "QA-TAQ238" }));
  for (const t of ["V-17 Marina", "Apartment 1502", "QA-RETEST V-17", "My QA-RETEST", "QA-TAQ999", "Demo villa", ""]) {
    assert.ok(!isQaListing({ title: t }), t);
  }
  assert.ok(!isQaListing({}));
});

const url = (n) => `https://firebasestorage.googleapis.com/v0/b/x/o/${encodeURIComponent(n)}?alt=media`;

test("buildPlan targets QA listings, their requests and photos, and nothing else", () => {
  const qaPhoto = "public/listings/o1/prop-QA/a.jpg";
  const qaOrphan = "public/listings/o1/prop-QA/b.jpg";
  const seedPhoto = "public/listings/o2/prop-SEED/s.jpg";
  const seedOrphan = "public/listings/o2/prop-SEED/old.jpg";
  const plan = buildPlan({
    privateListings: [
      { owner: "o1", id: "prop-QA", data: { title: "QA-RETEST5-a0a6", imageUrls: [url(qaPhoto)] } },
      { owner: "o2", id: "prop-SEED", data: { title: "V-17 Marina", imageUrls: [url(seedPhoto)] } },
    ],
    publicListings: new Map([["prop-QA", { owner_id: "o1", titles: { en: "QA-RETEST5-a0a6" } }], ["prop-SEED", { owner_id: "o2" }]]),
    moderation: new Map([["prop-SEED", { hidden: false }]]),
    owners: new Map([["prop-QA", { owner_id: "o1" }], ["prop-SEED", { owner_id: "o2" }]]),
    viewings: [{ id: "v1", data: { listing_id: "prop-QA" } }, { id: "v2", data: { listing_id: "prop-SEED" } }],
    applications: [{ id: "prop-QA_t", data: { listing_id: "prop-QA" } }, { id: "prop-SEED_t", data: { listing_id: "prop-SEED" } }],
    maintenance: [
      { id: "m1", data: { property_id: "prop-SEED", title: "QA-RETEST3-9f9a maint" } },
      { id: "m2", data: { property_id: "prop-SEED", title: "Leaking tap" } },
      { id: "m3", data: { property_id: "prop-QA", title: "x" } },
    ],
    leases: [{ id: "L1", data: { property_id: "prop-QA" } }, { id: "L2", data: { property_id: "prop-SEED" } }],
    objectNames: [qaPhoto, qaOrphan, seedPhoto, seedOrphan, "public/listings/o3/prop-GONE/z.jpg", "users/o1/avatar.jpg"],
  });
  assert.deepStrictEqual(plan.listings.map((l) => l.id), ["prop-QA"]);
  assert.deepStrictEqual(plan.docs.sort(), [
    "Maintenance/m1", "Maintenance/m3", "Properties/prop-QA", "PropertyOwners/prop-QA",
    "RentalApplications/prop-QA_t", "Users/o1/properties/prop-QA", "ViewingRequests/v1",
  ]);
  assert.deepStrictEqual(plan.files, [qaPhoto, qaOrphan]);
  assert.strictEqual(plan.counts.storageFilesUnreferencedInQaFolders, 1);
  assert.deepStrictEqual(plan.reportOnly, {
    leasesOnQaListings: 1, notificationsOnQaListings: 0, nonQaOrphanFiles: 1, filesInFoldersWithNoListingDoc: 1,
  });
  for (const p of plan.docs) assert.ok(!/^Users\/[^/]+$/.test(p), p);
});

test("execute accepts only listing, request and maintenance paths, and re-checks each doc", () => {
  assert.ok(allowedDocPath("Users/o1/properties/p1"));
  assert.ok(allowedDocPath("ViewingRequests/v1"));
  for (const p of ["Users/o1", "Users/o1/notifications/n1", "Leases/L1", "Agencies/a", "Invoices/i"]) {
    assert.ok(!allowedDocPath(p), p);
  }
  const plan = { listings: [{ id: "prop-QA", owner: "o1" }] };
  assert.ok(stillQa("Users/o1/properties/prop-QA", { title: "QA-RETEST4" }, plan));
  assert.ok(!stillQa("Users/o1/properties/prop-QA", { title: "Renamed by owner" }, plan));
  assert.ok(!stillQa("ViewingRequests/v9", { listing_id: "prop-OTHER" }, plan));
  assert.ok(!stillQa("Users/o1/properties/prop-QA", undefined, plan));
});

test("the dry run reads Firestore only through the read-only wrapper", () => {
  const src = require("node:fs").readFileSync(require("node:path").join(__dirname, "../scripts/cleanup_qa_leftovers.js"), "utf8");
  const dry = src.slice(src.indexOf("if (!args.execute) {"), src.indexOf("const plan = JSON.parse"));
  assert.ok(dry.includes("readOnly(getFirestore(app))"));
  assert.ok(!dry.includes(".delete("));
});
