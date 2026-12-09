const fs = require("fs");
const path = require("path");
const test = require("node:test");
const assert = require("node:assert/strict");
process.env.GCLOUD_PROJECT = process.env.GCLOUD_PROJECT || "demo-tashil-test";
const { sanitizeForMarketplace, agencyListingIdentity } = require("../index");

const BUCKET = `${process.env.GCLOUD_PROJECT}.appspot.com`;
const PROJECT_IMAGE = `https://firebasestorage.googleapis.com/v0/b/${BUCKET}/o/listings%2Fprop-1%2Fliving.jpg?alt=media`;

const PUBLIC_FIELDS = [
  "id", "owner_id", "countryCode", "currencyCode", "titles", "descriptions", "locations",
  "cityCode", "propertyTypeCode", "buildingName", "pricePerMonth", "bedrooms", "bathrooms",
  "areaSqM", "image", "imageUrls", "amenitiesMap", "isFurnished", "agencyNames", "agencyPhone",
  "rating", "isFeatured", "is_published", "status", "updated_at", "verified", "moderation_hidden",
].sort();

const ownerProperty = {
  id: "prop-1",
  countryCode: "AE",
  currencyCode: "EGP",
  titles: { ar: "شقة", en: "Apartment", hi: "अपार्टमेंट", ownerPhone: "+971500000001" },
  descriptions: { ar: "وصف", en: "Description", hi: "विवरण", tenant: { name: "T" } },
  locations: { ar: "دبي مارينا", en: "Dubai Marina", hi: "दुबई मरीना" },
  cityCode: "dubai",
  pricePerMonth: 9000,
  imageUrls: [
    PROJECT_IMAGE,
    "https://images.unsplash.com/photo-1",
    "https://firebasestorage.googleapis.com/v0/b/demo.appspot.com/o/users%2Fowner%2Femirates-id.jpg?alt=media",
    "http://insecure.example.com/a.jpg",
    "blob:https://tashilaqar.com/1234",
    "data:application/pdf;base64,AAAA",
    "data:image/jpeg;base64,/9j/AAAA",
    "assets/images/properties/prop_eg_6_1.jpg",
  ],
  amenitiesMap: { ar: ["مسبح"], en: ["Pool", 42], hi: ["पूल"], secret: ["x"] },
  agencyNames: { ar: "رقم المالك 0501234567", en: "Owner direct", hi: "x" },
  agencyPhone: "+971500000001",
  ownerPhone: "+971500000001",
  ownerEmail: "owner@example.com",
  tenantName: "Tenant",
  tenantPhone: "+971500000002",
  unitNumber: "PH-4502",
  installments: [{ amount: 9000 }],
  archivedInstallments: [],
  leaseStartDate: "2026-01-01",
  notes: "private",
  iban: "AE070331234567890123456",
  isPublished: true,
  rentalStatus: "available",
};

test("TAQ-18: only allowlisted fields reach the public listing", () => {
  const out = sanitizeForMarketplace(ownerProperty, "owner", "prop-1");
  assert.deepEqual(Object.keys(out).sort(), PUBLIC_FIELDS);
});

test("TAQ-18: nested localized maps keep only ar/en/hi strings", () => {
  const out = sanitizeForMarketplace(ownerProperty, "owner", "prop-1");
  assert.deepEqual(Object.keys(out.titles).sort(), ["ar", "en", "hi"]);
  assert.deepEqual(Object.keys(out.descriptions).sort(), ["ar", "en", "hi"]);
  assert.deepEqual(out.amenitiesMap, { ar: ["مسبح"], en: ["Pool"], hi: ["पूल"] });
  assert.doesNotMatch(JSON.stringify(out), /\+971500000001|\+971500000002|owner@example\.com|PH-4502|AE0703/);
});

test("TAQ-18/TAQ-150: owner-supplied contact data is replaced with the platform name and no phone", () => {
  const out = sanitizeForMarketplace(ownerProperty, "owner", "prop-1");
  assert.equal(out.agencyPhone, "");
  assert.deepEqual(out.agencyNames, { ar: "تسهيل عقار", en: "Tashil Real Estate", hi: "ताशिल रियल एस्टेट" });
  assert.equal("agencyOrn" in out, false);
  assert.doesNotMatch(JSON.stringify(out), /100 123 4567|Tashil Property Management/);
});

test("TAQ-150: an agency listing shows the agency's own name, and its ORN only once verified", () => {
  const unverified = agencyListingIdentity({ name: "Marina Realty", names: { ar: "مارينا العقارية" }, orn: "12345", verified_badge: false });
  let out = sanitizeForMarketplace(ownerProperty, "owner", "prop-1", { agencyId: "agency-1", agency: unverified });
  assert.deepEqual(out.agencyNames, { ar: "مارينا العقارية", en: "Marina Realty", hi: "Marina Realty" });
  assert.equal(out.agencyPhone, "");
  assert.equal("agencyOrn" in out, false);
  assert.equal(out.agency_id, "agency-1");

  const verified = agencyListingIdentity({ name: "Marina Realty", orn: " 12345 ", verified_badge: true });
  out = sanitizeForMarketplace(ownerProperty, "owner", "prop-1", { agencyId: "agency-1", agency: verified });
  assert.equal(out.agencyOrn, "12345");

  // Without an agency id the agency profile is ignored.
  out = sanitizeForMarketplace(ownerProperty, "owner", "prop-1", { agency: verified });
  assert.equal(out.agencyNames.en, "Tashil Real Estate");
  assert.equal("agencyOrn" in out, false);
});

test("TAQ-150: agency names are contact-filtered and a nameless agency falls back to the platform", () => {
  const identity = agencyListingIdentity({ name: "Marina Realty call 0501234567", verified_badge: true, orn: "bad orn!!" });
  assert.doesNotMatch(identity.names.en, /0501234567/);
  assert.equal(identity.orn, "");
  assert.equal(agencyListingIdentity({ orn: "123", verified_badge: true }), null);
  assert.equal(agencyListingIdentity(null), null);
  const out = sanitizeForMarketplace(ownerProperty, "owner", "prop-1", { agencyId: "agency-1", agency: null });
  assert.equal(out.agencyNames.en, "Tashil Real Estate");
});

test("TAQ-18: private storage paths and non-image references are dropped", () => {
  const out = sanitizeForMarketplace(ownerProperty, "owner", "prop-1");
  assert.deepEqual(out.imageUrls, [
    PROJECT_IMAGE,
    "data:image/jpeg;base64,/9j/AAAA",
    "assets/images/properties/prop_eg_6_1.jpg",
  ]);
  assert.equal(out.image, PROJECT_IMAGE);
});

test("TAQ-47: the firestore.rules listing allowlist matches the sanitizer", () => {
  const rules = fs.readFileSync(path.join(__dirname, "../../firestore.rules"), "utf8");
  const body = rules.match(/function publicListingFields\(\)\s*\{\s*return \[([\s\S]*?)\];/);
  assert.ok(body, "publicListingFields() not found in firestore.rules");
  const allowlist = [...body[1].matchAll(/'([^']+)'/g)].map((m) => m[1]).sort();
  assert.deepEqual(allowlist, [...PUBLIC_FIELDS, "agency_id"].sort());
});

test("TAQ-18: currency always follows the country", () => {
  assert.equal(sanitizeForMarketplace(ownerProperty, "owner", "prop-1").currencyCode, "AED");
  assert.equal(sanitizeForMarketplace({ countryCode: "EG", currencyCode: "AED" }, "o", "p").currencyCode, "EGP");
});

// --- TAQ-52: listing values are validated before they reach the catalog ---

test("TAQ-52: images must come from this project's Storage bucket or the app bundle", () => {
  const out = sanitizeForMarketplace({
    pricePerMonth: 9000,
    imageUrls: [
      "javascript:alert(1)",
      "http://evil.example.com/a.jpg",
      "https://images.unsplash.com/photo-1",
      "https://firebasestorage.googleapis.com/v0/b/other-project.appspot.com/o/a.jpg?alt=media",
      `https://firebasestorage.googleapis.com/v0/b/${BUCKET}/o/kyc%2Fpassport.jpg?alt=media`,
      `https://storage.googleapis.com/${BUCKET}/users/owner/id.jpg`,
      "assets/../../secrets.png",
      "data:image/svg+xml;base64,PHN2Zz4=",
      `https://storage.googleapis.com/${BUCKET}/listings/front.webp`,
      PROJECT_IMAGE,
      "prop_eg_6_1.jpg",
    ],
  }, "owner", "prop-1");
  assert.deepEqual(out.imageUrls, [
    `https://storage.googleapis.com/${BUCKET}/listings/front.webp`,
    PROJECT_IMAGE,
    "prop_eg_6_1.jpg",
  ]);
});

test("TAQ-52: rating and featured flag cannot be set by the owner", () => {
  const out = sanitizeForMarketplace({ pricePerMonth: 9000, rating: 999, isFeatured: true }, "owner", "prop-1");
  assert.equal(out.rating, 0, "TAQ-269: a new listing has no rating");
  assert.equal(out.isFeatured, false);
  const moderated = sanitizeForMarketplace(
    { pricePerMonth: 9000, rating: 1, isFeatured: false },
    "owner", "prop-1", { current: { rating: 4.2, isFeatured: true } },
  );
  assert.equal(moderated.rating, 4.2);
  assert.equal(moderated.isFeatured, true);
  assert.equal(sanitizeForMarketplace({ pricePerMonth: 1 }, "o", "p", { current: { rating: 999 } }).rating, 0);
});

test("TAQ-52: numbers are positive and bounded", () => {
  const out = sanitizeForMarketplace({ pricePerMonth: -500, areaSqM: -10, bedrooms: -1, bathrooms: 1e9 }, "o", "p");
  assert.equal(out.pricePerMonth, 0);
  assert.equal(out.areaSqM, 100);
  assert.equal(out.bedrooms, 1);
  assert.equal(out.bathrooms, 100);
  assert.equal(sanitizeForMarketplace({ pricePerMonth: "abc" }, "o", "p").pricePerMonth, 0);
  assert.equal(sanitizeForMarketplace({ pricePerMonth: 12500 }, "o", "p").pricePerMonth, 12500);
});

test("TAQ-52: phone numbers and emails are removed from free text", () => {
  const out = sanitizeForMarketplace({
    pricePerMonth: 9000,
    buildingName: "Marina Tower call 0501234567",
    titles: { ar: "شقة للتواصل ٠١٠٠١٢٣٤٥٦٧", en: "Flat, WhatsApp +971 50 123 4567", hi: "फ्लैट owner@example.com" },
    descriptions: { ar: "السعر 15000000 جنيه", en: "Contact me at a.b-c@mail.co.uk now", hi: "विवरण" },
    locations: { ar: "دبي", en: "Dubai (050) 123-4567", hi: "दुबई" },
  }, "o", "p");
  assert.equal(out.buildingName, "Marina Tower call");
  assert.equal(out.titles.ar, "شقة للتواصل");
  assert.equal(out.titles.en, "Flat, WhatsApp");
  assert.equal(out.titles.hi, "फ्लैट");
  assert.equal(out.descriptions.ar, "السعر 15000000 جنيه");
  assert.equal(out.descriptions.en, "Contact me at  now");
  assert.equal(out.locations.en, "Dubai");
});

test("TAQ-63/TAQ-65: short digit groups, punctuation separators and messaging links are removed", () => {
  const out = sanitizeForMarketplace({
    pricePerMonth: 9000,
    buildingName: "Tower 010 12 34 56 78",
    titles: { ar: "شقة ٠١٠٬١٢٣٤٬٥٦٧٨", en: "Flat 050|123|4567 sea view", hi: "फ्लैट t.me/owner" },
    descriptions: { ar: "السعر ١٬٥٠٠٬٠٠٠ جنيه", en: "Price 1.500.000.000 EGP, ready 01/01/2026 10:30", hi: "@owner_hi संपर्क" },
    locations: { ar: "دبي", en: "Dubai 501 234 567", hi: "दुबई" },
  }, "o", "p");
  assert.equal(out.buildingName, "Tower");
  assert.equal(out.titles.ar, "شقة");
  assert.equal(out.titles.en, "Flat  sea view");
  assert.equal(out.titles.hi, "फ्लैट");
  assert.equal(out.descriptions.ar, "السعر ١٬٥٠٠٬٠٠٠ جنيه");
  assert.equal(out.descriptions.en, "Price 1.500.000.000 EGP, ready 01/01/2026 10:30");
  assert.equal(out.descriptions.hi, "संपर्क");
  assert.equal(out.locations.en, "Dubai 501 234 567");
});

test("TAQ-52: the published status is always vacant and strings are bounded", () => {
  const out = sanitizeForMarketplace({ pricePerMonth: 9000, status: "sold", buildingName: "x".repeat(500) }, "o", "p");
  assert.equal(out.status, "vacant");
  assert.equal(out.buildingName.length, 200);
});

test("TAQ-14: public listings keep Storage photos as tokenless ?alt=media URLs, never download-token links", () => {
  const withToken = `${PROJECT_IMAGE}&token=0a1b2c3d-aaaa`;
  const bare = PROJECT_IMAGE.replace("?alt=media", "");
  const out = sanitizeForMarketplace({ pricePerMonth: 9000, imageUrls: [withToken, bare, PROJECT_IMAGE.replace("?alt=media", "?token=x&alt=media")] }, "o", "p");
  assert.deepEqual(out.imageUrls, [PROJECT_IMAGE, PROJECT_IMAGE, PROJECT_IMAGE]);
  assert.equal(out.image, PROJECT_IMAGE);
  for (const ref of out.imageUrls) assert.doesNotMatch(ref, /token=/);
  // Bundled assets and inline picker images are kept as written.
  const inline = "data:image/png;base64,iVBORw0KGgo=";
  assert.deepEqual(sanitizeForMarketplace({ pricePerMonth: 9000, imageUrls: ["assets/images/a.jpg", inline] }, "o", "p").imageUrls, ["assets/images/a.jpg", inline]);
});

test("TAQ-198: an agency name hiding a spelled-out phone or a bare domain never reaches a listing", () => {
  const spelled = agencyListingIdentity({
    name: "Gamma zero five zero one two three four five six",
    names: { ar: "جاما صفر خمسه صفر واحد اتنين تلاته اربعه خمسه سته", en: "Gamma zero five zero one two three four five six" },
  });
  assert.equal(spelled, null, "no clean name left: the platform name is shown");

  const mixed = agencyListingIdentity({ name: "Delta qa-homes.Com", names: { ar: "دلتا العقارية", en: "Delta qa-homes.com" } });
  assert.deepEqual(mixed.names, { ar: "دلتا العقارية", en: "دلتا العقارية", hi: "دلتا العقارية" });

  const fine = agencyListingIdentity({ name: "Seven Seas Realty", names: { en: "One Two Three Homes" } });
  assert.equal(fine.names.en, "One Two Three Homes");
  assert.equal(fine.names.ar, "Seven Seas Realty");
});

test("TAQ-269: a listing is furnished only when the owner says so", () => {
  assert.equal(sanitizeForMarketplace({ pricePerMonth: 1 }, "o", "p").isFurnished, false, "missing is not furnished");
  assert.equal(sanitizeForMarketplace({ pricePerMonth: 1, isFurnished: false }, "o", "p").isFurnished, false);
  assert.equal(sanitizeForMarketplace({ pricePerMonth: 1, isFurnished: true }, "o", "p").isFurnished, true);
  assert.equal(sanitizeForMarketplace({ pricePerMonth: 1, isFurnished: "yes" }, "o", "p").isFurnished, false);
});

// --- TAQ-440: which owner texts the public copy changes ---

test("TAQ-440: filteredTextFields names the changed fields only, in a fixed order, never the text", () => {
  const { filteredTextFields } = require("../listing_contact");
  assert.deepEqual(filteredTextFields({ titles: { ar: "ABCD0123456789" } }), ["titles"]);
  assert.deepEqual(filteredTextFields({ titles: { ar: "Villa 12345678" } }), [], "8 digits are not a phone number");
  assert.deepEqual(filteredTextFields({ title: "ABCD0123456789" }), ["titles"], "the flat title is read like localizedText does");
  assert.deepEqual(
    filteredTextFields({ buildingName: "T 0123456789", locations: { hi: "x 0123456789" }, descriptions: { en: "call 01012345678" }, titles: { ar: "ok" } }),
    ["descriptions", "locations", "buildingName"],
  );
  assert.deepEqual(filteredTextFields({ descriptions: { ar: "x".repeat(5000) } }), [], "a cut for length is not a hidden contact");
  assert.deepEqual(filteredTextFields({ titles: { ar: 5, en: null } }), []);
  assert.deepEqual(filteredTextFields(null), []);
});