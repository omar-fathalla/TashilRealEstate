/// TAQ-289: keeps model-generated valuation text in the UI language.
class ValuationText {
  static final RegExp _arabic = RegExp(r'[\u0600-\u06FF]');

  static bool hasArabic(String text) => _arabic.hasMatch(text);

  /// [text] when it suits [lang], otherwise [fallback]. An English or Hindi screen never shows an
  /// Arabic comp title or location the model returned. Arabic screens keep Latin place names.
  static String inLanguage(String text, String lang, {String fallback = ''}) {
    final t = text.trim();
    if (t.isEmpty) return fallback;
    if (lang != 'ar' && hasArabic(t)) return fallback;
    return t;
  }
}
