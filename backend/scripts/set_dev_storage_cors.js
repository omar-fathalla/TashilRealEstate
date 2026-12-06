/**
 * TAQ-340: sets the CORS rules of the dev Storage bucket from storage-cors.dev.json, so the dev
 * web app can read listing photos without console CORS errors.
 *
 *   node scripts/set_dev_storage_cors.js --project tashil-aqar-dev            (dry run: prints current and new)
 *   node scripts/set_dev_storage_cors.js --project tashil-aqar-dev --apply    (writes the bucket CORS)
 *
 * Refuses unless the project is exactly tashil-aqar-dev. Touches bucket metadata only, never
 * objects. Uses the machine's Application Default Credentials.
 */
const path = require("path");
const fs = require("fs");

const ALLOWED_PROJECT = "tashil-aqar-dev";
const CORS_FILE = path.join(__dirname, "..", "storage-cors.dev.json");

function parseArgs(argv) {
  const args = { project: "", apply: false };
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === "--project") args.project = argv[++i] || "";
    else if (argv[i] === "--apply") args.apply = true;
    else throw new Error(`Unknown argument: ${argv[i]}`);
  }
  if (args.project !== ALLOWED_PROJECT) throw new Error(`Refusing: --project must be ${ALLOWED_PROJECT}.`);
  return args;
}

function loadCors(file = CORS_FILE) {
  const cors = JSON.parse(fs.readFileSync(file, "utf8"));
  for (const rule of cors) {
    for (const origin of rule.origin) {
      if (!/^https:\/\/tashil-aqar-dev\.(web\.app|firebaseapp\.com)$/.test(origin)) throw new Error(`Origin not allowed: ${origin}`);
    }
    for (const method of rule.method) if (!["GET", "HEAD"].includes(method)) throw new Error(`Method not allowed: ${method}`);
  }
  return cors;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const cors = loadCors();
  const { initializeApp } = require("firebase-admin/app");
  const { getStorage } = require("firebase-admin/storage");
  const app = initializeApp({ projectId: args.project, storageBucket: `${args.project}.firebasestorage.app` });
  const bucket = getStorage(app).bucket();
  const [before] = await bucket.getMetadata();
  console.log(`bucket ${bucket.name}`);
  console.log(`current cors: ${JSON.stringify(before.cors || [])}`);
  console.log(`new cors:     ${JSON.stringify(cors)}`);
  if (!args.apply) {
    console.log("dry run; pass --apply to write");
    return;
  }
  await bucket.setCorsConfiguration(cors);
  const [after] = await bucket.getMetadata();
  console.log(`applied cors: ${JSON.stringify(after.cors || [])}`);
}

if (require.main === module) {
  main().catch((error) => {
    console.error(error.message);
    process.exit(1);
  });
}

module.exports = { parseArgs, loadCors, ALLOWED_PROJECT, CORS_FILE };
