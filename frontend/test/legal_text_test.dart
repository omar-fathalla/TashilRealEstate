import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/features/legal/legal_markdown.dart';
import 'package:tashil_real_estate/features/legal/legal_page_screen.dart';
import 'package:tashil_real_estate/features/legal/legal_texts.dart';

/// TAQ-344: the privacy policy and terms are real text, they match the reviewed markdown in
/// docs/legal, and they say the things the product needs them to say.
void main() {
  final texts = <String, String>{
    'privacy_ar.md': legalPrivacyAr,
    'privacy_en.md': legalPrivacyEn,
    'terms_ar.md': legalTermsAr,
    'terms_en.md': legalTermsEn,
  };

  String norm(String s) => s.replaceAll('\r\n', '\n').trim();

  // TAQ-357: `[TEMPORARY: what — to be completed]` and `[مؤقت: what — يُستكمل لاحقاً]`.
  final temporaryMarker = RegExp(r'\[(TEMPORARY: [^\]\[]+ — to be completed|مؤقت: [^\]\[]+ — يُستكمل لاحقاً)\]');

  group('embedded texts', () {
    for (final entry in texts.entries) {
      test('${entry.key} matches docs/legal (rerun tool/gen_legal_texts.dart if this fails)', () {
        final source = File('../docs/legal/${entry.key}');
        expect(source.existsSync(), isTrue, reason: 'run flutter test from the frontend folder');
        expect(norm(entry.value), norm(source.readAsStringSync()));
      });

      test('${entry.key} has no stray placeholders and a version line', () {
        // TAQ-357: the only square brackets allowed are well-formed TEMPORARY markers.
        final text = entry.value.replaceAll(temporaryMarker, '');
        expect(text, isNot(contains('[')), reason: 'square-bracket placeholder that is not a TEMPORARY marker');
        expect(text, isNot(contains(']')));
        expect(text.toLowerCase(), isNot(contains('draft')));
        expect(text.toLowerCase(), isNot(contains('lorem')));
        expect(text, contains('1.0'));
        expect(text, contains('2026'));
      });
    }

    test('both languages name the operator, publish only what sw-point.com publishes, and mark the rest TEMPORARY', () {
      for (final text in [legalPrivacyEn, legalTermsEn]) {
        expect(text, contains('Switch Point'));
      }
      for (final text in [legalPrivacyAr, legalTermsAr]) {
        expect(text, contains('سويتش بوينت'));
      }
      expect(legalPrivacyEn, contains('support@sw-point.com'));
      expect(legalPrivacyAr, contains('support@sw-point.com'));
      expect(legalPrivacyEn, contains('Commercial Market, Smouha, Alexandria, Egypt'));
      expect(legalPrivacyAr, contains('السوق التجاري، سموحة، الإسكندرية'));
      // No invented number: every licence, register, permit or DPO line carries a TEMPORARY marker.
      for (final entry in {'en': legalPrivacyEn, 'ar': legalPrivacyAr}.entries) {
        final section1 = entry.value.substring(0, entry.value.indexOf('\n## 2.'));
        final lines = section1.split('\n').where((l) => l.startsWith('- ') && l.contains(RegExp(r'[Ll]icen|register|رخصة|السجل|ترخيص|مسؤول حماية')));
        expect(lines, isNotEmpty);
        // TAQ-499: the Egypt commercial register number 32363 was supplied by Mohamed (14 Dec 2026).
        for (final line in lines.where((l) => !l.contains('**') && !l.contains('32363'))) {
          expect(temporaryMarker.hasMatch(line), isTrue, reason: '${entry.key}: $line');
        }
      }
    });

    test('TAQ-369: the terms Contact section names the published Switch Point contact, nothing new', () {
      for (final entry in {'en': legalTermsEn, 'ar': legalTermsAr}.entries) {
        final heading = entry.key == 'en' ? '## 15. Contact' : '## 15. التواصل';
        final contact = entry.value.substring(entry.value.indexOf(heading));
        expect(contact, contains('support@sw-point.com'), reason: entry.key);
        expect(contact, contains('https://sw-point.com'), reason: entry.key);
        expect(contact, contains(entry.key == 'en' ? 'Commercial Market, Smouha, Alexandria, Egypt' : 'السوق التجاري، سموحة، الإسكندرية'));
        expect(temporaryMarker.allMatches(entry.value).length, 0, reason: '${entry.key}: no markers in the terms');
      }
    });

    test('the TEMPORARY markers are the ones listed in LEGAL_BASIS.md', () {
      final en = temporaryMarker.allMatches(legalPrivacyEn).length;
      final ar = temporaryMarker.allMatches(legalPrivacyAr).length;
      expect(en, 6); // TAQ-499: the Egypt commercial register number is filled in.
      expect(ar, 7, reason: 'the six above plus the official Arabic article wording');
      final basis = File('../docs/legal/LEGAL_BASIS.md').readAsStringSync();
      expect(basis, contains('Remaining TEMPORARY placeholders'));
      expect(basis, contains('What sw-point.com publishes'));
    });

    test('section 15 quotes the cited articles word for word', () {
      for (final quote in [
        'The following cases shall be excluded from such prohibition',
        "The Consent shall include the Data Subject's right to withdraw it easily.",
        'notify the Bureau of such breach or violation',
        'The Data Subject shall have the right to object to any decisions resulting from automated processing, including profiling',
        'If there is an explicit consent granted by the Data Subject to transfer his/her Personal Data outside the State',
        'Personal Data may not be collected, Processed, disclosed, or revealed by any means except with the explicit consent of the Data Subject',
        'shall notify the Center with any Personal Data Infringement, within seventy-two (72) hours of such infringement',
        'subject to obtaining a relevant License or Permit from the Center',
        'Notwithstanding Article (14) of this Law, if the explicit consent of the Data Subject or his representative is obtained',
      ]) {
        expect(legalPrivacyEn, contains(quote), reason: quote);
      }
      expect(legalPrivacyEn, contains('https://www.uaelegislation.gov.ae/en/legislations/1972/download'));
      expect(legalPrivacyEn, contains('EGY111246'));
      expect(legalPrivacyAr, contains('https://www.uaelegislation.gov.ae/ar/legislations/1972/download'));
    });

    test('the privacy policy covers both laws, Gemini, the US regions and the demo label', () {
      expect(legalPrivacyEn, contains('Federal Decree-Law No. 45 of 2021'));
      expect(legalPrivacyEn, contains('Law No. 151 of 2020'));
      expect(legalPrivacyEn, contains('Gemini'));
      expect(legalPrivacyEn, contains('nam5'));
      expect(legalPrivacyEn, contains('us-central1'));
      expect(legalPrivacyEn, contains('Sample data'));
      expect(legalPrivacyAr, contains('45 لسنة 2021'));
      expect(legalPrivacyAr, contains('151 لسنة 2020'));
      expect(legalPrivacyAr, contains('Gemini'));
      expect(legalPrivacyAr, contains('بيانات تجريبية'));
    });

    test('the terms say AI results are estimates, deny a brokerage licence and keep consumer rights', () {
      expect(legalTermsEn, contains('estimates and suggestions'));
      expect(legalTermsEn, contains('is not a real estate broker'));
      expect(legalTermsEn, contains('Consumer Protection'));
      expect(legalTermsEn, contains('Law No. 181 of 2018'));
      expect(legalTermsAr, contains('تقديرات واقتراحات'));
      expect(legalTermsAr, contains('ليست وسيطًا عقاريًا'));
      expect(legalTermsAr, contains('181 لسنة 2018'));
    });

    test('no secrets or key-like strings are embedded', () {
      final key = RegExp(r'AIza[0-9A-Za-z_\-]{20,}');
      for (final text in texts.values) {
        expect(key.hasMatch(text), isFalse);
        expect(text.toLowerCase(), isNot(contains('password:')));
      }
    });
  });

  group('parseLegalMarkdown', () {
    test('reads titles, headings, bullets, sub-bullets and paragraphs', () {
      final blocks = parseLegalMarkdown('# T\n\n## H\nplain **bold** text\n- one\n  - two\n');
      expect(blocks, const [
        LegalBlock(LegalBlockKind.title, 'T'),
        LegalBlock(LegalBlockKind.heading, 'H'),
        LegalBlock(LegalBlockKind.paragraph, 'plain **bold** text'),
        LegalBlock(LegalBlockKind.bullet, 'one'),
        LegalBlock(LegalBlockKind.subBullet, 'two'),
      ]);
    });

    test('every real text parses into a title and at least ten headings', () {
      for (final entry in texts.entries) {
        final blocks = parseLegalMarkdown(entry.value);
        expect(blocks.first.kind, LegalBlockKind.title, reason: entry.key);
        expect(blocks.where((b) => b.kind == LegalBlockKind.heading).length, greaterThanOrEqualTo(10), reason: entry.key);
      }
    });

    test('an unmatched ** stays visible text instead of swallowing the rest', () {
      final spans = legalSpans('a **b** c **d', const TextStyle()).cast<TextSpan>();
      expect(spans.map((s) => s.text).join(), 'a b c **d');
      expect(spans[1].style?.fontWeight, FontWeight.bold);
      expect(spans.last.style?.fontWeight, isNull);
    });
  });

  group('LegalDocument.textFor', () {
    test('Arabic gets Arabic, English and Hindi get English', () {
      expect(LegalDocument.privacy.textFor('ar'), legalPrivacyAr);
      expect(LegalDocument.privacy.textFor('en'), legalPrivacyEn);
      expect(LegalDocument.privacy.textFor('hi'), legalPrivacyEn);
      expect(LegalDocument.terms.textFor('ar'), legalTermsAr);
      expect(LegalDocument.terms.textFor('hi'), legalTermsEn);
    });
  });
}
