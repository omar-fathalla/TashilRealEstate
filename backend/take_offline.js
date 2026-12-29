const { isDeepStrictEqual } = require("node:util");
const logger = require("firebase-functions/logger");

/** Waits before the 2nd, 3rd and 4th attempt; well inside the function's 60 s default timeout. */
const RETRY_DELAYS_MS = [500, 2000, 5000];

/** Replaced in tests, so they do not wait. */
const deps = { sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)) };

/**
 * TAQ-548: runs `attempt(isRetry)`, the write that takes a listing off the marketplace, up to four
 * times. The failure used to be logged and dropped, which left a deleted or unpublished listing
 * public until the owner's next edit. The last failure is thrown, so the run is reported as failed.
 */
async function retryTakeOffline(label, attempt) {
  for (let i = 0; ; i++) {
    try {
      return await attempt(i > 0);
    } catch (err) {
      if (i >= RETRY_DELAYS_MS.length) {
        logger.error(`${label}: still failing after ${i + 1} attempts`, err);
        throw err;
      }
      logger.warn(`${label}: attempt ${i + 1} failed, trying again`, err);
      await deps.sleep(RETRY_DELAYS_MS[i]);
    }
  }
}

/**
 * Whether the owner's private doc still says what it said in the event being handled. A retry runs
 * seconds later: if the owner has edited, restored or deleted the listing since, that newer event
 * decides, and the old one must not undo it. `ignoredFields` are those whose change starts no sync
 * of its own, so they must not stop the retry either.
 */
function sameOwnerState(eventSnap, currentSnap, ignoredFields) {
  const was = Boolean(eventSnap && eventSnap.exists);
  const is = Boolean(currentSnap && currentSnap.exists);
  if (!was || !is) return was === is;
  const ignore = new Set(ignoredFields);
  const rest = (snap) => Object.fromEntries(Object.entries(snap.data() || {}).filter(([key]) => !ignore.has(key)));
  return isDeepStrictEqual(rest(eventSnap), rest(currentSnap));
}

module.exports = { RETRY_DELAYS_MS, deps, retryTakeOffline, sameOwnerState };
