const test = require("node:test");
const assert = require("node:assert/strict");
const { RETRY_DELAYS_MS, deps, retryTakeOffline, sameOwnerState } = require("../take_offline");

// TAQ-548: a failed write that takes a listing offline is tried again, never dropped.

const snap = (data) => ({ exists: data !== null, data: () => data });

test.describe("retryTakeOffline", () => {
  const realSleep = deps.sleep;
  let waits;
  test.beforeEach(() => {
    waits = [];
    deps.sleep = async (ms) => { waits.push(ms); };
  });
  test.after(() => { deps.sleep = realSleep; });

  test("a write that works runs once, with no wait", async () => {
    const calls = [];
    assert.equal(await retryTakeOffline("x", async (isRetry) => { calls.push(isRetry); return true; }), true);
    assert.deepEqual(calls, [false]);
    assert.deepEqual(waits, []);
  });

  test("a write that fails twice is tried again until it works", async () => {
    const calls = [];
    await retryTakeOffline("x", async (isRetry) => {
      calls.push(isRetry);
      if (calls.length < 3) throw new Error("unavailable");
    });
    assert.deepEqual(calls, [false, true, true]);
    assert.deepEqual(waits, RETRY_DELAYS_MS.slice(0, 2));
  });

  test("a write that never works ends in the last error", async () => {
    let calls = 0;
    await assert.rejects(retryTakeOffline("x", async () => { calls++; throw new Error(`fail ${calls}`); }), /fail 4/);
    assert.equal(calls, 4);
    assert.deepEqual(waits, RETRY_DELAYS_MS);
  });
});

test("sameOwnerState: an owner edit, a restore or a delete stops the retry; ignored fields do not", () => {
  const event = snap({ isPublished: false, updatedAt: 1 });
  const ignored = ["updatedAt", "moderation_hidden"];
  assert.equal(sameOwnerState(event, snap({ isPublished: false, updatedAt: 1 }), ignored), true);
  assert.equal(sameOwnerState(event, snap({ isPublished: false, updatedAt: 2, moderation_hidden: true }), ignored), true);
  assert.equal(sameOwnerState(event, snap({ isPublished: true, updatedAt: 2 }), ignored), false);
  assert.equal(sameOwnerState(event, snap(null), ignored), false);
  assert.equal(sameOwnerState(snap(null), snap(null), ignored), true);
  assert.equal(sameOwnerState(snap(null), snap({ isPublished: true }), ignored), false);
});
