const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("fs");
const path = require("path");

const root = path.join(__dirname, "..", "..");
const read = (p) => fs.readFileSync(path.join(root, p), "utf8");

test("TAQ-350: only the dev flavor declares a verified app link, for the dev site's /property/ paths", () => {
  const dev = read("frontend/android/app/src/dev/AndroidManifest.xml");
  assert.match(dev, /android:autoVerify="true"/);
  assert.match(dev, /android:host="tashil-aqar-dev\.web\.app" android:pathPrefix="\/property\/"/);
  assert.ok(!read("frontend/android/app/src/main/AndroidManifest.xml").includes("autoVerify"), "prod waits for approval");
});

test("TAQ-350: assetlinks.json names the dev package and a SHA-256 certificate, served at /.well-known/", () => {
  const links = JSON.parse(read("frontend/web/well-known-assetlinks.json"));
  assert.equal(links.length, 1);
  assert.equal(links[0].target.package_name, "com.tashil.aqar.dev");
  assert.deepEqual(links[0].relation, ["delegate_permission/common.handle_all_urls"]);
  for (const fp of links[0].target.sha256_cert_fingerprints) assert.match(fp, /^([0-9A-F]{2}:){31}[0-9A-F]{2}$/);
  const hosting = JSON.parse(read("firebase.json")).hosting;
  const at = hosting.rewrites.findIndex((r) => r.source === "/.well-known/assetlinks.json");
  assert.ok(at >= 0 && at < hosting.rewrites.findIndex((r) => r.source === "**"));
  assert.equal(hosting.rewrites[at].destination, "/well-known-assetlinks.json");
});

test("TAQ-340: the dev bucket CORS allows only the dev site origins, read-only, and the script refuses other projects", () => {
  const script = require("../scripts/set_dev_storage_cors");
  const cors = script.loadCors();
  assert.deepEqual(cors[0].origin, ["https://tashil-aqar-dev.web.app", "https://tashil-aqar-dev.firebaseapp.com"]);
  assert.deepEqual(cors[0].method, ["GET", "HEAD"]);
  assert.throws(() => script.parseArgs(["--project", "another-project"]), /Refusing/);
  assert.throws(() => script.parseArgs([]), /Refusing/);
  assert.deepEqual(script.parseArgs(["--project", "tashil-aqar-dev"]), { project: "tashil-aqar-dev", apply: false });
  assert.equal(script.parseArgs(["--project", "tashil-aqar-dev", "--apply"]).apply, true);
});
