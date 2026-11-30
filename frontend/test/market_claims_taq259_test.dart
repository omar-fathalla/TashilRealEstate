import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/features/market_index/services/ai_market_index_service.dart';
import 'package:tashil_real_estate/features/smart_valuation/models/smart_valuation_model.dart';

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

  group('TAQ-259 retest: no live / confidence claims', () {
    for (final lang in ['ar', 'en', 'hi']) {
      test('[$lang] valuation and index copy make no live, grounded or confidence claims', () {
        final loc = AppLocalizations(Locale(lang));
        for (final key in ['aiValuationSubtitle', 'googleSearchGroundingTitle', 'googleSearchGroundingSubtitle', 'marketSourcesIndicativeNote', 'marketIllustrativeSource', 'marketSourcesLabelIndicative']) {
          final v = loc.tr(key);
          expect(v, isNot(key), reason: '$lang:$key');
          expect(v.toLowerCase(), isNot(contains('live market')), reason: '$lang:$key');
          expect(v, isNot(contains('Grounded by Live')), reason: '$lang:$key');
          expect(v, isNot(contains('المباشر')), reason: '$lang:$key');
        }
      });
    }

    test('the EN index source label is not Arabic', () {
      final v = AppLocalizations(const Locale('en')).tr('marketIllustrativeSource');
      expect(RegExp(r'[\u0600-\u06FF]').hasMatch(v), isFalse);
    });
  });

  group('TAQ-277: valuation rent is monthly', () {
    test('a yearly answer is turned into monthly figures', () {
      final out = SmartValuationModel.toMonthly({
        'rentPeriod': 'yearly',
        'estimatedRent': 165000,
        'minRent': 148500,
        'maxRent': 184800,
        'pricePerSqm': 1178,
        'comparableUnits': [
          {'rentPrice': 160000}
        ],
      }, countryCode: 'AE', areaSqm: 140);
      expect(out['estimatedRent'], 13750);
      expect(out['minRent'], 12375);
      expect(out['maxRent'], 15400);
      expect((out['comparableUnits'] as List).first['rentPrice'], 13333);
      expect(out['rentPeriod'], 'monthly');
    });

    test('a UAE rent of 165,000 for 140 m2 said to be monthly is read as yearly', () {
      final out = SmartValuationModel.toMonthly({'rentPeriod': 'monthly', 'estimatedRent': 165000}, countryCode: 'AE', areaSqm: 140);
      expect(out['estimatedRent'], 13750);
    });

    test('a plausible monthly rent is left as it is', () {
      final json = {'rentPeriod': 'monthly', 'estimatedRent': 14000, 'minRent': 12600};
      expect(SmartValuationModel.toMonthly(json, countryCode: 'AE', areaSqm: 140), same(json));
      final eg = {'estimatedRent': 25000};
      expect(SmartValuationModel.toMonthly(eg, countryCode: 'EG', areaSqm: 140), same(eg));
    });

    test('a missing confidence is 0, not a made-up 92', () {
      expect(SmartValuationModel.fromJson(const {'estimatedRent': 1}, 'AED', 'AE').confidenceScore, 0);
    });
  });
}
