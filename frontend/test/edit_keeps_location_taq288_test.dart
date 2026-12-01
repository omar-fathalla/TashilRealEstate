import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/features/fast_onboarding/services/listing_content.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';

ManagedPropertyModel _stored() => ManagedPropertyModel.fromMap({
      'id': 'qa-retest3',
      'countryCode': 'AE',
      'currencyCode': 'AED',
      'titles': {'ar': 'QA', 'en': 'QA', 'hi': 'QA'},
      'descriptions': {'ar': 'd', 'en': 'd', 'hi': 'd'},
      'locations': {'ar': 'Business Bay، Dubai', 'en': 'Business Bay، Dubai', 'hi': 'Business Bay، Dubai'},
      'cityCode': 'dubai',
      'pricePerMonth': 6800,
      'bedrooms': 1,
      'bathrooms': 1,
      'areaSqM': 90,
    });

ManagedPropertyModel _resaved(ManagedPropertyModel m, Map<String, String> locations, String cityCode) =>
    ManagedPropertyModel.fromMap({...m.toMap(), 'locations': locations, 'cityCode': cityCode});

void main() {
  group('TAQ-288 editing keeps the stored location', () {
    test('saving without a location change keeps the stored string and city code', () {
      final stored = _stored();
      final draft = stored.toDraft();
      final locations = ListingContent.locationsFor(draft);
      expect(locations, stored.locations);
      expect(ListingContent.cityCodeFor(draft, 'business_bay_derived'), 'dubai');
      final again = _resaved(stored, locations, ListingContent.cityCodeFor(draft, 'x'));
      // Both AR and EN displays show the stored string.
      expect(again.getLocation('ar'), 'Business Bay، Dubai');
      expect(again.locations['en'], 'Business Bay، Dubai'); // stored string unchanged
      expect(again.getLocation('en'), 'Business Bay, Dubai'); // TAQ-297: EN display uses a Latin comma
    });

    test('an intentional location edit saves the new value', () {
      final draft = _stored().toDraft()
        ..district = 'Dubai Marina'
        ..city = 'Dubai';
      final locations = ListingContent.locationsFor(draft);
      expect(locations['ar'], 'Dubai Marina، Dubai');
      expect(locations['en'], 'Dubai Marina، Dubai');
      expect(ListingContent.cityCodeFor(draft, 'derived'), 'derived');
    });

    test('a new listing builds the location from what was typed', () {
      final draft = _stored().toDraft()
        ..storedLocations = null
        ..district = 'Maadi'
        ..city = 'Cairo';
      expect(ListingContent.locationsFor(draft)['ar'], 'Maadi، Cairo');
    });
  });
}
