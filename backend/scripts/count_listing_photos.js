#!/usr/bin/env node
/**
 * TAQ-299: counts listing photos in Storage, read-only, for retests (reviewers get 403 on the
 * bucket).
 *
 *   node scripts/count_listing_photos.js --project tashil-aqar-dev [--listing <propertyId>]
 *
 * Refuses unless the project is exactly tashil-aqar-dev. Only lists Storage objects under
 * public/listings/ and reads the owner's listing docs (Users/{owner}/properties/{id}); it never
 * writes or deletes. It prints only counts per listing id: files in Storage, how many of them the
 * listing doc references, and the unreferenced (orphan) files. No URLs, tokens, owner ids or other
 * user data are printed. Credentials come from Application Default Credentials.
 */
const ALLOWED_PROJECT = "tashil-aqar-dev";
const PREFIX = "public/listings/";

function parseArgs(argv) {
  const args = { project: "", listing: "" };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--project") args.project = argv[++i] || "";
    else if (arg.startsWith("--project=")) args.project = arg.slice("--project=".length);
    else if (arg === "--listing") args.listing = argv[++i] || "";
    else throw new Error(`Unknown argument: ${arg}`);
  }
  if (args.project !== ALLOWED_PROJECT) {
    throw new Error(`Refusing: --project must be exactly ${ALLOWED_PROJECT}.`);
  }
  return args;
}

/** public/listings/<owner>/<listing>/<file> -> { owner, listing, file }, or null. */
function splitPath(name) {
  if (!name.startsWith(PREFIX)) return null;
  const parts = name.slice(PREFIX.length).split("/");
  if (parts.length !== 3 || !parts[2]) return null;
  return { owner: parts[0], listing: parts[1], file: parts[2] };
}

/** The Storage object names a listing doc's photo URLs point to. */
function referencedNames(doc) {
  const urls = [...(Array.isArray(doc?.imageUrls) ? doc.imageUrls : []), doc?.image].filter((u) => typeof u === "string");
  const names = new Set();
  for (const url of urls) {
    const m = url.match(/\/o\/([^?]+)/);
    if (m) names.add(decodeURIComponent(m[1]));
  }
  return names;
}

/**
 * Per listing id: { files, referenced, orphans, docFound }. [objectNames] are Storage object
 * names; [docs] maps "<owner>/<listing>" to the listing doc data (or undefined when missing).
 */
function countPhotos(objectNames, docs) {
  const byListing = {};
  for (const name of objectNames) {
    const p = splitPath(name);
    if (!p) continue;
    const key = `${p.owner}/${p.listing}`;
    (byListing[key] ??= { listing: p.listing, names: [] }).names.push(name);
  }
  const rows = [];
  for (const [key, { listing, names }] of Object.entries(byListing)) {
    const doc = docs.get(key);
    const refs = referencedNames(doc);
    const referenced = names.filter((n) => refs.has(n)).length;
    rows.push({ listing, files: names.length, referenced, orphans: names.length - referenced, docFound: doc !== undefined });
  }
  return rows.sort((a, b) => a.listing.localeCompare(b.listing));
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const { initializeApp } = require("firebase-admin/app");
  const { getFirestore } = require("firebase-admin/firestore");
  const { getStorage } = require("firebase-admin/storage");
  const { readOnly } = require("./read_only");
  const app = initializeApp({ projectId: args.project, storageBucket: `${args.project}.firebasestorage.app` });
  const db = readOnly(getFirestore(app));
  const [files] = await getStorage(app).bucket().getFiles({ prefix: PREFIX });
  const names = files.map((f) => f.name).filter((n) => !args.listing || splitPath(n)?.listing === args.listing);
  const seen = {};
  for (const name of names) {
    const p = splitPath(name);
    const key = p && `${p.owner}/${p.listing}`;
    if (!p || key in seen) continue;
    const snap = await db.collection("Users").doc(p.owner).collection("properties").doc(p.listing).get();
    seen[key] = snap.exists ? snap.data() : undefined;
  }
  const rows = countPhotos(names, new Map(Object.entries(seen)));
  console.log("listing_id files referenced orphans doc");
  for (const r of rows) console.log(`${r.listing} ${r.files} ${r.referenced} ${r.orphans} ${r.docFound ? "yes" : "missing"}`);
  const sum = (k) => rows.reduce((t, r) => t + r[k], 0);
  console.log(`TOTAL listings=${rows.length} files=${sum("files")} referenced=${sum("referenced")} orphans=${sum("orphans")}`);
}

if (require.main === module) {
  main().catch((e) => {
    console.error(String(e && e.message ? e.message : e).split("\n")[0]);
    process.exit(1);
  });
}

module.exports = { parseArgs, splitPath, referencedNames, countPhotos, ALLOWED_PROJECT };
