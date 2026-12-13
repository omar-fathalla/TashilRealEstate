/**
 * TAQ-355: removes lease records once the 7-year retention the privacy text promises is over.
 *
 * A lease is past retention when its `end_date` (YYYY-MM-DD) is before today minus 7 years. For each
 * such lease the daily job deletes, children first, its Invoices (`leaseId`), Transactions
 * (`leaseId`), Maintenance requests (`lease_id`) and RentRowStates (`lease_id`), then the lease.
 * Leases that are still open (draft, pending_tenant_approval, active) are never touched, whatever
 * their dates. Nothing is selected by user, so it also covers people who never deleted an account.
 *
 * Dry run is the default: the job only counts and logs. Deletion needs the function environment
 * variable RETENTION_PURGE_MODE=execute on that project. Every run writes one AuditLog entry with
 * counts only (no names, uids or amounts) and one log line.
 */
const { onSchedule } = require("firebase-functions/v2/scheduler");
const logger = require("firebase-functions/logger");
const { getFirestore } = require("firebase-admin/firestore");
const { writeAuditLog } = require("./audit_log");

const RETENTION_YEARS = 7;
const MAX_LEASES_PER_RUN = 200;
const DELETE_BATCH = 400;
const DATE_ONLY = /^\d{4}-\d{2}-\d{2}$/;
const OPEN_LEASE_STATUSES = ["draft", "pending_tenant_approval", "active"];
const CHILDREN = [
  { collection: "Invoices", field: "leaseId", key: "invoices" },
  { collection: "Transactions", field: "leaseId", key: "transactions" },
  { collection: "Maintenance", field: "lease_id", key: "maintenance" },
  { collection: "RentRowStates", field: "lease_id", key: "rent_rows" },
];

const deps = { now: () => Date.now() };

/** "execute" only for the exact value; anything else, unset included, is a dry run. */
function purgeMode(env = process.env) {
  return String(env.RETENTION_PURGE_MODE || "").trim().toLowerCase() === "execute" ? "execute" : "dry-run";
}

/** The date (YYYY-MM-DD, UTC) 7 years before [nowMs]. A lease ending before it is past retention. */
function cutoffDate(nowMs) {
  const d = new Date(nowMs);
  d.setUTCFullYear(d.getUTCFullYear() - RETENTION_YEARS);
  return d.toISOString().slice(0, 10);
}

async function removeDocs(db, refs) {
  for (let i = 0; i < refs.length; i += DELETE_BATCH) {
    const batch = db.batch();
    refs.slice(i, i + DELETE_BATCH).forEach((ref) => batch.delete(ref));
    await batch.commit();
  }
}

/**
 * Finds (and in execute mode deletes) the records past retention. Returns counts only.
 * One lease's failure is logged and skipped; the others still run.
 */
async function purgeExpiredLeaseRecords({ db = getFirestore(), nowMs = deps.now(), mode = purgeMode() } = {}) {
  const cutoff = cutoffDate(nowMs);
  const counts = { leases: 0, invoices: 0, transactions: 0, maintenance: 0, rent_rows: 0, skipped_open: 0, skipped_bad_date: 0, failed: 0 };
  const snap = await db.collection("Leases").where("end_date", "<", cutoff).orderBy("end_date").limit(MAX_LEASES_PER_RUN).get();
  for (const doc of snap.docs) {
    const lease = doc.data();
    if (typeof lease.end_date !== "string" || !DATE_ONLY.test(lease.end_date)) {
      counts.skipped_bad_date++;
      continue;
    }
    if (OPEN_LEASE_STATUSES.includes(lease.status)) {
      counts.skipped_open++;
      continue;
    }
    try {
      const found = {};
      for (const child of CHILDREN) {
        const rows = await db.collection(child.collection).where(child.field, "==", doc.id).get();
        found[child.key] = rows.docs.map((d) => d.ref);
      }
      if (mode === "execute") {
        for (const child of CHILDREN) await removeDocs(db, found[child.key]);
        await doc.ref.delete();
      }
      counts.leases++;
      for (const child of CHILDREN) counts[child.key] += found[child.key].length;
    } catch (err) {
      counts.failed++;
      logger.error("Retention purge failed for one lease", { leaseId: doc.id, error: err && err.message });
    }
  }
  return { mode, cutoff, counts, capped: snap.size >= MAX_LEASES_PER_RUN };
}

async function runRetentionPurge(options = {}) {
  const result = await purgeExpiredLeaseRecords(options);
  const action = result.mode === "execute" ? "retention_purge" : "retention_purge_dry_run";
  logger.info("Retention purge finished", { mode: result.mode, cutoff: result.cutoff, capped: result.capped, ...result.counts });
  await writeAuditLog({
    action,
    actorRole: "system",
    targetPath: "Leases",
    details: { mode: result.mode, cutoff: result.cutoff, capped: result.capped, ...result.counts },
  }, options.db);
  return result;
}

const purgeExpiredLeaseRecordsDaily = onSchedule(
  { schedule: "45 3 * * *", timeZone: "Africa/Cairo", maxInstances: 1, timeoutSeconds: 540 },
  async () => {
    await runRetentionPurge();
  }
);

module.exports = {
  RETENTION_YEARS,
  MAX_LEASES_PER_RUN,
  purgeMode,
  cutoffDate,
  purgeExpiredLeaseRecords,
  runRetentionPurge,
  purgeExpiredLeaseRecordsDaily,
  deps,
};
