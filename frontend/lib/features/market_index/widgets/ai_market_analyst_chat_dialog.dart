import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/motion/tashil_motion.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/utils/responsive_layout.dart';
import 'package:tashil_real_estate/features/market_index/services/ai_market_index_service.dart';
import 'package:tashil_real_estate/features/market_index/services/market_advisor_chat.dart';
import 'package:url_launcher/url_launcher.dart';

/// TAQ-527: a real conversation with Gemini (with Google Search grounding), not canned text. Every
/// message goes to the model together with the earlier turns; a failure is shown as an error with a
/// retry button, never as an answer. The badge names the model the server says it answered with.
class AiMarketAnalystChatDialog extends StatefulWidget {
  const AiMarketAnalystChatDialog({super.key});

  static Future<void> show(BuildContext context) {
    return TashilTransitions.showM3Dialog(
      context: context,
      barrierDismissible: true,
      builder: (_) => const AiMarketAnalystChatDialog(),
    );
  }

  @override
  State<AiMarketAnalystChatDialog> createState() => _AiMarketAnalystChatDialogState();
}

class _Message {
  const _Message({
    required this.fromUser,
    this.text = '',
    this.sources = const [],
    this.suggestions = const [],
    this.greeting = false,
  });

  final bool fromUser;
  final String text;
  final List<MarketAdvisorSource> sources;
  final List<MarketAdvisorSuggestion> suggestions;

  /// The opening line is localized when it is drawn and is never sent to Gemini.
  final bool greeting;
}

class _AiMarketAnalystChatDialogState extends State<AiMarketAnalystChatDialog> {
  final _service = AiMarketIndexService();
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final List<_Message> _messages = [const _Message(fromUser: false, greeting: true)];
  bool _isLoading = false;
  MarketAdvisorFailure? _failure;

  /// The model id of the last answer; null until Gemini has answered in this dialog.
  String? _model;

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool get _hasUserMessage => _messages.any((m) => m.fromUser);

  Future<void> _sendMessage(String raw) async {
    final query = raw.trim();
    if (query.isEmpty || _isLoading) return;
    _textController.clear();
    setState(() {
      _messages.add(_Message(fromUser: true, text: query));
      _failure = null;
    });
    await _ask();
  }

  /// Asks Gemini for the answer to the last message, with everything said before it.
  Future<void> _ask() async {
    if (_isLoading || _messages.isEmpty || !_messages.last.fromUser) return;
    final question = _messages.last.text;
    final history = [
      for (final m in _messages.sublist(0, _messages.length - 1))
        if (!m.greeting && m.text.isNotEmpty) MarketAdvisorTurn(fromUser: m.fromUser, text: m.text),
    ];
    setState(() {
      _isLoading = true;
      _failure = null;
    });
    _scrollToEnd();
    try {
      final reply = await _service.askMarketAnalyst(
        userQuery: question,
        countryCode: CountryController.isUAE ? 'AE' : 'EG',
        langCode: LocaleController.languageCode,
        history: history,
      );
      if (!mounted) return;
      setState(() {
        _messages.add(_Message(fromUser: false, text: reply.text, sources: reply.sources, suggestions: reply.searchSuggestions));
        _model = reply.model ?? _model;
        _isLoading = false;
      });
    } on MarketAdvisorException catch (e) {
      if (!mounted) return;
      setState(() {
        _failure = e.failure;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failure = MarketAdvisorFailure.unavailable;
        _isLoading = false;
      });
    }
    _scrollToEnd();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  String _failureText(AppLocalizations loc, MarketAdvisorFailure failure) {
    switch (failure) {
      case MarketAdvisorFailure.dailyLimit:
        return loc.tr('aiAdvisorErrorDailyLimit');
      case MarketAdvisorFailure.rateLimited:
        return loc.tr('aiAdvisorErrorRateLimit');
      case MarketAdvisorFailure.timeout:
        return loc.tr('aiAdvisorErrorTimeout');
      case MarketAdvisorFailure.blocked:
        return loc.tr('aiAdvisorErrorBlocked');
      case MarketAdvisorFailure.empty:
      case MarketAdvisorFailure.unavailable:
        return loc.tr('aiAdvisorErrorGeneric');
    }
  }

  Future<void> _openSource(String link) async {
    final uri = Uri.tryParse(link);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('[TAQ-527] could not open a source link: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);
    final isMobile = ResponsiveLayout.isMobile(context);

    // Not tied to a city or a country: they work for any market the user is in.
    final sampleQuestions = [
      loc.tr('aiAdvisorChip1'),
      loc.tr('aiAdvisorChip2'),
      loc.tr('aiAdvisorChip3'),
    ];

    final itemCount = _messages.length + (_isLoading ? 1 : 0) + (_failure != null ? 1 : 0);

    return Dialog(
      backgroundColor: theme.colorScheme.surface,
      insetPadding: EdgeInsets.symmetric(
        horizontal: isMobile ? 12 : 36,
        vertical: isMobile ? 16 : 28,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 720),
        child: Padding(
          padding: EdgeInsets.all(isMobile ? 16 : 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.psychology_alt_rounded,
                            color: theme.colorScheme.onPrimaryContainer,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    loc.tr('aiMarketAnalystTitle'),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: theme.colorScheme.onSurface,
                                    ),
                                  ),
                                  Container(
                                    key: const ValueKey('advisor-model-badge'),
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.secondaryContainer,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      _model ?? loc.tr('serverConfiguredModel'),
                                      style: TextStyle(
                                        color: theme.colorScheme.onSecondaryContainer,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                loc.tr('aiMarketAnalystSubtitle'),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  TashilIconButton(
                    icon: Icons.close,
                    tooltip: loc.tr('close'),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Divider(height: 24, color: theme.colorScheme.outlineVariant),

              // Chat messages
              Expanded(
                child: ListView.separated(
                  controller: _scrollController,
                  itemCount: itemCount,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    if (index < _messages.length) {
                      return _buildMessage(context, loc, _messages[index], isMobile);
                    }
                    if (_isLoading && index == _messages.length) return _buildTyping(theme, loc);
                    return _buildError(theme, loc, _failure!);
                  },
                ),
              ),

              const SizedBox(height: 10),

              // Suggested prompts, only before the conversation starts
              if (!_hasUserMessage && !_isLoading)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final q in sampleQuestions)
                        ActionChip(
                          label: Text(
                            q,
                            style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface),
                          ),
                          backgroundColor: theme.colorScheme.surfaceContainerHigh,
                          side: BorderSide(color: theme.colorScheme.outlineVariant),
                          onPressed: () => _sendMessage(q),
                        ),
                    ],
                  ),
                ),

              // Input bar
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _textController,
                      onSubmitted: _sendMessage,
                      textInputAction: TextInputAction.send,
                      decoration: InputDecoration(
                        hintText: loc.tr('askMarketAnalystPlaceholder'),
                        hintStyle: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                        prefixIcon: Icon(Icons.search, size: 18, color: theme.colorScheme.onSurfaceVariant),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: theme.colorScheme.primary, width: 1.5),
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TashilIconButton(
                    icon: Icons.send_rounded,
                    tooltip: loc.tr('send'),
                    variant: TashilIconButtonVariant.filled,
                    onPressed: () => _sendMessage(_textController.text),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessage(BuildContext context, AppLocalizations loc, _Message msg, bool isMobile) {
    final theme = Theme.of(context);
    final isUser = msg.fromUser;
    final text = msg.greeting ? loc.tr('aiAdvisorGreeting') : msg.text;
    final style = TextStyle(
      color: isUser ? theme.colorScheme.onPrimary : theme.colorScheme.onSurface,
      fontSize: 13,
      height: 1.45,
    );
    return Align(
      alignment: isUser ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        constraints: BoxConstraints(maxWidth: isMobile ? 300 : 540),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isUser ? theme.colorScheme.primary : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(14),
          border: isUser ? null : Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SelectableText.rich(
              TextSpan(children: isUser ? [TextSpan(text: text, style: style)] : advisorMarkdownSpans(text, style)),
              textDirection: advisorTextDirection(text),
            ),
            if (msg.sources.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                loc.tr('aiAdvisorSources'),
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final source in msg.sources)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(Icons.link, size: 14, color: theme.colorScheme.onSurfaceVariant),
                      label: Text(
                        source.title,
                        style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurface),
                      ),
                      backgroundColor: theme.colorScheme.surfaceContainerHigh,
                      side: BorderSide(color: theme.colorScheme.outlineVariant),
                      onPressed: () => _openSource(source.uri),
                    ),
                ],
              ),
            ],
            if (msg.suggestions.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                key: const ValueKey('advisor-search-suggestions'),
                children: [
                  Icon(Icons.search, size: 14, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Text(
                    loc.tr('aiAdvisorSearchSuggestions'),
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final suggestion in msg.suggestions)
                    ActionChip(
                      key: ValueKey('advisor-suggestion-${suggestion.label}'),
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        suggestion.label,
                        style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface),
                      ),
                      backgroundColor: theme.colorScheme.surface,
                      side: BorderSide(color: theme.colorScheme.outlineVariant),
                      shape: const StadiumBorder(),
                      onPressed: () => _openSource(suggestion.uri),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTyping(ThemeData theme, AppLocalizations loc) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: theme.colorScheme.primary),
            ),
            const SizedBox(width: 10),
            Text(
              loc.tr('geminiAnalyzingMarketData'),
              style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError(ThemeData theme, AppLocalizations loc, MarketAdvisorFailure failure) {
    return Container(
      key: const ValueKey('advisor-error'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.error.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: theme.colorScheme.error),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _failureText(loc, failure),
              style: TextStyle(fontSize: 12, color: theme.colorScheme.onErrorContainer),
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            key: const ValueKey('advisor-retry'),
            onPressed: _ask,
            icon: const Icon(Icons.refresh, size: 16),
            label: Text(loc.tr('snackbarRetry')),
          ),
        ],
      ),
    );
  }
}

/// Right-to-left when the text's first letter is Arabic, Hebrew or similar, so an English answer in an
/// Arabic app (or the other way round) is laid out in its own direction.
@visibleForTesting
TextDirection advisorTextDirection(String text) {
  for (final rune in text.runes) {
    if ((rune >= 0x0590 && rune <= 0x08FF) || (rune >= 0xFB1D && rune <= 0xFEFF)) return TextDirection.rtl;
    if ((rune >= 0x41 && rune <= 0x5A) || (rune >= 0x61 && rune <= 0x7A) || (rune >= 0x0900 && rune <= 0x097F)) {
      return TextDirection.ltr;
    }
  }
  return TextDirection.ltr;
}

final RegExp _advisorHeading = RegExp(r'^\s{0,3}#{1,6}\s+');
final RegExp _advisorBullet = RegExp(r'^(\s*)[*\-•]\s+');
final RegExp _advisorItalic = RegExp(r'(?<![*\w])\*(?!\s)([^*\n]+?)(?<!\s)\*(?![*\w])');

/// Gemini answers with light Markdown (**bold**, "* " bullets, "#" headings). This shows it as text with
/// bold and bullets instead of raw asterisks.
@visibleForTesting
List<InlineSpan> advisorMarkdownSpans(String text, TextStyle base) {
  final bold = base.copyWith(fontWeight: FontWeight.bold);
  final spans = <InlineSpan>[];
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    var wholeLineBold = false;
    final heading = _advisorHeading.firstMatch(line);
    if (heading != null) {
      line = line.substring(heading.end);
      wholeLineBold = true;
    }
    final bullet = _advisorBullet.firstMatch(line);
    if (bullet != null) line = '${bullet.group(1)}• ${line.substring(bullet.end)}';
    final parts = line.split('**');
    for (var p = 0; p < parts.length; p++) {
      if (parts[p].isEmpty) continue;
      final piece = parts[p].replaceAllMapped(_advisorItalic, (m) => m.group(1)!);
      spans.add(TextSpan(text: piece, style: wholeLineBold || p.isOdd ? bold : base));
    }
    if (i < lines.length - 1) spans.add(TextSpan(text: '\n', style: base));
  }
  return spans;
}
