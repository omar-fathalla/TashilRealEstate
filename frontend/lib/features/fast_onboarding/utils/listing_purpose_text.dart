/// TAQ-362: AI-written listing titles match the listing's purpose, both ways. Tashil Aqar lists
/// rentals, so a rental title never says «للبيع» / "for sale"; a sale title (should sale listings
/// ever exist) never says «للإيجار» / "for rent".
enum ListingPurpose { rent, sale }

/// Every listing on the platform today is a rental.
const ListingPurpose platformListingPurpose = ListingPurpose.rent;

final Map<ListingPurpose, List<RegExp>> _wrongWords = {
  ListingPurpose.rent: [RegExp('للبيع'), RegExp(r'for\s+sale', caseSensitive: false), RegExp('बिक्री के लिए')],
  ListingPurpose.sale: [RegExp('لل[إا]يجار'), RegExp(r'for\s+rent', caseSensitive: false), RegExp('किराए के लिए')],
};

const Map<ListingPurpose, List<String>> _rightWords = {
  ListingPurpose.rent: ['للإيجار', 'for rent', 'किराए के लिए'],
  ListingPurpose.sale: ['للبيع', 'for sale', 'बिक्री के लिए'],
};

/// [title] with the other purpose's words («للبيع» / "for sale" for a rental) replaced by this
/// purpose's words. Anything else in the title is unchanged.
String titleForPurpose(String title, ListingPurpose purpose) {
  var out = title;
  final wrong = _wrongWords[purpose]!;
  final right = _rightWords[purpose]!;
  for (var i = 0; i < wrong.length; i++) {
    out = out.replaceAll(wrong[i], right[i]);
  }
  return out;
}

/// The prompt rule for the AI (listing parse and copywriting).
String listingPurposePromptRule(ListingPurpose purpose) => purpose == ListingPurpose.rent
    ? '''LISTING PURPOSE RULE (TAQ-362):
This listing is FOR RENT. Every title and description describes a rental («للإيجار», "for rent", "किराए के लिए"). Never write «للبيع», "for sale" or "बिक्री के लिए".'''
    : '''LISTING PURPOSE RULE (TAQ-362):
This listing is FOR SALE. Every title and description describes a sale («للبيع», "for sale", "बिक्री के लिए"). Never write «للإيجار», "for rent" or "किराए के लिए".''';

/// TAQ-376: an AI listing title, tidied. The other purpose's words are swapped (TAQ-362), runs
/// of spaces become one, there is no space before a comma, and when the purpose word
/// («للإيجار» / "for rent" / "किराए के लिए") is missing it is added at the end. An empty title
/// stays empty.
String cleanListingTitle(String title, ListingPurpose purpose) {
  var out = titleForPurpose(title, purpose)
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(RegExp(r' ([،,])'), (m) => m[1]!)
      .trim();
  if (out.isEmpty) return out;
  final right = _rightWords[purpose]!;
  final lower = out.toLowerCase();
  if (!right.any((w) => lower.contains(w.toLowerCase()))) {
    final isArabic = RegExp('[\u0600-\u06FF]').hasMatch(out);
    final isHindi = RegExp('[\u0900-\u097F]').hasMatch(out);
    out = '$out ${isHindi ? right[2] : (isArabic ? right[0] : right[1])}';
  }
  return out;
}

/// TAQ-376: titles built from the parsed details when the AI gave none. They say only what is
/// known (type, purpose, area, place) and claim nothing else, e.g. «شقة للإيجار 120 م² في سموحة،
/// الإسكندرية».
({String ar, String en, String hi}) fallbackListingTitles({
  required num area,
  required String district,
  required String city,
  String? building,
  ListingPurpose purpose = platformListingPurpose,
}) {
  final right = _rightWords[purpose]!;
  final a = area > 0 ? (area == area.roundToDouble() ? area.round().toString() : area.toString()) : '';
  final d = district.trim();
  final c = city.trim();
  final b = (building ?? '').trim();
  final place = d.isNotEmpty ? d : c;
  final tail = (d.isNotEmpty && c.isNotEmpty && c != d) ? c : '';
  final bPart = b.isNotEmpty ? ' ($b)' : '';

  final ar = StringBuffer('شقة ${right[0]}');
  if (a.isNotEmpty) ar.write(' $a م²');
  if (place.isNotEmpty) ar.write(' في $place');
  ar.write(bPart);
  if (tail.isNotEmpty) ar.write('، $tail');

  final en = StringBuffer('Apartment ${right[1]}');
  if (a.isNotEmpty) en.write(', $a m²');
  if (place.isNotEmpty) en.write(' in $place');
  en.write(bPart);
  if (tail.isNotEmpty) en.write(', $tail');

  final hi = StringBuffer('अपार्टमेंट ${right[2]}');
  if (a.isNotEmpty) hi.write(', $a m²');
  if (place.isNotEmpty) hi.write(', $place');
  hi.write(bPart);
  if (tail.isNotEmpty) hi.write(', $tail');

  return (ar: ar.toString(), en: en.toString(), hi: hi.toString());
}
