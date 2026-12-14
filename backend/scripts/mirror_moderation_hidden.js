#!/usr/bin/env node
/**
 * TAQ-482: one-off mirror of the moderation hold onto the owner's private doc, for listings that were
 * already held before reconcilePropertyModeration started writing `moderation_hidden`. Dry run by default.
 *
 * For every PropertyModeration/{id}: the owner comes from Properties/{id}.owner_id, else from the
 * PropertyOwners registry. Users/{owner}/properties/{id} then gets `moderation_hidden: true` when the
 * moderation doc says hidden, and loses a stale `moderation_hidden` when it does not. A private doc that
 * is missing or flagged id_conflict is skipped. It writes only that one field, never a public listing,
 * a moderation doc or anything else, and unchanged docs are not rewritten (a second run writes 0).
 *
 *   node scripts/mirror_moderation_hidden.js --project tashil-aqar-dev            # dry run: counts only
 *   node scripts/mirror_moderation_hidden.js --project tashil-aqar-dev --write    # real run
 *   node scripts/mirror_moderation_hidden.js --project tashil-aqar-dev --undo     # dry run of the undo
 *   node scripts/mirror_moderation_hidden.js --project tashil-aqar-dev --undo --write
 *
 * --undo removes `moderation_hidden` from the private doc of every moderated listing (the state before
 * TAQ-482). Allowlist: demo- projects and tashil-aqar-dev. Production (the `prod` alias in .firebaserc)
 * is refused unless --prod is passed and MIRROR_PROD_OK equals the project id; it must only be run with
 * the product owner's own approval. Any other project is refused before anything is read. The dry run
 * goes through a read-only Firestore wrapper, so it cannot write. Output: counts and ids only.
 */
const { initializeApp, getApps } = require("firebase-admin/app");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { readOnly } = require("./read_only");
const { prodProjectsFromConfig } = require("./prod_projects");

const DEV_PROJECTS = ["tashil-aqar-dev"];
const FIELD = "moderation_hidden";

function parseArgs(argv) {
  const args = { project: "", write: false, undo: false, prod: false };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--project") args.project = argv[++i] || "";
    else if (arg.startsWith("--project=")) args.project = arg.slice("--project=".length);
    else if (arg === "--write") args.write = true;
    else if (arg === "--undo") args.undo = true;
    else if (arg === "--prod") args.prod = true;
    else throw new Error(`Unknown argument: ${arg}`);
  }
  if (!args.project) throw new Error("--project is required");
  return args;
}

function resolveTarget(project, { prod = false, confirm = "", prodProjects = prodProjectsFromConfig() } = {}) {
  if (prodProjects.includes(project)) {
    if (!prod) throw new Error(`Refusing to run against "${project}": it is the production project. It needs the product owner's own approval, --prod and MIRROR_PROD_OK=${project}.`);
    if (confirm !== project) throw new Error(`Refusing to run against "${project}": set MIRROR_PROD_OK=${project} to confirm.`);
    return project;
  }
  if (prod) throw new Error(`Refusing to run against "${project}": --prod is only for the production project.`);
  if (project.startsWith("demo-") || DEV_PROJECTS.includes(project)) return project;
  throw new Error(`Refusing to run against "${project}": this script runs on demo- projects, ${DEV_PROJECTS.join(", ")} and, with --prod, the production project.`);
}

async function ownerOf(db, propertyId) {
  const pub = await db.collection("Properties").doc(propertyId).get();
  if (pub.exists && pub.get("owner_id")) return pub.get("owner_id");
  const reg = await db.collection("PropertyOwners").doc(propertyId).get();
  return reg.exists ? reg.get("owner_id") || "" : "";
}

/** Plans (and with write: true applies) the mirror, or its undo. Counts and ids only. */
async function mirror(db, { write = false, undo = false } = {}) {
  const out = { moderation_docs: 0, held: 0, set: 0, clear: 0, unchanged: 0, skipped_no_owner: 0, skipped_no_private: 0, skipped_id_conflict: 0, failed: [], changes: [] };
  const snap = await db.collection("PropertyModeration").get();
  for (const doc of snap.docs) {
    out.moderation_docs += 1;
    const hidden = doc.get("hidden") === true;
    if (hidden) out.held += 1;
    try {
      const ownerId = await ownerOf(db, doc.id);
      if (!ownerId) { out.skipped_no_owner += 1; continue; }
      const ref = db.doc(`Users/${ownerId}/properties/${doc.id}`);
      const priv = await ref.get();
      if (!priv.exists) { out.skipped_no_private += 1; continue; }
      if (priv.get("id_conflict") === true) { out.skipped_id_conflict += 1; continue; }
      const stored = priv.get(FIELD);
      const want = undo ? undefined : (hidden ? true : undefined);
      if (stored === want) { out.unchanged += 1; continue; }
      if (want === true) out.set += 1; else out.clear += 1;
      out.changes.push(`${want === true ? "set" : "clear"}:${ref.path}`);
      if (write) await ref.update({ [FIELD]: want === true ? true : FieldValue.delete() });
    } catch (err) {
      out.failed.push({ id: doc.id, message: err && err.message });
    }
  }
  return out;
}

async function main(argv, env = process.env, deps = {}) {
  let args;
  let projectId;
  try {
    args = parseArgs(argv);
    console.log(`Target project: ${args.project} (${args.undo ? "UNDO, " : ""}${args.write ? "WRITE: owner-doc moderation_hidden only" : "dry run: no writes"})`);
    projectId = resolveTarget(args.project, { prod: args.prod, confirm: env.MIRROR_PROD_OK || "", prodProjects: deps.prodProjects });
  } catch (err) {
    console.error(err.message);
    return 2;
  }
  let db = deps.db;
  if (!db) {
    if (!getApps().length) initializeApp({ projectId });
    db = getFirestore();
  }
  const result = await mirror(args.write ? db : readOnly(db), { write: args.write, undo: args.undo });
  const { changes, ...counts } = result;
  console.log(args.write ? "WRITTEN" : "PLAN (dry run, nothing written)", JSON.stringify(counts));
  for (const c of changes) console.log(`  ${c}`);
  if (args.write) {
    const check = await mirror(readOnly(db), { write: false, undo: args.undo });
    console.log("AFTER (a re-run would change)", JSON.stringify({ set: check.set, clear: check.clear, unchanged: check.unchanged }));
  }
  return result.failed.length ? 1 : 0;
}

if (require.main === module) {
  main(process.argv.slice(2)).then((code) => process.exit(code)).catch((err) => {
    console.error(err && err.stack ? err.stack : err);
    process.exit(1);
  });
}

module.exports = { parseArgs, resolveTarget, mirror, main, DEV_PROJECTS };
