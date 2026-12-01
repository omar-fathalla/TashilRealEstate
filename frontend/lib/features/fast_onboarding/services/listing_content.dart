import '../../../core/localization/app_localizations.dart';
import '../models/property_onboarding_model.dart';

/// TAQ-269: what a new or edited listing publishes, taken only from what the owner entered.
/// Titles and descriptions fall back to the owner's own text in another language before any
/// generic line, and furnishing and amenities come from the owner's selections (the public listing
/// used to default to "fully furnished" with a fixed amenity list).
class ListingContent {
  final Map<String, String> titles;
  final Map<String, String> descriptions;
  final Map<String, List<String>> amenities;
  final bool isFurnished;

  const ListingContent({required this.titles, required this.descriptions, required this.amenities, required this.isFurnished});

  static String _first(List<String> values) => values.map((v) => v.trim()).firstWhere((v) => v.isNotEmpty, orElse: () => '');

  factory ListingContent.fromDraft(FastPropertyDraft draft, AppLocalizations loc) {
    final where = [draft.district.trim(), draft.city.trim()].where((v) => v.isNotEmpty).join('، ');
    final typeLabel = loc.tr('type_${draft.propertyType}');
    final titleBase = _first([draft.titleAr, draft.titleEn, draft.titleHi]).isNotEmpty
        ? _first([draft.titleAr, draft.titleEn, draft.titleHi])
        : [typeLabel, if (where.isNotEmpty) where].join(' - ');
    final ownerDesc = _first([draft.descriptionAr, draft.descriptionEn, draft.descriptionHi]);
    final descBase = ownerDesc.isNotEmpty
        ? ownerDesc
        : '$typeLabel${where.isNotEmpty ? ' - $where' : ''}: ${draft.areaSqm} م² · ${draft.bedrooms} غرف · ${draft.bathrooms} حمامات.';
    final ar = _first([draft.titleAr]);
    final en = _first([draft.titleEn]);
    final hi = _first([draft.titleHi]);
    return ListingContent(
      titles: {
        'ar': ar.isNotEmpty ? ar : titleBase,
        'en': en.isNotEmpty ? en : titleBase,
        'hi': hi.isNotEmpty ? hi : (en.isNotEmpty ? en : titleBase),
      },
      descriptions: {
        'ar': _first([draft.descriptionAr]).isNotEmpty ? draft.descriptionAr.trim() : descBase,
        'en': _first([draft.descriptionEn]).isNotEmpty ? draft.descriptionEn.trim() : descBase,
        'hi': _first([draft.descriptionHi]).isNotEmpty ? draft.descriptionHi.trim() : descBase,
      },
      amenities: amenitiesFor(draft),
      isFurnished: draft.furnishingStatus != FurnishingStatus.unfurnished,
    );
  }

  /// TAQ-288: an edit that leaves district and city as loaded keeps the stored location strings
  /// (and city code) byte for byte, whatever the UI language. Only a real location edit rebuilds them.
  static bool locationUnchanged(FastPropertyDraft d) =>
      d.storedLocations != null &&
      d.storedLocations!.isNotEmpty &&
      d.district.trim() == (d.storedDistrict ?? '').trim() &&
      d.city.trim() == (d.storedCity ?? '').trim();

  static Map<String, String> locationsFor(FastPropertyDraft d) {
    if (locationUnchanged(d)) return Map<String, String>.from(d.storedLocations!);
    final where = '${d.district.trim()}، ${d.city.trim()}';
    return {'ar': where, 'en': where, 'hi': where};
  }

  static String cityCodeFor(FastPropertyDraft d, String derived) =>
      locationUnchanged(d) && (d.storedCityCode ?? '').isNotEmpty ? d.storedCityCode! : derived;

  static Map<String, List<String>> amenitiesFor(FastPropertyDraft d) => {
        'ar': [
          if (d.furnishingStatus == FurnishingStatus.fullyFurnished) 'مفروش بالكامل',
          if (d.furnishingStatus == FurnishingStatus.semiFurnished) 'نصف مفروش',
          if (d.hasCentralAc) 'تكييف مركزي',
          if (d.hasParking) 'موقف سيارات خاص',
          if (d.hasSecurity) 'حراسة وأمن 24/7',
          if (d.hasBalconyView) 'شرفة / إطلالة مميزة',
          if (d.hasPoolGym) 'مسبح ونادٍ رياضي',
          if (d.isPetFriendly) 'السماح بالحيوانات الأليفة',
        ],
        'en': [
          if (d.furnishingStatus == FurnishingStatus.fullyFurnished) 'Fully Furnished',
          if (d.furnishingStatus == FurnishingStatus.semiFurnished) 'Semi Furnished',
          if (d.hasCentralAc) 'Central A/C',
          if (d.hasParking) 'Private Parking',
          if (d.hasSecurity) '24/7 Security',
          if (d.hasBalconyView) 'Balcony View',
          if (d.hasPoolGym) 'Pool & Gym',
          if (d.isPetFriendly) 'Pet Friendly',
        ],
        'hi': [
          if (d.furnishingStatus == FurnishingStatus.fullyFurnished) 'पूरी तरह सुसज्जित',
          if (d.furnishingStatus == FurnishingStatus.semiFurnished) 'अर्ध-सुसज्जित',
          if (d.hasCentralAc) 'केंद्रीय एसी',
          if (d.hasParking) 'निजी पार्किंग',
          if (d.hasSecurity) '24/7 सुरक्षा',
          if (d.hasBalconyView) 'बालकनी दृश्य',
          if (d.hasPoolGym) 'पूल और जिम',
          if (d.isPetFriendly) 'पालतू जानवरों के अनुकूल',
        ],
      };

  /// Reads furnishing back from a stored listing for the edit form: an explicit flag wins, and a
  /// "semi" amenity marks semi-furnished. Unknown (older listings) stays unfurnished, never "fully".
  static FurnishingStatus furnishingFrom({bool? isFurnished, Map<String, List<String>> amenities = const {}}) {
    final en = amenities['en'] ?? const [];
    if (en.contains('Semi Furnished')) return FurnishingStatus.semiFurnished;
    if (isFurnished == true || en.contains('Fully Furnished')) return FurnishingStatus.fullyFurnished;
    return FurnishingStatus.unfurnished;
  }
}