import 'package:flutter/services.dart';

/// TAQ-351: Arabic-Indic (٠-٩), Persian (۰-۹) and Devanagari (०-९) digits typed into a number
/// field become 0-9, and the Arabic decimal separator «٫» becomes «.». Each character maps to
/// exactly one character, so the cursor and selection stay where they were.
class LatinDigitsFormatter extends TextInputFormatter {
  const LatinDigitsFormatter();

  static String normalize(String input) {
    final out = StringBuffer();
    for (final r in input.runes) {
      if (r >= 0x0660 && r <= 0x0669) {
        out.writeCharCode(0x30 + r - 0x0660);
      } else if (r >= 0x06F0 && r <= 0x06F9) {
        out.writeCharCode(0x30 + r - 0x06F0);
      } else if (r >= 0x0966 && r <= 0x096F) {
        out.writeCharCode(0x30 + r - 0x0966);
      } else if (r == 0x066B) {
        out.write('.');
      } else {
        out.writeCharCode(r);
      }
    }
    return out.toString();
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = normalize(newValue.text);
    if (text == newValue.text) return newValue;
    return newValue.copyWith(text: text);
  }
}
