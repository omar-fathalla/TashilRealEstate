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

  group('embedded texts', () {
    for (final entry in texts.entries) {
      test('${entry.key} matches docs/legal (rerun tool/gen_legal_texts.dart if this fails)', () {
        final source = File('../docs/legal/${entry.key}');
        expect(source.existsSync(), isTrue, reason: 'run flutter test from the frontend folder');
        expect(norm(entry.value), norm(source.readAsStringSync()));
      });

      test('${entry.key} has no placeholders and a version line', () {
        final text = entry.value;
        expect(text, isNot(contains('[')), reason: 'square-bracket placeholder');
        expect(text, isNot(contains(']')));
        expect(text.toLowerCase(), isNot(contains('draft')));
        expect(text.toLowerCase(), isNot(contains('lorem')));
        expect(text, contains('1.0'));
        expect(text, contains('2026'));
      });
    }

    test('both languages name the operator and never invent a licence or registered address', () {
      for (final text in [legalPrivacyEn, legalTermsEn]) {
        expect(text, contains('Switch Point'));
        expect(text.toLowerCase(), isNot(contains('trade licence no')));
        expect(text.toLowerCase(), isNot(contains('registered address')));
      }
      for (final text in [legalPrivacyAr, legalTermsAr]) {
        expect(text, contains('سويتش بوينت'));
      }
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
