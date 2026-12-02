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
