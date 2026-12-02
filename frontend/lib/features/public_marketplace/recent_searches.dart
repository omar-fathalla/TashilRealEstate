/// TAQ-258: the visitor's own recent searches, newest first, per country. They are kept for
/// the app session only. Nothing is pre-filled, so a fresh install shows no "history".
class RecentSearches {
  RecentSearches._();

  static const int maxEntries = 5;
  static final Map<String, List<String>> _byCountry = {};

  static List<String> forCountry(String country) => List.unmodifiable(_byCountry[country] ?? const []);

  static void record(String country, String query) {
    final q = query.trim();
    if (q.length < 2) return;
    final list = _byCountry.putIfAbsent(country, () => []);
    list.removeWhere((e) => e.toLowerCase() == q.toLowerCase());
    list.insert(0, q);
    if (list.length > maxEntries) list.removeRange(maxEntries, list.length);
  }

  static void clear() => _byCountry.clear();
}
