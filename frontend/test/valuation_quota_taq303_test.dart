import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/services/ai_quota_manager.dart';
import 'package:tashil_real_estate/core/services/gemini_ai_service.dart';

Future<dynamic> _offlineEstimate() => GeminiAiService().estimateRentalValue(
      countryCode: 'AE',
      cityOrArea: 'Dubai Marina',
      propertyType: 'apartment',
      areaSqm: 100,
      bedrooms: 2,
      bathrooms: 2,
      finishingType: 'standard',
      isFurnished: false,
      specialAmenities: const [],
      langCode: 'en',
    );

void main() {
  final quota = AiQuotaManager();
  tearDown(() {
    AiQuotaManager.signedInForTesting = null;
    quota.resetForTesting();
  });

  group('TAQ-303 valuation quota', () {
    test('visitor: the counter shown on open is the visitor limit (3)', () {
      AiQuotaManager.signedInForTesting = false;
      quota.resetForTesting();
      quota.refresh();
      expect(quota.remainingQuotaNotifier.value, AiQuotaManager.maxVisitorDailyQuota);
      expect(AiQuotaManager.maxVisitorDailyQuota, 3);
    });

    test('signed-in owner: the counter shown on open is the signed-in limit (15), not 3 then 14', () {
      AiQuotaManager.signedInForTesting = false;
      quota.resetForTesting(); // the app starts with the visitor value
      AiQuotaManager.signedInForTesting = true; // the owner signs in
      quota.refresh(); // the dialog opens
      expect(quota.remainingQuotaNotifier.value, AiQuotaManager.maxRegisteredDailyQuota);
      expect(AiQuotaManager.maxRegisteredDailyQuota, 15);
      quota.recordUsage(); // one online valuation
      expect(quota.remainingQuotaNotifier.value, 14);
    });

    test('online limit unchanged: after 15 signed-in uses the quota is exhausted', () {
      AiQuotaManager.signedInForTesting = true;
      quota.resetForTesting();
      for (var i = 0; i < 15; i++) {
        expect(quota.recordUsage(), isTrue);
      }
      expect(quota.hasAvailableQuota, isFalse);
      expect(quota.recordUsage(), isFalse);
    });

    test('an offline estimate (the AI was never reached) does not use the quota', () async {
      AiQuotaManager.signedInForTesting = true;
      quota.resetForTesting();
      final before = quota.remainingQuota;
      final r = await _offlineEstimate();
      expect(r.isOfflineEstimate, isTrue);
      expect(quota.remainingQuota, before);
    });

    test('the dialog refreshes the counter when it opens; offline only counts when the AI answered', () {
      final dialog = File('lib/features/smart_valuation/smart_valuation_dialog.dart').readAsStringSync();
      expect(dialog.contains('AiQuotaManager().refresh();'), isTrue);
      final svc = File('lib/core/services/gemini_ai_service.dart').readAsStringSync();
      expect(svc.contains('if (aiCalled) quotaManager.recordUsage();'), isTrue);
      expect('quotaManager.recordUsage();'.allMatches(svc).length, 2);
    });
  });
}
