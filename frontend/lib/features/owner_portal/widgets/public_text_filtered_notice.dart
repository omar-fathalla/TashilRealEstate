import 'package:flutter/material.dart';

import '../../../core/localization/app_localizations.dart';

/// TAQ-446: reads the owner's `public_text_filtered` notice fresh from the server for one listing, or null
/// when it cannot be read (offline, signed out): the form then keeps the notice it opened with.
typedef PublicTextFilteredLoader = Future<List<String>?> Function(String propertyId);

/// TAQ-440: tells the owner which of their texts the public copy changed because it looked like a
/// phone number. The names come from the server's `public_text_filtered` notice (field names only).
class PublicTextFiltered {
  const PublicTextFiltered._();

  static String fieldLabel(AppLocalizations loc, String field) => loc.tr('publicTextField_$field');

  /// One sentence naming every affected field, or null when nothing was changed.
  static String? message(AppLocalizations loc, List<String> fields) {
    if (fields.isEmpty) return null;
    final separator = loc.locale.languageCode == 'ar' ? '، ' : ', ';
    return loc.tr('publicTextFilteredNotice').replaceAll('{fields}', fields.map((f) => fieldLabel(loc, f)).join(separator));
  }

  /// The hint under one field, or null when that field was not changed.
  static String? hintFor(AppLocalizations loc, List<String> fields, String field) {
    if (!fields.contains(field)) return null;
    return loc.tr('publicTextFilteredHint').replaceAll('{field}', fieldLabel(loc, field));
  }
}

/// A short warning banner for the owner's form and list card; nothing when no field was changed.
class PublicTextFilteredBanner extends StatelessWidget {
  final List<String> fields;
  const PublicTextFilteredBanner({super.key, required this.fields});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final text = PublicTextFiltered.message(loc, fields);
    if (text == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('public-text-filtered-banner'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: scheme.onTertiaryContainer),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(fontSize: 12, color: scheme.onTertiaryContainer))),
        ],
      ),
    );
  }
}