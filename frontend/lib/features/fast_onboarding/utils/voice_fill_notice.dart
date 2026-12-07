import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/snackbars/tashil_snackbars.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';

/// TAQ-374: what the owner is told after the voice dialog filled the form. An AI fill gets the
/// success message. A fill by the on-device parser gets only the warning, because a success
/// message right after it would remove the warning (every snackbar hides the one before it) and
/// would say AI did the work.
void showVoiceFillNotice(BuildContext context, {required bool local}) {
  final loc = AppLocalizations.of(context);
  if (local) {
    TashilSnackBar.showWarning(
      context: context,
      message: loc.tr('aiFillLocalParserNotice'),
      duration: const Duration(seconds: 8),
    );
  } else {
    TashilSnackBar.showSuccess(
      context: context,
      message: loc.tr('voiceAutofillSuccessNotice'),
    );
  }
}

/// TAQ-385: the local-fill warning, shown inside the form under the Voice button. A snackbar was
/// drawn behind the property dialog and replaced by the location notice a moment later, and it
/// cut the text to two lines (TAQ-386). This stays, with the whole text, until the owner closes
/// it or a later fill comes from the AI.
class VoiceLocalFillBanner extends StatelessWidget {
  const VoiceLocalFillBanner({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 4, 10),
        decoration: BoxDecoration(
          color: Colors.amber.shade50,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.amber.shade700),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(Icons.warning_amber_rounded, color: Colors.amber.shade900, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  loc.tr('aiFillLocalParserNotice'),
                  style: const TextStyle(color: Colors.black87, fontSize: 13, fontWeight: FontWeight.w600, height: 1.35),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 20, color: Colors.black54),
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              visualDensity: VisualDensity.compact,
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

/// TAQ-284 / TAQ-387: whether a fill may write a new description. Never while editing a listing
/// and never over text the user wrote or changed. A description that is still exactly the AI's
/// text from an earlier fill describes the old specs, so a later voice fill replaces it.
bool suggestDescriptionAfterFill({
  required bool isEditing,
  required bool hasDescription,
  required bool untouchedAiDescription,
  required bool hasSpecs,
}) =>
    !isEditing && hasSpecs && (!hasDescription || untouchedAiDescription);
