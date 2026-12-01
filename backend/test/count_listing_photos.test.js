const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const { parseArgs, countPhotos } = require("../scripts/count_listing_photos");

test("count_listing_photos refuses every project except exactly tashil-aqar-dev", () => {
  assert.deepStrictEqual(parseArgs(["--project", "tashil-aqar-dev"]).project, "tashil-aqar-dev");
  for (const p of ["tashil-proptech-os", "tashil-aqar-dev2", "tashil-aqar", "demo-x", ""]) {
    assert.throws(() => parseArgs(["--project", p]), /Refusing/);
  }
  assert.throws(() => parseArgs([]), /Refusing/);
});

test("count_listing_photos counts files, referenced and orphans per listing", () => {
  const url = (n) => `https://firebasestorage.googleapis.com/v0/b/x/o/${encodeURIComponent(n)}?alt=media&token=t`;
  const a1 = "public/listings/o1/prop-A/photo_1.jpg";
  const a2 = "public/listings/o1/prop-A/photo_2.jpg";
  const b1 = "public/listings/o2/prop-B/photo_3.jpg";
  const docs = new Map([["o1/prop-A", { imageUrls: [url(a1)], image: url(a1) }]]);
  assert.deepStrictEqual(countPhotos([a1, a2, b1, "other/x.jpg"], docs), [
    { listing: "prop-A", files: 2, referenced: 1, orphans: 1, docFound: true },
    { listing: "prop-B", files: 1, referenced: 0, orphans: 1, docFound: false },
  ]);
});

test("count_listing_photos only lists and reads: no write or delete calls", () => {
  const src = fs.readFileSync(path.join(__dirname, "../scripts/count_listing_photos.js"), "utf8");
  for (const w of [".delete(", ".set(", ".update(", ".save(", ".upload(", ".create(", "makePublic", "getSignedUrl"]) {
    assert.ok(!src.includes(w), w);
  }
});
