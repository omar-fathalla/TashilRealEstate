import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/utils/owner_country_filter.dart';

ManagedPropertyModel _prop(String id, String country) => ManagedPropertyModel(
      id: id,
      countryCode: country,
      currencyCode: country == 'AE' ? 'AED' : 'EGP',
      titles: const {'ar': 'شقة', 'en': 'Apartment', 'hi': 'अपार्टमेंट'},
      descriptions: const {'ar': 'وصف', 'en': 'Desc', 'hi': 'विवरण'},
      locations: const {'ar': 'دبي', 'en': 'Dubai', 'hi': 'दुबई'},
      cityCode: 'dubai',
      propertyTypeCode: 'apartment',
      unitNumber: '1',
      buildingName: 'B1',
      pricePerMonth: 1000,
      bedrooms: 1,
      bathrooms: 1,
      areaSqM: 50,
      image: '',
      imageUrls: const [],
    );

void main() {
  test('TAQ-271: overview notes when some properties are in another country', () {
    expect(hasPropertiesOutsideCountry([], 'EG'), isFalse);
    expect(hasPropertiesOutsideCountry([_prop('1', 'EG')], 'EG'), isFalse);
    expect(hasPropertiesOutsideCountry([_prop('1', 'EG'), _prop('2', 'AE')], 'EG'), isTrue);
    expect(hasPropertiesOutsideCountry([_prop('2', 'AE')], 'EG'), isTrue);
  });

  test('TAQ-271: rent collection copy no longer claims live card or wallet payments', () {
    for (final lang in ['ar', 'en', 'hi']) {
      final loc = AppLocalizations(Locale(lang));
      for (final key in ['rentCollectionSubtitle_eg', 'rentCollectionSubtitle_ae']) {
        final text = loc.tr(key);
        expect(text, isNot(contains('Meeza')));
        expect(text, isNot(contains('ميزة')));
        expect(text, isNot(contains('Apple Pay')));
        expect(text, isNot(contains('الفيزا')));
      }
      expect(loc.tr('ownerScope_eg'), isNot('ownerScope_eg'));
      expect(loc.tr('ownerScopeNote_ae'), isNot('ownerScopeNote_ae'));
    }
  });
}