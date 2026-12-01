#!/usr/bin/env node
/**
 * TAQ-318: removes the QA leftovers on the dev project, with a backup and a dry run first.
 *
 *   node scripts/cleanup_qa_leftovers.js --project tashil-aqar-dev                        # dry run (default)
 *   node scripts/cleanup_qa_leftovers.js --project tashil-aqar-dev --execute --plan <plan.json>
 *
 * Refuses unless the project is exactly tashil-aqar-dev.
 *
 * Targets (nothing else is ever touched):
 *  - QA listings: Users/{owner}/properties/{id} docs (and their public Properties/{id},
 *    PropertyOwners/{id} and PropertyModeration/{id} docs) whose title starts with QA-RETEST,
 *    QA-TAQ252 or QA-TAQ238, in any language. A listing whose title mentions V-17 or 1502 is never a
 *    target.
 *  - ViewingRequests and RentalApplications whose listing_id is one of those listings, and
 *    Maintenance requests whose property_id is one of them or whose own title starts with a QA
 *    prefix (e.g. «QA-RETEST3-9f9a maint»).
 *  - Storage: every file under public/listings/{owner}/{id}/ of a QA listing, and files under a
 *    QA listing's folder that its doc no longer references. Files under any non-QA listing's folder
 *    (seed and demo listings included) are only counted, never deleted.
 * Never touched: Users/{uid} account docs, Auth accounts, leases, invoices, notifications, and every
 * non-QA listing. Leases and notifications that point at a QA listing are counted for the report.
 *
 * The dry run only reads (Firestore through read_only.js, Storage list and download). It writes a
 * JSON backup of every doc it would delete, a copy of every file it would delete, and the plan to
 * --backup-dir (default C:\qa\taq-cleanup-backup), and prints counts plus the QA listing ids and
 * titles; no owner ids, names, phone numbers, URLs or tokens.
 *
 * --execute deletes exactly what the given plan lists, after re-reading each doc and checking it
 * still matches the QA rules above (a doc that no longer matches is skipped), and after writing a
 * fresh backup next to the plan.
 */
const fs = require("node:fs");
const path = require("node:path");

const ALLOWED_PROJECT = "tashil-aqar-dev";
const PREFIX = "public/listings/";
const DEFAULT_BACKUP_DIR = "C:\\qa\\taq-cleanup-backup";
const QA_TITLE = /^\s*(QA-RETEST|QA-TAQ252|QA-TAQ238)/;
const PROTECTED_TITLE = /V-17|1502/;

function parseArgs(argv) {
  const args = { project: "", execute: false, plan: "", backupDir: DEFAULT_BACKUP_DIR };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--project") args.project = argv[++i] || "";
    else if (arg.startsWith("--project=")) args.project = arg.slice("--project=".length);
    else if (arg === "--execute") args.execute = true;
    else if (arg === "--plan") args.plan = argv[++i] || "";
    else if (arg === "--backup-dir") args.backupDir = argv[++i] || "";
    else throw new Error(`Unknown argument: ${arg}`);
  }
  if (args.project !== ALLOWED_PROJECT) {
    throw new Error(`Refusing: --project must be exactly ${ALLOWED_PROJECT}.`);
  }
  if (args.execute && !args.plan) throw new Error("Refusing: --execute needs --plan <plan.json> from a dry run.");
  if (!args.backupDir) throw new Error("Refusing: --backup-dir is empty.");
  return args;
}

/** Every title string a listing doc carries: title, and titles.{ar,en,hi}. */
function titlesOf(data) {
  const out = [];
  if (data && typeof data.title === "string") out.push(data.title);
  if (data && data.titles && typeof data.titles === "object") {
    for (const v of Object.values(data.titles)) if (typeof v === "string") out.push(v);
  }
  return out;
}

/** A QA listing: some title starts with a QA prefix, and none mentions a protected seed name. */
function isQaListing(...docs) {
  const titles = docs.flatMap(titlesOf);
  if (titles.some((t) => PROTECTED_TITLE.test(t))) return false;
  return titles.some((t) => QA_TITLE.test(t));
}

function isQaMaintenance(data, qaIds) {
  if (!data) return false;
  if (qaIds.has(data.property_id)) return true;
  return typeof data.title === "string" && QA_TITLE.test(data.title) && !PROTECTED_TITLE.test(data.title);
}

/** public/listings/<owner>/<listing>/<file> -> { owner, listing, file }, or null. */
function splitPath(name) {
  if (!name.startsWith(PREFIX)) return null;
  const parts = name.slice(PREFIX.length).split("/");
  if (parts.length !== 3 || !parts[2]) return null;
  return { owner: parts[0], listing: parts[1], file: parts[2] };
}

function referencedNames(doc) {
  const urls = [...(Array.isArray(doc?.imageUrls) ? doc.imageUrls : []), doc?.image].filter((u) => typeof u === "string");
  const names = new Set();
  for (const url of urls) {
    const m = url.match(/\/o\/([^?]+)/);
    if (m) names.add(decodeURIComponent(m[1]));
    else if (url.startsWith(PREFIX)) names.add(url);
  }
  return names;
}

const firstTitle = (...docs) => docs.flatMap(titlesOf).find((t) => QA_TITLE.test(t)) || "";

/**
 * Builds the plan from plain data (no I/O). [privateListings]: [{ owner, id, data }];
 * [publicListings], [moderation], [owners]: Map id -> data; [viewings], [applications],
 * [maintenance], [leases]: [{ id, data }]; [notifications]: [{ path, data }]; [objectNames]:
 * Storage object names under public/listings/.
 */
function buildPlan({ privateListings = [], publicListings = new Map(), moderation = new Map(), owners = new Map(),
  viewings = [], applications = [], maintenance = [], leases = [], notifications = [], objectNames = [] }) {
  const qa = new Map(); // id -> { id, owner, title }
  const privateByKey = new Map();
  for (const l of privateListings) {
    privateByKey.set(`${l.owner}/${l.id}`, l.data);
    const pub = publicListings.get(l.id);
    const pubSameOwner = pub && pub.owner_id === l.owner ? pub : null;
    if (isQaListing(l.data, pubSameOwner)) qa.set(l.id, { id: l.id, owner: l.owner, title: firstTitle(l.data, pubSameOwner) });
  }
  // A public doc of a QA listing whose private doc is already gone.
  for (const [id, pub] of publicListings) {
    if (!qa.has(id) && isQaListing(pub) && typeof pub.owner_id === "string" && !privateByKey.has(`${pub.owner_id}/${id}`)) {
      qa.set(id, { id, owner: pub.owner_id, title: firstTitle(pub), publicOnly: true });
    }
  }
  const qaIds = new Set(qa.keys());
  const docs = [];
  for (const l of qa.values()) {
    if (!l.publicOnly) docs.push(`Users/${l.owner}/properties/${l.id}`);
    const pub = publicListings.get(l.id);
    if (pub && pub.owner_id === l.owner) docs.push(`Properties/${l.id}`);
    if (owners.has(l.id) && owners.get(l.id)?.owner_id === l.owner) docs.push(`PropertyOwners/${l.id}`);
    if (moderation.has(l.id)) docs.push(`PropertyModeration/${l.id}`);
  }
  const viewingDocs = viewings.filter((v) => qaIds.has(v.data?.listing_id)).map((v) => `ViewingRequests/${v.id}`);
  const applicationDocs = applications.filter((a) => qaIds.has(a.data?.listing_id)).map((a) => `RentalApplications/${a.id}`);
  const maintenanceDocs = maintenance.filter((m) => isQaMaintenance(m.data, qaIds)).map((m) => `Maintenance/${m.id}`);
  docs.push(...viewingDocs, ...applicationDocs, ...maintenanceDocs);

  const files = [];
  const counts = { qaListingFiles: 0, qaListingOrphanFiles: 0, nonQaOrphanFiles: 0, noDocFolderFiles: 0, keptFiles: 0 };
  for (const name of objectNames) {
    const p = splitPath(name);
    if (!p) continue;
    const l = qa.get(p.listing);
    if (l && l.owner === p.owner) {
      files.push(name);
      counts.qaListingFiles += 1;
      if (!referencedNames(privateByKey.get(`${p.owner}/${p.listing}`)).has(name)) counts.qaListingOrphanFiles += 1;
      continue;
    }
    const doc = privateByKey.get(`${p.owner}/${p.listing}`);
    if (doc === undefined) counts.noDocFolderFiles += 1;
    else if (!referencedNames(doc).has(name)) counts.nonQaOrphanFiles += 1;
    else counts.keptFiles += 1;
  }

  const reportOnly = {
    leasesOnQaListings: leases.filter((x) => qaIds.has(x.data?.property_id)).length,
    notificationsOnQaListings: notifications.filter((n) => qaIds.has(n.data?.listingId) || qaIds.has(n.data?.listing_id)
      || qaIds.has(n.data?.propertyId) || qaIds.has(n.data?.property_id)).length,
    nonQaOrphanFiles: counts.nonQaOrphanFiles,
    filesInFoldersWithNoListingDoc: counts.noDocFolderFiles,
  };
  return {
    project: ALLOWED_PROJECT,
    listings: [...qa.values()].sort((a, b) => a.id.localeCompare(b.id)).map(({ id, owner, title }) => ({ id, owner, title })),
    docs: [...new Set(docs)],
    files: files.sort(),
    counts: {
      qaListings: qa.size,
      listingDocs: docs.length - viewingDocs.length - applicationDocs.length - maintenanceDocs.length,
      viewingRequests: viewingDocs.length,
      rentalApplications: applicationDocs.length,
      maintenanceRequests: maintenanceDocs.length,
      storageFiles: files.length,
      storageFilesUnreferencedInQaFolders: counts.qaListingOrphanFiles,
    },
    reportOnly,
  };
}

/** A plan's doc path is one of the kinds this script may delete, and never an account doc. */
function allowedDocPath(p) {
  return /^Users\/[^/]+\/properties\/[^/]+$/.test(p)
    || /^(Properties|PropertyOwners|PropertyModeration|ViewingRequests|RentalApplications|Maintenance)\/[^/]+$/.test(p);
}

/** Re-checks a doc right before deletion: it must still match the QA rules it was planned under. */
function stillQa(docPath, data, plan) {
  const qaIds = new Set(plan.listings.map((l) => l.id));
  const [col, ...rest] = docPath.split("/");
  const id = rest[rest.length - 1];
  if (data === undefined) return false;
  if (col === "Users") return qaIds.has(id) && isQaListing(data);
  if (col === "Properties") return qaIds.has(id) && isQaListing(data);
  if (col === "PropertyOwners" || col === "PropertyModeration") return qaIds.has(id);
  if (col === "ViewingRequests" || col === "RentalApplications") return qaIds.has(data.listing_id);
  if (col === "Maintenance") return isQaMaintenance(data, qaIds);
  return false;
}

function printSummary(plan, out = console.log) {
  out(`Project: ${plan.project}`);
  out("QA listings (id | title):");
  for (const l of plan.listings) out(`  ${l.id} | ${l.title}`);
  for (const [k, v] of Object.entries(plan.counts)) out(`${k}=${v}`);
  out("Report only (not deleted):");
  for (const [k, v] of Object.entries(plan.reportOnly)) out(`  ${k}=${v}`);
}

function stamp() {
  return new Date().toISOString().replace(/[:.]/g, "-");
}

async function readAll(db) {
  const privateListings = [];
  for (const d of (await db.collectionGroup("properties").get()).docs) {
    const owner = d.ref.parent.parent;
    if (!owner || owner.parent.id !== "Users") continue;
    privateListings.push({ owner: owner.id, id: d.id, data: d.data() });
  }
  const asMap = async (c) => new Map((await db.collection(c).get()).docs.map((d) => [d.id, d.data()]));
  const asList = async (c) => (await db.collection(c).get()).docs.map((d) => ({ id: d.id, data: d.data() }));
  const notifications = (await db.collectionGroup("notifications").get()).docs.map((d) => ({ path: d.ref.path, data: d.data() }));
  return {
    privateListings,
    publicListings: await asMap("Properties"),
    moderation: await asMap("PropertyModeration"),
    owners: await asMap("PropertyOwners"),
    viewings: await asList("ViewingRequests"),
    applications: await asList("RentalApplications"),
    maintenance: await asList("Maintenance"),
    leases: await asList("Leases"),
    notifications,
  };
}

async function backup(db, bucket, plan, dir) {
  fs.mkdirSync(path.join(dir, "storage"), { recursive: true });
  const docs = {};
  for (const p of plan.docs) {
    const snap = await db.doc(p).get();
    if (snap.exists) docs[p] = snap.data();
  }
  fs.writeFileSync(path.join(dir, "firestore_docs.json"), JSON.stringify(docs, null, 2));
  for (const name of plan.files) {
    const dest = path.join(dir, "storage", ...name.split("/"));
    fs.mkdirSync(path.dirname(dest), { recursive: true });
    await bucket.file(name).download({ destination: dest });
  }
  return Object.keys(docs).length;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const { initializeApp } = require("firebase-admin/app");
  const { getFirestore } = require("firebase-admin/firestore");
  const { getStorage } = require("firebase-admin/storage");
  const { readOnly } = require("./read_only");
  const app = initializeApp({ projectId: args.project, storageBucket: `${args.project}.firebasestorage.app` });
  const bucket = getStorage(app).bucket();
  const runDir = path.join(args.backupDir, `${args.execute ? "execute" : "dryrun"}-${stamp()}`);

  if (!args.execute) {
    const db = readOnly(getFirestore(app));
    const data = await readAll(db);
    const [files] = await bucket.getFiles({ prefix: PREFIX });
    const plan = buildPlan({ ...data, objectNames: files.map((f) => f.name) });
    const saved = await backup(db, bucket, plan, runDir);
    fs.writeFileSync(path.join(runDir, "plan.json"), JSON.stringify(plan, null, 2));
    printSummary(plan);
    console.log(`Backup: ${saved} docs and ${plan.files.length} files in ${runDir}`);
    console.log("Dry run: nothing was deleted.");
    return;
  }

  const plan = JSON.parse(fs.readFileSync(args.plan, "utf8"));
  if (plan.project !== ALLOWED_PROJECT) throw new Error("Refusing: the plan is not for tashil-aqar-dev.");
  const bad = plan.docs.filter((p) => !allowedDocPath(p));
  if (bad.length) throw new Error(`Refusing: the plan lists ${bad.length} doc(s) this script never deletes.`);
  if (plan.files.some((n) => !splitPath(n))) throw new Error("Refusing: the plan lists a file outside public/listings/.");
  const db = getFirestore(app);
  await backup(db, bucket, plan, runDir);
  let deletedDocs = 0;
  let skipped = 0;
  for (const p of plan.docs) {
    const snap = await db.doc(p).get();
    if (!snap.exists) continue;
    if (!stillQa(p, snap.data(), plan)) { skipped += 1; continue; }
    await db.doc(p).delete();
    deletedDocs += 1;
  }
  const qaFolders = new Set(plan.listings.map((l) => `${PREFIX}${l.owner}/${l.id}/`));
  let deletedFiles = 0;
  for (const name of plan.files) {
    if (![...qaFolders].some((f) => name.startsWith(f))) { skipped += 1; continue; }
    const file = bucket.file(name);
    const [exists] = await file.exists();
    if (!exists) continue;
    await file.delete();
    deletedFiles += 1;
  }
  console.log(`Deleted docs=${deletedDocs} files=${deletedFiles} skipped=${skipped}. Backup in ${runDir}`);
}

if (require.main === module) {
  main().catch((e) => {
    console.error(String(e && e.message ? e.message : e).split("\n")[0]);
    process.exit(1);
  });
}

module.exports = { parseArgs, isQaListing, isQaMaintenance, buildPlan, allowedDocPath, stillQa, splitPath, ALLOWED_PROJECT };
