import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/features/fast_onboarding/models/property_onboarding_model.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';

ManagedPropertyModel _saved(Map<String, dynamic> extra) => ManagedPropertyModel.fromMap({
      'id': 'p1',
      'countryCode': 'AE',
      'currencyCode': 'AED',
      'titles': {'ar': 'QA Flat', 'en': 'QA Flat', 'hi': 'QA Flat'},
      'descriptions': {'ar': 'QA retest2 listing. Plain unfurnished.', 'en': 'QA retest2 listing. Plain unfurnished.', 'hi': 'QA retest2 listing. Plain unfurnished.'},
      'locations': {'ar': 'Business Bay، Dubai'},
      'pricePerMonth': 6800,
      'bedrooms': 1,
      'bathrooms': 1,
      'areaSqM': 90,
      'imageUrls': <String>[],
      ...extra,
    });

void main() {
  group('TAQ-284 edit form loads saved values exactly', () {
    test('blank optional specs stay blank', () {
      final draft = _saved({}).toDraft();
      expect(draft.floor, isNull);
      expect(draft.buildingAge, isNull);
      expect(draft.securityDeposit, isNull);
      expect(draft.isNegotiable, isFalse);
      expect(draft.descriptionAr, 'QA retest2 listing. Plain unfurnished.');
    });

    test('entered specs round-trip through the owner doc', () {
      final model = _saved({'floor': 7, 'buildingAge': 'oneToFive', 'securityDeposit': 5000, 'isNegotiable': true});
      final again = ManagedPropertyModel.fromMap(model.toMap());
      final draft = again.toDraft();
      expect(draft.floor, 7);
      expect(draft.buildingAge, BuildingAge.oneToFive);
      expect(draft.securityDeposit, 5000);
      expect(draft.isNegotiable, isTrue);
    });

    test('a new draft assumes nothing', () {
      final draft = FastPropertyDraft();
      expect(draft.floor, isNull);
      expect(draft.buildingAge, isNull);
      expect(draft.isNegotiable, isFalse);
    });
  });
}
