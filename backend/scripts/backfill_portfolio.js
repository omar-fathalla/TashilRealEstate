#!/usr/bin/env node
/**
 * Backfill of the owner portfolio summaries (TAQ-460, Retest 23 O1). Dry run by default.
 *
 * Owners whose listings predate the portfolio functions (TAQ-450) have no or only some
 * `Users/{uid}/portfolio_summary/*` docs, so `_total` covered only part of the portfolio. This script
 * runs the same per-owner recompute the daily job runs (portfolio_summary.recomputeOwner): one summary
 * per live listing, orphan summaries (deleted, demo or missing listings) removed, then `_total`.
 * It writes only `Users/{uid}/portfolio_summary/*`, never a listing, lease, transaction or user doc.
 * Unchanged summaries are not rewritten, so it is safe to run again (a second run writes 0).
 *
 *   node scripts/backfill_portfolio.js --project tashil-aqar-dev            # dry run: counts only
 *   node scripts/backfill_portfolio.js --project tashil-aqar-dev --write    # real run
 *
 * Production (the `prod` alias in .firebaserc) is refused unless `--prod` is passed and
 * BACKFILL_PROD_OK equals the project id; it must only be run with the product owner's own approval at
 * release time. Any other project except demo- projects and tashil-aqar-dev is refused before
 * anything is read. The dry run goes through a read-only Firestore wrapper, so it cannot write.
 *
 * Output: counts before (owners, listings, summaries, owners out of step), the plan (summaries to
 * create, update, delete; totals to write), and, after a real run, the same counts again. Ids and
 * counts only; no listing content, no tenant data. Credentials: Application Default Credentials.
 */
const { initializeApp, getApps } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { readOnly } = require("./read_only");
const { prodProjectsFromConfig } = require("./prod_projects");

const DEV_PROJECTS = ["tashil-aqar-dev"];
/** Never a target, whatever the flags (an unrelated project). */
const NEVER = ["tashil-dev"];

function parseArgs(argv) {
  const args = { project: "", write: false, prod: false };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--project") args.project = argv[++i] || "";
    else if (arg.startsWith("--project=")) args.project = arg.slice("--project=".length);
    else if (arg === "--write") args.write = true;
    else if (arg === "--prod") args.prod = true;
    else throw new Error(`Unknown argument: ${arg}`);
  }
  if (!args.project) throw new Error("--project is required");
  return args;
}

function resolveTarget(project, { prod = false, confirm = "", prodProjects = prodProjectsFromConfig() } = {}) {
  if (NEVER.includes(project)) throw new Error(`Refusing to run against "${project}".`);
  if (prodProjects.includes(project)) {
    if (!prod) throw new Error(`Refusing to run against "${project}": it is the production project. It needs the product owner's approval at release time, --prod and BACKFILL_PROD_OK=${project}.`);
    if (confirm !== project) throw new Error(`Refusing to run against "${project}": set BACKFILL_PROD_OK=${project} to confirm the production backfill.`);
    return project;
  }
  if (prod) throw new Error(`Refusing to run against "${project}": --prod is only for the production project.`);
  if (project.startsWith("demo-") || DEV_PROJECTS.includes(project)) return project;
  throw new Error(`Refusing to run against "${project}": the portfolio backfill runs on demo- projects, ${DEV_PROJECTS.join(", ")} and, with --prod, the production project.`);
}

/** Counts per owner: live listings, summaries (not _total/_heal), whether a total exists, out of step. */
async function snapshotCounts(db, ps) {
  const owners = await ps.ownersWithProperties(db);
  const out = { owners: owners.length, listings: 0, summaries: 0, totals: 0, ownersOutOfStep: 0, outOfStep: [] };
  for (const uid of owners.sort()) {
    const ids = await ps.liveListingIds(db, uid);
    const docs = (await db.collection("Users").doc(uid).collection(ps.SUMMARY).select().get()).docs;
    const summaries = docs.filter((d) => !d.id.startsWith("_")).length;
    out.listings += ids.size;
    out.summaries += summaries;
    if (docs.some((d) => d.id === ps.TOTAL_ID)) out.totals += 1;
    if (await ps.summariesOutOfStep(db, uid) || (ids.size > 0 && !docs.some((d) => d.id === ps.TOTAL_ID))) {
      out.ownersOutOfStep += 1;
      out.outOfStep.push({ uid, listings: ids.size, summaries });
    }
  }
  return out;
}

/** Deps that classify each write as create / update / delete; `real` deps also perform it. */
function recordingDeps(existing, real) {
  const plan = { create: 0, update: 0, delete: 0, totals: 0, paths: [] };
  const kind = (ref) => (existing.has(ref.path) ? "update" : "create");
  return {
    plan,
    deps: {
      write: async (ref, data) => {
        if (ref.id.startsWith("_")) plan.totals += 1;
        else plan[kind(ref)] += 1;
        plan.paths.push(`${ref.id.startsWith("_") ? "total" : kind(ref)}:${ref.path}`);
        if (real) await real.write(ref, data);
      },
      remove: async (ref) => {
        plan.delete += 1;
        plan.paths.push(`delete:${ref.path}`);
        if (real) await real.remove(ref);
      },
    },
  };
}

async function backfill(db, ps, { write = false, nowMs = Date.now() } = {}) {
  const owners = (await ps.ownersWithProperties(db)).sort();
  const existing = new Set();
  for (const uid of owners) {
    for (const d of (await db.collection("Users").doc(uid).collection(ps.SUMMARY).select().get()).docs) existing.add(d.ref.path);
  }
  const real = write ? { write: (ref, data) => ref.set(data), remove: (ref) => ref.delete() } : null;
  const { plan, deps } = recordingDeps(existing, real);
  const failed = [];
  for (const uid of owners) {
    try {
      await ps.recomputeOwner(uid, { db, deps, nowMs });
    } catch (err) {
      failed.push({ uid, message: err && err.message });
    }
  }
  return { ...plan, failed };
}

async function main(argv, env = process.env, deps = {}) {
  let args;
  let projectId;
  try {
    args = parseArgs(argv);
    console.log(`Target project: ${args.project} (${args.write ? "WRITE: portfolio_summary only" : "dry run: no writes"})`);
    projectId = resolveTarget(args.project, { prod: args.prod, confirm: env.BACKFILL_PROD_OK || "", prodProjects: deps.prodProjects });
  } catch (err) {
    console.error(err.message);
    return 2;
  }
  let db = deps.db;
  if (!db) {
    if (!getApps().length) initializeApp({ projectId });
    db = getFirestore();
  }
  const ps = require("../portfolio_summary");
  const target = args.write ? db : readOnly(db);
  const before = await snapshotCounts(readOnly(db), ps);
  console.log("BEFORE", JSON.stringify(before));
  const plan = await backfill(target, ps, { write: args.write });
  const { paths, ...planCounts } = plan;
  console.log(args.write ? "WRITTEN" : "PLAN (dry run, nothing written)", JSON.stringify(planCounts));
  for (const p of paths) console.log(`  ${p}`);
  if (args.write) {
    const after = await snapshotCounts(readOnly(db), ps);
    console.log("AFTER", JSON.stringify(after));
    return plan.failed.length || after.ownersOutOfStep ? 1 : 0;
  }
  if (!args.write) console.log("Dry run: run again with --write to apply. Totals in the dry run are computed from the summaries as they are now.");
  return plan.failed.length ? 1 : 0;
}

if (require.main === module) {
  main(process.argv.slice(2)).then((code) => process.exit(code)).catch((err) => {
    console.error(err && err.stack ? err.stack : err);
    process.exit(1);
  });
}

module.exports = { parseArgs, resolveTarget, snapshotCounts, backfill, main };
