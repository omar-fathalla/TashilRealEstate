import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';
import '../localization/locale_controller.dart';
import '../services/gemini_gateway.dart';

/// TAQ-296: the one place the app names the AI model. It is the model id the server answered
/// with (`GeminiGateway.servedModel`); before the first AI call it says "Server-configured model".
/// No keys, endpoints or other config are ever shown.
class ActiveAiModel {
  const ActiveAiModel._();

  static String label(AppLocalizations loc) => GeminiGateway.servedModel.value ?? loc.tr('serverConfiguredModel');
}

class ActiveAiModelText extends StatelessWidget {
  const ActiveAiModelText({super.key, this.style, this.maxLines, this.overflow});

  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    // TAQ-302: rebuilds on a language change too, so the fallback text never stays in the old
    // language (the widget is often const, so its parent does not rebuild it).
    return ListenableBuilder(
      listenable: Listenable.merge([GeminiGateway.servedModel, LocaleController.currentLocale]),
      builder: (context, _) => Text(
        ActiveAiModel.label(AppLocalizations.of(context)),
        style: style,
        maxLines: maxLines,
        overflow: overflow,
      ),
    );
  }
}
