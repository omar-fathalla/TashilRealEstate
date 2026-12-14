import 'dart:convert';

import 'package:http/http.dart' as http;

/// TAQ-527: the AI market advisor is a real Gemini chat. This file holds the pure parts (the request the
/// app sends, the answer it reads back, the failures it names) so they can be tested without a widget.
/// The model, the system prompt and the Google Search tool are owned by the server (feature market_index);
/// the app never names a model, never sends instructions the server would trust and never holds a key.

/// One turn of the conversation the advisor already had with the user.
class MarketAdvisorTurn {
  const MarketAdvisorTurn({required this.fromUser, required this.text});

  final bool fromUser;
  final String text;
}

/// A web page Gemini's Google Search grounding used for an answer.
class MarketAdvisorSource {
  const MarketAdvisorSource({required this.title, required this.uri});

  final String title;
  final String uri;
}

/// One Google Search Suggestion chip (the Gemini API terms require showing these with grounded answers).
class MarketAdvisorSuggestion {
  const MarketAdvisorSuggestion({required this.label, required this.uri});

  final String label;
  final String uri;
}

class MarketAdvisorReply {
  const MarketAdvisorReply({
    required this.text,
    this.model,
    this.sources = const [],
    this.searchSuggestions = const [],
  });

  final String text;

  /// The model id the server says it answered with (`modelVersion`), shown in the dialog's badge.
  final String? model;
  final List<MarketAdvisorSource> sources;
  final List<MarketAdvisorSuggestion> searchSuggestions;
}

enum MarketAdvisorFailure {
  /// Too many questions in a short time (HTTP 429, retry in a minute).
  rateLimited,

  /// Today's allowance is used up (HTTP 429, retry tomorrow).
  dailyLimit,

  /// The call took longer than the app waits.
  timeout,

  /// The server, the network or Gemini could not answer.
  unavailable,

  /// Gemini declined to answer this message (safety or policy).
  blocked,

  /// Gemini answered with no text.
  empty,
}

class MarketAdvisorException implements Exception {
  const MarketAdvisorException(this.failure, [this.statusCode]);

  final MarketAdvisorFailure failure;
  final int? statusCode;

  @override
  String toString() => 'MarketAdvisorException($failure${statusCode == null ? '' : ', $statusCode'})';
}

class MarketAdvisorChat {
  const MarketAdvisorChat._();

  /// How many earlier turns go back to Gemini with a new question, and how long each may be. The server
  /// accepts at most 21 contents (these 10 turns plus the question) of 4000 characters each.
  static const int maxHistoryTurns = 10;
  static const int maxTurnChars = 3000;
  static const int maxQuestionChars = 4000;

  /// How long the app waits. The server stops asking Gemini a few seconds before this.
  static const Duration deadline = Duration(seconds: 55);

  static const int maxSources = 6;
  static const int maxSuggestions = 8;

  /// The `context` sent with the request: only the app's country and language, which the server maps
  /// onto its own prompt wording.
  static Map<String, Object> context({required String countryCode, required String langCode}) => {
        'country': countryCode == 'AE' ? 'AE' : 'EG',
        'lang': const {'ar', 'en', 'hi'}.contains(langCode) ? langCode : 'en',
      };

  /// The conversation to send: recent turns that alternate user/model and start with the user. A question
  /// that never got an answer (it failed, then the user asked something else) is dropped, so the history
  /// never holds two user turns in a row.
  static List<MarketAdvisorTurn> normalizeHistory(List<MarketAdvisorTurn> history) {
    final out = <MarketAdvisorTurn>[];
    for (final turn in history) {
      if (turn.text.trim().isEmpty) continue;
      if (out.isNotEmpty && out.last.fromUser == turn.fromUser) out.removeLast();
      out.add(turn);
    }
    // the new question follows, so a history that ends with an unanswered user turn drops it
    if (out.isNotEmpty && out.last.fromUser) out.removeLast();
    var recent = out.length > maxHistoryTurns ? out.sublist(out.length - maxHistoryTurns) : out;
    // Gemini expects the conversation to open with the user.
    while (recent.isNotEmpty && !recent.first.fromUser) {
      recent = recent.sublist(1);
    }
    return recent;
  }

  /// The `request` sent to `geminiGenerate`: the recent history and the new question. The system prompt,
  /// the model, the thinking level and the sampling settings are the server's.
  static Map<String, dynamic> buildRequest({
    required String question,
    List<MarketAdvisorTurn> history = const [],
  }) {
    return {
      'contents': [
        for (final turn in normalizeHistory(history))
          {
            'role': turn.fromUser ? 'user' : 'model',
            'parts': [
              {'text': _clip(turn.text.trim(), maxTurnChars)}
            ]
          },
        {
          'role': 'user',
          'parts': [
            {'text': _clip(question.trim(), maxQuestionChars)}
          ]
        },
      ],
      'tools': [
        {'google_search': <String, dynamic>{}}
      ],
      'generationConfig': {'maxOutputTokens': 4096},
    };
  }

  static String _clip(String text, int max) => text.length <= max ? text : text.substring(0, max);

  /// Turns the gateway's response into a reply, or throws a [MarketAdvisorException] that names why not.
  static MarketAdvisorReply parseResponse(http.Response response) {
    final status = response.statusCode;
    if (status == 429) throw MarketAdvisorException(_isDailyLimit(response) ? MarketAdvisorFailure.dailyLimit : MarketAdvisorFailure.rateLimited, status);
    if (status == 408 || status == 504) throw MarketAdvisorException(MarketAdvisorFailure.timeout, status);
    if (status != 200) throw MarketAdvisorException(MarketAdvisorFailure.unavailable, status);

    final Object? data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw MarketAdvisorException(MarketAdvisorFailure.unavailable, status);
    }
    if (data is! Map) throw MarketAdvisorException(MarketAdvisorFailure.unavailable, status);

    final candidates = data['candidates'];
    final candidate = candidates is List && candidates.isNotEmpty && candidates.first is Map ? candidates.first as Map : null;
    final text = candidate == null ? '' : _answerText(candidate['content']);
    if (text.isEmpty) {
      final feedback = data['promptFeedback'];
      final blocked = feedback is Map && feedback['blockReason'] != null;
      final finish = candidate?['finishReason'];
      final declined = finish is String && const {'SAFETY', 'PROHIBITED_CONTENT', 'BLOCKLIST', 'SPII', 'RECITATION'}.contains(finish);
      throw MarketAdvisorException(blocked || declined ? MarketAdvisorFailure.blocked : MarketAdvisorFailure.empty, status);
    }

    final model = data['modelVersion'];
    final grounding = candidate?['groundingMetadata'];
    return MarketAdvisorReply(
      text: text,
      model: model is String && model.trim().isNotEmpty ? model.trim() : null,
      sources: _sources(grounding),
      searchSuggestions: grounding is Map ? parseSearchSuggestions(_renderedContent(grounding)) : const [],
    );
  }

  /// The server marks a spent daily allowance with `details.retry == 'day'` (a per-minute stop says 'minute').
  static bool _isDailyLimit(http.Response response) {
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      final error = body is Map ? body['error'] : null;
      final details = error is Map ? error['details'] : null;
      return details is Map && details['retry'] == 'day';
    } catch (_) {
      return false;
    }
  }

  static String _answerText(Object? content) {
    if (content is! Map) return '';
    final parts = content['parts'];
    if (parts is! List) return '';
    final buffer = StringBuffer();
    for (final part in parts) {
      if (part is! Map || part['thought'] == true) continue;
      final text = part['text'];
      if (text is String) buffer.write(text);
    }
    return buffer.toString().trim();
  }

  static List<MarketAdvisorSource> _sources(Object? grounding) {
    if (grounding is! Map) return const [];
    final chunks = grounding['groundingChunks'];
    if (chunks is! List) return const [];
    final seen = <String>{};
    final out = <MarketAdvisorSource>[];
    for (final chunk in chunks) {
      final web = chunk is Map ? chunk['web'] : null;
      if (web is! Map) continue;
      final uri = web['uri'];
      if (uri is! String) continue;
      final parsed = Uri.tryParse(uri);
      if (parsed == null || !(parsed.scheme == 'https' || parsed.scheme == 'http')) continue;
      final title = web['title'];
      final label = title is String && title.trim().isNotEmpty ? title.trim() : parsed.host;
      if (!seen.add(label.toLowerCase())) continue;
      out.add(MarketAdvisorSource(title: label, uri: uri));
      if (out.length >= maxSources) break;
    }
    return out;
  }

  static String? _renderedContent(Map grounding) {
    final entry = grounding['searchEntryPoint'];
    final html = entry is Map ? entry['renderedContent'] : null;
    return html is String ? html : null;
  }

  static final RegExp _anchor = RegExp(
    r'''<a\b[^>]*?\bhref\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>(.*?)</a\s*>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _tag = RegExp(r'<[^>]*>');
  static final RegExp _entity = RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos|nbsp);');

  /// The Google Search Suggestion chips in the `renderedContent` HTML the Gemini API returns with a grounded
  /// answer. The HTML is never rendered or run: only each chip's link and label are read, the label as plain
  /// text, and a chip is kept only when its link is an https google.com one. A tap opens that link in the
  /// external browser.
  static List<MarketAdvisorSuggestion> parseSearchSuggestions(String? html) {
    if (html == null || html.isEmpty) return const [];
    final seen = <String>{};
    final out = <MarketAdvisorSuggestion>[];
    for (final match in _anchor.allMatches(html)) {
      final href = _decodeEntities((match.group(1) ?? match.group(2) ?? '').trim());
      final uri = Uri.tryParse(href);
      if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) continue;
      final host = uri.host.toLowerCase();
      if (host != 'google.com' && !host.endsWith('.google.com')) continue;
      var label = _decodeEntities((match.group(3) ?? '').replaceAll(_tag, ' ')).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (label.isEmpty) continue;
      if (label.length > 80) label = label.substring(0, 80);
      if (!seen.add(label.toLowerCase())) continue;
      out.add(MarketAdvisorSuggestion(label: label, uri: uri.toString()));
      if (out.length >= maxSuggestions) break;
    }
    return out;
  }

  static String _decodeEntities(String text) => text.replaceAllMapped(_entity, (m) {
        final name = m.group(1)!;
        switch (name) {
          case 'amp':
            return '&';
          case 'lt':
            return '<';
          case 'gt':
            return '>';
          case 'quot':
            return '"';
          case 'apos':
            return "'";
          case 'nbsp':
            return ' ';
        }
        final code = name.startsWith('#x') ? int.tryParse(name.substring(2), radix: 16) : int.tryParse(name.substring(1));
        return code == null || code <= 0 || code > 0x10FFFF ? '' : String.fromCharCode(code);
      });
}
