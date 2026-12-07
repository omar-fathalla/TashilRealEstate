import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/text_fields/tashil_text_field.dart';
import 'package:tashil_real_estate/core/services/media/offline_publish_resume.dart';
import 'package:tashil_real_estate/core/utils/document_qr_text.dart';
import 'package:tashil_real_estate/core/utils/latin_digits_formatter.dart';
import 'package:tashil_real_estate/features/fast_onboarding/utils/listing_purpose_text.dart';

void main() {
  group('TAQ-376 listing titles', () {
    test('fallback titles say only what is known, with tidy spacing', () {
      final t = fallbackListingTitles(area: 120, district: 'سموحة', city: 'الإسكندرية');
      expect(t.ar, 'شقة للإيجار 120 م² في سموحة، الإسكندرية');
      expect(t.en, 'Apartment for rent, 120 m² in سموحة, الإسكندرية');
      for (final s in [t.ar, t.en, t.hi]) {
        expect(s.contains('  '), isFalse);
        expect(s.contains(' ،'), isFalse);
        expect(s.contains('فاخرة'), isFalse);
        expect(s.contains('سوبر لوكس'), isFalse);
        expect(s.contains('Luxury'), isFalse);
      }
      expect(t.hi, contains('किराए के लिए'));
    });

    test('fallback titles without area or district stay clean', () {
      final t = fallbackListingTitles(area: 0, district: '', city: 'القاهرة');
      expect(t.ar, 'شقة للإيجار في القاهرة');
      expect(t.en, 'Apartment for rent in القاهرة');
    });

    test('AI titles get tidy spacing and the purpose word', () {
      expect(cleanListingTitle('شقة  120 م²  في سموحة ، الإسكندرية', ListingPurpose.rent),
          'شقة 120 م² في سموحة، الإسكندرية للإيجار');
      expect(cleanListingTitle('Bright flat in Smouha', ListingPurpose.rent), 'Bright flat in Smouha for rent');
      expect(cleanListingTitle('Flat for sale in Smouha', ListingPurpose.rent), 'Flat for rent in Smouha');
      expect(cleanListingTitle('شقة للإيجار في سموحة', ListingPurpose.rent), 'شقة للإيجار في سموحة');
      expect(cleanListingTitle('', ListingPurpose.rent), '');
    });
  });

  group('TAQ-351 Arabic digits', () {
    test('Arabic-Indic, Persian and Devanagari digits become 0-9', () {
      expect(LatinDigitsFormatter.normalize('١٢٠٫٥'), '120.5');
      expect(LatinDigitsFormatter.normalize('۰۱۲۳۴۵۶۷۸۹'), '0123456789');
      expect(LatinDigitsFormatter.normalize('०९'), '09');
      expect(LatinDigitsFormatter.normalize('abc 12'), 'abc 12');
    });

    test('formatter keeps the cursor where it was', () {
      const f = LatinDigitsFormatter();
      final out = f.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(text: '١٢٣', selection: TextSelection.collapsed(offset: 3)),
      );
      expect(out.text, '123');
      expect(out.selection.baseOffset, 3);
    });

    test('number and phone fields get the formatter first, text fields do not', () {
      final digitsOnly = FilteringTextInputFormatter.digitsOnly;
      final n = withLatinDigits(TextInputType.number, [digitsOnly])!;
      expect(n.first, isA<LatinDigitsFormatter>());
      expect(n[1], same(digitsOnly));
      expect(withLatinDigits(const TextInputType.numberWithOptions(decimal: true), null)!.single,
          isA<LatinDigitsFormatter>());
      expect(withLatinDigits(TextInputType.phone, null)!.single, isA<LatinDigitsFormatter>());
      expect(withLatinDigits(TextInputType.text, null), isNull);
      expect(withLatinDigits(null, [digitsOnly]), [digitsOnly]);
    });
  });

  group('TAQ-379 document QR', () {
    test('is a plain-text summary with no link', () {
      final s = documentQrText(
        title: 'receipt',
        number: 'RCP-1001',
        reference: 'inv_1',
        total: 1500.0,
        countryCode: 'EG',
        date: DateTime(2026, 12, 6, 14, 30),
      );
      expect(s, 'Tashil Aqar receipt\nNo: RCP-1001\nRef: inv_1\nTotal: 1500 EGP\nCountry: EG\nDate: 2026-12-06');
      expect(s.contains('http'), isFalse);
      expect(s.contains('/verify/'), isFalse);
      expect(documentQrText(title: 'tax invoice', number: 'X', reference: 'r', total: 12.5, countryCode: 'AE', date: DateTime(2026, 1, 2)),
          contains('Total: 12.50 AED'));
    });
  });

  group('TAQ-373 offline publish resume', () {
    const tick = Duration(milliseconds: 10);

    test('publishes again once, when the connection comes back', () async {
      final answers = [false, false, false, true, true, true];
      var i = 0;
      var fired = 0;
      final r = OfflinePublishResume(probe: () async => answers[i < answers.length ? i++ : answers.length - 1], interval: tick);
      r.arm(() => fired++);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(fired, 1);
      expect(r.attempts, 1);
      expect(r.isWaiting, isFalse);
    });

    test('does nothing when the device is already online (not a connection problem)', () async {
      var fired = 0;
      final r = OfflinePublishResume(probe: () async => true, interval: tick);
      r.arm(() => fired++);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(fired, 0);
      expect(r.isWaiting, isFalse);
    });

    test('stops after the automatic-attempt limit until the owner taps again', () async {
      var online = false;
      var fired = 0;
      final r = OfflinePublishResume(probe: () async => online, interval: tick, maxAutoAttempts: 1);
      r.arm(() => fired++);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      online = true;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(fired, 1);
      online = false;
      r.arm(() => fired++);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      online = true;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(fired, 1);
      r.reset();
      online = false;
      r.arm(() => fired++);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      online = true;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(fired, 2);
    });

    test('cancel stops waiting and gives up after maxChecks', () async {
      var fired = 0;
      final r = OfflinePublishResume(probe: () async => false, interval: tick, maxChecks: 3);
      r.arm(() => fired++);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(r.isWaiting, isFalse);
      expect(fired, 0);
    });
  });
}
