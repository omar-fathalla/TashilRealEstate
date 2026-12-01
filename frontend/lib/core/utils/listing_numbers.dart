/// TAQ-338: reads rent, area and room counts the way people write them: Arabic-Indic (٠-٩),
/// Persian (۰-۹) or Hindi (०-९) digits, thousands separators (44,000 / ٤٤٬٠٠٠ / 44 000), and
/// "studio" for zero bedrooms.
class ListingNumbers {
  ListingNumbers._();

  static const _digitSets = ['٠١٢٣٤٥٦٧٨٩', '۰۱۲۳۴۵۶۷۸۹', '०१२३४५६७८९'];
  static final RegExp _studio = RegExp(r'studio|استوديو|ستوديو|स्टूडियो', caseSensitive: false);
  static final RegExp _thousands = RegExp(r'(?<=\d)[,٬’' "'" r'\u00A0\u202F\u2009](?=\d{3}(?!\d))');
  static final RegExp _number = RegExp(r'\d+(?:\.\d+)?');

  /// Western digits, `٫` as the decimal point, `٬` as a thousands comma.
  static String normalizeDigits(String input) {
    final out = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      var mapped = ch;
      for (final set in _digitSets) {
        final i = set.indexOf(ch);
        if (i >= 0) mapped = '$i';
      }
      if (ch == '٫') mapped = '.';
      if (ch == '٬') mapped = ',';
      out.write(mapped);
    }
    return out.toString();
  }

  /// Digits normalized and thousands separators between digit groups removed.
  static String normalizeNumbers(String input) => normalizeDigits(input).replaceAll(_thousands, '');

  /// An amount (rent, deposit) from a number or text; null when there is none.
  static double? amount(Object? value) {
    if (value is num) return value.toDouble();
    if (value is! String) return null;
    final match = _number.firstMatch(normalizeNumbers(value.trim()));
    return match == null ? null : double.tryParse(match.group(0)!);
  }

  /// A whole count (bedrooms, bathrooms, area, floor); "studio" is 0; null when there is none.
  static int? count(Object? value) {
    if (value is num) return value.toInt();
    if (value is! String) return null;
    if (_studio.hasMatch(value)) return 0;
    return amount(value)?.toInt();
  }

  static bool isStudio(Object? value) => value is String && _studio.hasMatch(value);
}
