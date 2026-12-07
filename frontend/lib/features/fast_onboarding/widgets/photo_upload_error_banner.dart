import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';

/// The inline error under the publish form (photo upload failed, or offline save). TAQ-413: it holds
/// the localisation KEY and translates it on every build, so it follows a language switch at once
/// instead of keeping the text of the language it was raised in.
class PhotoUploadErrorBanner extends StatelessWidget {
  const PhotoUploadErrorBanner({super.key, required this.messageKey});

  final String messageKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('photoUploadErrorBanner'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(12)),
      child: Text(
        AppLocalizations.of(context).tr(messageKey),
        style: TextStyle(color: scheme.onErrorContainer, fontSize: 13),
      ),
    );
  }
}
