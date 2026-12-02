// TAQ-266: decision notifications carry the listing's title.
const test = require("node:test");
const assert = require("node:assert");
const { withListingTitle, listingTitles } = require("../notification_text");

const body = { ar: "تعذر قبول طلب المعاينة الخاص بك هذه المرة.", en: "Your viewing request could not be accepted this time.", hi: "अस्वीकार" };

test("TAQ-266: the body names the listing in each language, falling back to English", () => {
  const out = withListingTitle(body, { ar: "شقة المارينا", en: "Marina 2BR" });
  assert.strictEqual(out.ar, `${body.ar} (شقة المارينا)`);
  assert.strictEqual(out.en, `${body.en} (Marina 2BR)`);
  assert.strictEqual(out.hi, `${body.hi} (Marina 2BR)`);
});

test("TAQ-266: no title leaves the body as it was", () => {
  assert.deepStrictEqual(withListingTitle(body, {}), body);
  assert.deepStrictEqual(withListingTitle(body, undefined), body);
  assert.deepStrictEqual(listingTitles({ ar: "  ", en: 5 }), {});
});

test("TAQ-266: titles are trimmed and capped", () => {
  assert.deepStrictEqual(listingTitles({ en: "  Marina   2BR ", ar: "x".repeat(300) }), { en: "Marina 2BR", ar: "x".repeat(200) });
});