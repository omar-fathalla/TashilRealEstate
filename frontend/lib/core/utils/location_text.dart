/// TAQ-297: location text is stored as the geocoder wrote it, often with the Arabic comma «،».
/// Outside Arabic it is shown with a Latin comma; the stored string is never changed.
class LocationText {
  const LocationText._();

  static String forLanguage(String text, String lang) {
    if (lang == 'ar' || !text.contains('،')) return text;
    return text.replaceAll(RegExp(r'\s*،\s*'), ', ');
  }
}
