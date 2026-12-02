/**
 * TAQ-266: decision notifications name the listing, so identical "declined" messages can be told
 * apart. Dependency-free so it can be unit-tested without the emulator.
 */
const LANGS = ["ar", "en", "hi"];

function cleanTitle(value) {
  return typeof value === "string" ? value.replace(/\s+/g, " ").trim().slice(0, 200) : "";
}

/** The listing title for [lang], falling back to English then Arabic, or "" when there is none. */
function listingTitleFor(titles, lang) {
  const t = titles && typeof titles === "object" ? titles : {};
  return cleanTitle(t[lang]) || cleanTitle(t.en) || cleanTitle(t.ar);
}

/** Returns a copy of [body] with " (<listing title>)" added per language when a title is known. */
function withListingTitle(body, titles) {
  const out = {};
  for (const lang of LANGS) {
    const text = (body && body[lang]) || "";
    const title = listingTitleFor(titles, lang);
    out[lang] = title ? `${text} (${title})` : text;
  }
  return out;
}

/** The listing titles kept on the notification itself, for the app to show as a separate line. */
function listingTitles(titles) {
  const out = {};
  for (const lang of LANGS) {
    const title = cleanTitle(titles && titles[lang]);
    if (title) out[lang] = title;
  }
  return out;
}

module.exports = { withListingTitle, listingTitles, listingTitleFor };