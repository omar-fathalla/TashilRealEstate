import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';

/// True when the owner has properties, but none in [countryCode] (TAQ-248).
/// The owner screens only list the selected country, so an empty list can
/// hide properties saved under the other country.
bool hasPropertiesInOtherCountry(
  List<ManagedPropertyModel> all,
  String countryCode,
) {
  return all.isNotEmpty && all.every((p) => p.countryCode != countryCode);
}

/// True when at least one property is saved under a country other than [countryCode] (TAQ-271),
/// so country-scoped figures need a note that they don't cover everything.
bool hasPropertiesOutsideCountry(
  List<ManagedPropertyModel> all,
  String countryCode,
) {
  return all.any((p) => p.countryCode != countryCode);
}
