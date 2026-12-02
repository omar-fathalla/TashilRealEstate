import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/fast_onboarding/models/property_onboarding_model.dart';
import 'package:tashil_real_estate/features/fast_onboarding/services/listing_content.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';

/// TAQ-269: a published listing carries what the owner entered: their text, their furnishing
/// choice, their amenities, and no rating.
void main() {
  final loc = AppLocalizations(const Locale('ar'));

  FastPropertyDraft draft({FurnishingStatus furnishing = FurnishingStatus.unfurnished, String titleEn = 'QA Flat', String descAr = 'Short QA description'}) =>
      FastPropertyDraft(
        countryCode: 'EG',
        currency: 'EGP',
        city: 'Cairo',
        district: 'New Cairo',
        monthlyRent: 9000,
        areaSqm: 120,
        bedrooms: 2,
        bathrooms: 1,
        furnishingStatus: furnishing,
        titleAr: '',
        titleEn: titleEn,
        descriptionAr: descAr,
        descriptionEn: '',
        descriptionHi: '',
        photoUrls: const [],
      );

  test('the owner text is used in every language, and an English-only title is not replaced by «شقة»', () {
    final c = ListingContent.fromDraft(draft(), loc);
    expect(c.titles, {'ar': 'QA Flat', 'en': 'QA Flat', 'hi': 'QA Flat'});
    expect(c.descriptions.values.toSet(), {'Short QA description'});
  });

  test('unfurnished stays unfurnished, with no furnishing amenity', () {
    final c = ListingContent.fromDraft(draft(), loc);
    expect(c.isFurnished, isFalse);
    expect(c.amenities['en'], isNot(contains('Fully Furnished')));
    expect(ListingContent.fromDraft(draft(furnishing: FurnishingStatus.fullyFurnished), loc).isFurnished, isTrue);
  });

  test('the owner tree stores furnishing, and an edit reads it back instead of resetting to furnished', () {
    final c = ListingContent.fromDraft(draft(), loc);
    final m = ManagedPropertyModel(
      id: 'p1', countryCode: 'EG', currencyCode: 'EGP', titles: c.titles, descriptions: c.descriptions,
      locations: const {'ar': 'x'}, cityCode: 'cairo', propertyTypeCode: 'apartment', unitNumber: '', buildingName: 'B',
      pricePerMonth: 9000, bedrooms: 2, bathrooms: 1, areaSqM: 120, image: '', imageUrls: const [],
      isFurnished: c.isFurnished, amenitiesMap: c.amenities,
    );
    final map = m.toMap();
    expect(map['isFurnished'], isFalse);
    final restored = ManagedPropertyModel.fromMap(map, docId: 'p1');
    expect(restored.isFurnished, isFalse);
    expect(restored.toDraft().furnishingStatus, FurnishingStatus.unfurnished);
    final item = restored.toPropertyItem();
    expect(item.isFurnished, isFalse);
    expect(item.rating, 0, reason: 'no reviews, no rating');
    expect(item.getAmenities('en'), isNot(contains('Central A/C')));
  });

  test('older docs without the flag are not shown as furnished', () {
    expect(ListingContent.furnishingFrom(), FurnishingStatus.unfurnished);
    expect(ListingContent.furnishingFrom(amenities: const {'en': ['Semi Furnished']}), FurnishingStatus.semiFurnished);
  });
}