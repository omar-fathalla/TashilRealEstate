import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';

/// TAQ-275: marks a SuperAdmin view whose figures are illustrative, in the same style as the
/// investor dashboard's sample-data notice (TAQ-181).
class SampleDataNotice extends StatelessWidget {
  final String messageKey;

  const SampleDataNotice({super.key, required this.messageKey});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 20, color: colorScheme.onTertiaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              loc.tr(messageKey),
              style: TextStyle(fontSize: 13, height: 1.4, color: colorScheme.onTertiaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}