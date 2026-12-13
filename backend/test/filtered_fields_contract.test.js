const fs = require("fs");
const path = require("path");
const test = require("node:test");
const assert = require("node:assert/strict");
process.env.GCLOUD_PROJECT = process.env.GCLOUD_PROJECT || "demo-tashil-test";
const { sanitizeForMarketplace } = require("../index");
const { filteredTextFields } = require("../listing_contact");

// TAQ-446: the app's forms must warn about every text the server can change. The list the app's tests use
// (frontend/test/fixtures/public_text_filtered_fields.json) is checked here against what the server really
// does: every owner field is given a phone number, sanitizeForMarketplace is run, and the fields whose text
// came out changed are the ones the owner has to be told about. A new filtered field fails this test until
// the fixture, the app's hints and its l10n names are added.
const FIXTURE = path.join(__dirname, "..", "..", "frontend", "test", "fixtures", "public_text_filtered_fields.json");
const PHONE = "01012345678";
const TEXT = `before ${PHONE} after`;
const LOCALIZED = { ar: TEXT, en: TEXT, hi: TEXT };

// Every key a listing's private doc can hold (ManagedPropertyModel.toMap plus the server's own keys).
const OWNER_KEYS = [
  "amenitiesMap", "archivedInstallments", "areaSqM", "bathrooms", "bedrooms", "buildingAge", "buildingName",
  "cityCode", "countryCode", "currencyCode", "descriptions", "floor", "id", "image", "imageUrls", "installments",
  "isFurnished", "isNegotiable", "isPublished", "leaseEndDate", "leaseStartDate", "locations", "owner_id",
  "pricePerMonth", "propertyTypeCode", "rentalStatus", "securityDeposit", "tenantName", "tenantPhone", "titles",
  "unitNumber", "title", "description", "location",
];

function ownerDoc() {
  // Codes, ids and image refs are not free text: they hold valid values, so only real text fields can change.
  const doc = {
    id: "prop-x", countryCode: "EG", currencyCode: "EGP", cityCode: "cairo", propertyTypeCode: "apartment",
    owner_id: "owner-1", image: "", pricePerMonth: 9000, imageUrls: [],
  };
  for (const key of OWNER_KEYS) {
    if (key in doc) continue;
    doc[key] = ["titles", "descriptions", "locations"].includes(key) ? { ...LOCALIZED } : TEXT;
  }
  return doc;
}

const changed = (value) => {
  if (typeof value === "string") return !value.includes(PHONE);
  if (value && typeof value === "object" && !Array.isArray(value)) return Object.values(value).some((v) => typeof v === "string" && !v.includes(PHONE));
  return false;
};

test("the fixture lists exactly the owner texts the server changes", () => {
  const owner = ownerDoc();
  const listing = sanitizeForMarketplace(owner, "owner-1", "prop-x");
  const probed = Object.keys(listing).filter((key) => key in owner && changed(listing[key]) && JSON.stringify(owner[key]).includes(PHONE));
  const fixture = JSON.parse(fs.readFileSync(FIXTURE, "utf8"));
  assert.deepEqual([...probed].sort(), [...fixture].sort(), "sanitizeForMarketplace changed a different set of fields than the fixture lists");
  assert.deepEqual([...filteredTextFields(owner)].sort(), [...fixture].sort(), "filteredTextFields (the notice the server writes) differs from the fixture");
});

test("a text without a phone number changes nothing, so no field is flagged", () => {
  const clean = { ...ownerDoc(), titles: { ar: "شقة", en: "Flat", hi: "x" }, descriptions: { ar: "a", en: "b", hi: "c" }, locations: { ar: "a", en: "b", hi: "c" }, buildingName: "Tower" };
  assert.deepEqual(filteredTextFields(clean), []);
});