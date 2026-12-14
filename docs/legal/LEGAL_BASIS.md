# Legal basis and open items for the Tashil Aqar privacy policy and terms (v1.0)

> **TEMPORARY placeholders (TAQ-357).** The texts carry markers of the form `[TEMPORARY: ... — to be completed]` (English) and `[مؤقت: ... — يُستكمل لاحقاً]` (Arabic). They are listed in the table at the end of this file. CI prints every remaining marker as a warning (it never fails). Replace a marker with the real value, then rerun `dart run tool/gen_legal_texts.dart` from `frontend`.

TAQ-344 (under TAQ-260). Prepared 1 December 2026 from public sources. This is research and drafting by Tashil Aqar's engineering agent, **not legal advice**. Mohamed (t198u) chose to publish without waiting for a lawyer.

## Sources

Primary (read for this work):

- UAE Federal Decree-Law No. 45 of 2021 (PDPL), official English text: https://www.uaelegislation.gov.ae/en/legislations/1972/download. Articles checked: 2, 4, 5, 6, 9, 13-18, 19, 20, 22, 23, 24, 28-29.
- Egypt Law No. 151 of 2020 (PDPL), MCIT translation and a second English translation: https://mcit.gov.eg/Upcont/Documents/Reports%20and%20Documents_1232021000_Law_No_151_2020_Personal_Data_Protection.pdf. Articles checked: 2, 7, 14, 15.
- Egypt PDPL Executive Regulations, MCIT Decision No. 816 of 2025 (Gazette 1 Nov 2025, in force 2 Nov 2025), and the Personal Data Protection Centre FAQ: https://pdpc.gov.eg/ and https://pdpc.gov.eg/assets/pdf-data/Executive%20Regulation.pdf.
- Dubai Land Department, real estate ad permit (Trakheesi), Madmoun QR code, AED 50,000 fines: https://dubailand.gov.ae/en/eservices/real-estate-ad-permit/ and the DLD news items of 20 Oct 2020, 26 Dec 2023 and 8 Feb 2024.
- UAE Federal Law No. 15 of 2020 on Consumer Protection (amended by Decree-Law 5/2023) and its Executive Regulations, Cabinet Resolution No. 66 of 2023: https://uaelegislation.gov.ae/en/legislations/1455 and https://uaelegislation.gov.ae/en/legislations/2157/download.
- UAE Federal Decree-Law No. 46 of 2021 on Electronic Transactions and Trust Services: https://uaelegislation.gov.ae/en/legislations/1539.
- Dubai Law No. 26 of 2007 (landlords and tenants) and Decree No. 26 of 2013 (Rental Disputes Settlement Centre): https://dlp.dubai.gov.ae/ .

Secondary (used to confirm status; check before relying):

- Egypt compliance window (1 year from the Executive Regulations, so about 1 Nov 2026) and licensing regime: Legal 500 and Baker McKenzie notes on the Executive Regulations.
- Egypt brokerage: Law No. 120 of 1982 and Ministerial Decision No. 578 of 2025 (published 17 Jan 2026), as described by Property Finder and GOEIC (https://www.goeic.gov.eg).
- Egypt Consumer Protection Law No. 181 of 2018 and e-signature Law No. 15 of 2004: Consortio translation and ITIDA (https://www.itida.gov.eg/English/Documents/law-no-15-of-2004-itida-e-signature.pdf). Not read article by article.
- UAE PDPL Executive Regulations: as of Nov 2026 not yet issued; the UAE Data Office is reported to have been folded into a federal AI and data authority in June 2026. The texts therefore say "UAE Data Office or its successor".

Not found or not verified: the exact Arabic official wording of every cited article; the current text of Dubai Law No. 12 of 2020 (cited only by number as the brokers law); any DIFC/ADGM or free-zone rule (the texts assume onshore mainland use).

## Repo facts used

- Functions region us-central1 (`firebase.json`, client `FirebaseFunctions.instanceFor`). Firestore (default) on prod `tashil-proptech-os` is in multi-region `nam5` (read with `firebase firestore:databases:get --project`). Storage bucket region is not in the repo and was not checked.
- Processors: Firebase/Google Cloud, Gemini API (`generativelanguage.googleapis.com`, via the `geminiGenerate` gateway only), Paymob; third-party calls from the client: OpenStreetMap Nominatim and ipwho.is; App Check with Play Integrity and reCAPTCHA Enterprise.
- AI features (`backend/gemini_gateway.js`): valuation, geocoding, market_index, image_moderation, voice_broker, semantic_search, legal_advisor, onboarding, document_ocr (portal roles only). Valuation limits 15/day user, 3/day visitor. IPs are HMAC-hashed for rate limits. The gateway adds no uid to the Gemini request.
- Audit log retention 365 days (`backend/audit_log.js`, scheduled purge). Audit entries carry no emails, names, phones or bank data.
- iOS permissions: photos, camera, microphone. Android manifest has no extra permissions beyond Flutter defaults.
- The sign-up and sign-in screens already require consent to terms and privacy (`legalConsentRequired`), and the footer links to both pages.
- Sample data label `demoDataLabel` («بيانات تجريبية» / "Sample data").

## Key choices

1. **Controller:** Switch Point, with the offices and email published on sw-point.com; registration numbers are TEMPORARY until supplied.
2. **Legal bases:** consent, contract, legal obligation only. "Legitimate interest" is deliberately not used because the UAE PDPL (Art. 4) has no such ground. The older draft used it.
3. **Cross-border:** data sits in the US (nam5, us-central1). Both laws restrict this. The text relies on explicit consent given at sign-up plus contract necessity and provider safeguards (UAE Art. 22-23; Egypt Art. 14-15), and says we will hold any PDPC licence or permit that applies.
4. **Governing law:** property and lease matters follow the country where the property is (matches the app's own `country_code` AE/EG model and the mandatory local rental regimes). Other disputes follow the user's country in the account, with UAE law and Dubai courts as the fallback. Reason: both countries' consumer laws are mandatory for local consumers, so a single foreign law or forum would be unenforceable against them. Mandatory consumer rights are expressly preserved. No arbitration or DIFC clause, to avoid a forum the consumer cannot afford.
5. **Not a broker:** the terms say Switch Point does not hold itself out as a licensed broker and does not mark any listing as authorised or verified. They name the Dubai Trakheesi permit and the Egyptian GOEIC registration as the lister's duty.
6. **AI:** estimates only, never advice or an automated decision. The text explains that the "offline" estimate is computed on the device (TAQ-342 behaviour).
7. **Hindi:** the app has a Hindi UI. The Arabic and English texts are the legal texts. In Hindi the app shows the English text with a short Hindi note. Say if you want a Hindi translation.

## Items Mohamed must fill in or decide

1. **Contact for privacy requests.** Done (TAQ-357): Mohamed chose **support@sw-point.com** (t203u). The texts now name it. It is also the address shown on https://sw-point.com.
2. **Switch Point's legal details.** Partly done (TAQ-357). Taken from https://sw-point.com (see "What sw-point.com publishes" below): offices in Alexandria and Dubai, commercial registration claimed, support email. **Not published, so marked TEMPORARY:** UAE trade licence number and authority, Dubai street address. The Egypt commercial register number (32363) was supplied by Mohamed on 14 Dec 2026 and is filled in (TAQ-499).
3. **Egypt PDPC compliance.** The one-year window ended about 1 Nov 2026. If Egyptian users' data is processed, Switch Point likely needs a PDPC licence or permit, a registered Data Protection Officer and a cross-border transfer permit (Art. 14). The text promises them "where required". Marked TEMPORARY in the texts (see the table). That needs an action, not just text.
4. **UAE:** check whether a DPO is required (Art. 10), and whether the company sits in a free zone with its own data law (Art. 2(2)(g)). Marked TEMPORARY in the texts.
5. **Account deletion.** Done in TAQ-347 (in-app Delete account, `/delete-account` page, `deleteMyAccount`).
6. **Retention numbers I chose:** 7 years for lease and payment records and 30 days to answer rights requests. The 12-month period after closure is gone: account deletion (TAQ-347) removes account data at once. Change if your accountant says otherwise.
7. **Liability cap** in Terms 11.3: AED 1,000 / EGP 20,000 when no fees were paid. A choice. Change it if you want.
8. **Fees.** The terms say we charge only a price shown before payment. Confirm there is no hidden fee model.
9. **Fallback jurisdiction** (UAE law, Dubai courts when the account has no country). Confirm, or choose Egypt.
10. **Storage bucket region** for the prod bucket (not verified here). The policy only names the Firestore and Functions regions.
11. **Consent screen.** Sign-up has a consent box, but its label should say that it includes explicit consent to the transfer to the US (section 8). Recommend a small follow-up wording change.
12. **Terms section 15 (Contact), TAQ-369.** Now names **support@sw-point.com** and the two offices, copied from the privacy policy section 1 (no new facts, no new markers). Settings links to both texts. The wording still needs Mohamed's and Lexicon's acceptance before prod; the version line is unchanged until then.

## Open risk

The Platform lists properties. If Switch Point also publishes listings for owners in Dubai, an advertising permit may apply to it too. The terms put that duty on the lister and say the Platform does not issue permits. A lawyer should confirm that position.

## What sw-point.com publishes (checked 1 Dec 2026, TAQ-357)

Read from the live site and its bundled policy pages (Privacy Policy (Tashil), Delivery, Refund, Terms of Service, About Us).

- Name: **Switch Point** (digital product studio). Footer: "Commercial registration in Alexandria, Egypt & Dubai, UAE." No number.
- Egypt office: Commercial Market, Smouha, Alexandria, Egypt. Tel / WhatsApp +20 121 185 7725.
- UAE office: Dubai, United Arab Emirates (no street address). WhatsApp +971 55 871 5615.
- Official support and billing email: **support@sw-point.com** (response under 24 business hours).
- Its privacy page says "registered offices in Alexandria, Egypt and Dubai, United Arab Emirates".
- **Not published anywhere:** trade licence number, commercial register number, licensing authority, legal form of the company, street address in Dubai, tax number, any DPO, any PDPC licence. The site is also inconsistent on the founding year (2022 on one page, 2025 on another). Its privacy page covers the Tashil workforce app, not Tashil Aqar.

## Remaining TEMPORARY placeholders (to complete)

| # | Item | Where | Who must supply it |
|---|---|---|---|
| 1 | Egypt commercial register number: **done**, 32363 (TAQ-499, supplied by Mohamed 14 Dec 2026) | Privacy section 1 (EN and AR) | Done |
| 2 | UAE trade licence number and issuing authority | Privacy section 1 (EN and AR) | Mohamed / Switch Point |
| 3 | UAE registered street address (Dubai) | Privacy section 1 (EN and AR) | Mohamed / Switch Point |
| 4 | Egypt PDPC licence or permit number | Privacy section 1 (EN and AR) | Needs a PDPC application first |
| 5 | Registered DPO with the Egyptian PDPC (name and contact) | Privacy section 1 (EN and AR) | Needs a DPO appointment |
| 6 | UAE DPO decision, or the free-zone data law that applies | Privacy section 1 (EN and AR) | Legal check |
| 7 | PDPC cross-border transfer permit number (Art. 14) | Privacy section 8 (EN and AR) | Needs a PDPC application first |
| 8 | Official Arabic wording of the quoted articles | Privacy section 15 (AR only) | Copy from the Official Gazette (the Arabic PDFs available were image-only or garbled) |

Quotations in section 15 of the English policy were checked word for word against the UAE official English text (uaelegislation.gov.ae) and the ILO NATLEX translation of Law 151/2020. The Arabic section 15 only summarises the articles until item 8 is done.
