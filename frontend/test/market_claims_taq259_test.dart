import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/features/market_index/services/ai_market_index_service.dart';

/// TAQ-259: the market index snapshot is never presented as live, and no raw l10n key shows.
void main() {
  tearDown(() => CountryController.setCountry('EG'));

  for (final country in ['EG', 'AE']) {
    test('[$country] the built-in market snapshot is not marked live and has no "today hh:mm" times', () {
      CountryController.setCountry(country);
      final summary = AiMarketIndexService().currentSummary;
      expect(summary.isLiveGrounded, isFalse);
      for (final signal in summary.dailySignals) {
        expect(signal.timeAgo['ar'], isNot(contains('اليوم')));
        expect(signal.timeAgo['en'], isNot(contains('Today')));
      }
    });
  }

  test('refreshing does not turn the snapshot into "live" data', () async {
    CountryController.setCountry('EG');
    await AiMarketIndexService().refreshDailyMarketData(countryCode: 'EG');
    expect(AiMarketIndexService().currentSummary.isLiveGrounded, isFalse);
  });

  for (final lang in ['ar', 'en', 'hi']) {
    test('[$lang] lastUpdated / indicative labels are translated, not raw keys', () {
      final loc = AppLocalizations(Locale(lang));
      for (final key in ['lastUpdated', 'marketDataIndicative', 'valuationIndicativeNotice', 'liveMarketPulseTitle']) {
        expect(loc.tr(key), isNot(key), reason: '$lang:$key');
      }
      expect(loc.tr('liveMarketPulseTitle'), isNot(contains('العاجلة')));
    });
  }
}
