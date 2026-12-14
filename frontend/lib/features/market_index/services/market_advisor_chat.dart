import 'dart:convert';

import 'package:http/http.dart' as http;

/// TAQ-527: the AI market advisor is a real Gemini chat. This file holds the pure parts (the request the
/// app sends, the answer it reads back, the failures it names) so they can be tested without a widget.
/// The model is chosen by the server (GEMINI_ADVISOR_MODEL); the app never names one and never holds a key.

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

class MarketAdvisorReply {
  const MarketAdvisorReply({required this.text, this.model, this.sources = const []});

  final String text;

  /// The model id the server says it answered with (`modelVersion`), shown in the dialog's badge.
  final String? model;
  final List<MarketAdvisorSource> sources;
}

enum MarketAdvisorFailure {
  /// The per-user or per-visitor allowance is used up (HTTP 429).
  rateLimited,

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
  /// accepts 24 contents and 40000 characters; this stays well inside both.
  static const int maxHistoryTurns = 10;
  static const int maxTurnChars = 3000;
  static const int maxQuestionChars = 4000;

  /// How long the app waits. The server stops asking Gemini a few seconds before this.
  static const Duration deadline = Duration(seconds: 55);

  static const int maxSources = 6;

  static String systemPrompt({required String countryCode, required String langCode, required DateTime now}) {
    final country = countryCode == 'AE' ? 'the UAE (AED)' : 'Egypt (EGP)';
    final appLanguage = langCode == 'ar' ? 'Arabic' : langCode == 'hi' ? 'Hindi' : 'English';
    final date = now.toIso8601String().substring(0, 10);
    return '''
You are the real-estate market advisor inside "Tashil Aqar" (تسهيل عقار), a property rental and sales app for Egypt and the UAE. Talk to the user the way a candid, well-informed property analyst friend would: directly, in a real conversation.

Language: reply in the language and dialect of the user's latest message (Egyptian Arabic, Gulf Arabic, formal Arabic, English, Hindi, ...). If the message gives no clue, use $appLanguage. Never switch language on your own.

Facts: anything that depends on current facts (prices, rents, yields, mortgage rates, regulations, fees, projects, developers, news) must be checked with Google Search before you answer. Prefer recent, reputable sources, give the period a number refers to, and say so when sources disagree or the data is old. Never invent figures, listings, developers, laws or sources. If you could not verify something, say that plainly instead of guessing.

Scope: the app is currently set to $country, so use that as the default market and currency, but follow the user's question wherever it goes (other cities, other countries, general property or investing questions).

Style: answer exactly what was asked, with concrete numbers, comparisons, trade-offs and a clear recommendation or next step when they help. Ask one short clarifying question only if the answer would change a lot without it. Be as short as the question allows, no filler, do not repeat the question. Light formatting (short paragraphs, bullets, bold for key figures) is fine. You are not a licensed financial, legal or tax adviser; add one short sentence saying so only when the user is about to make a large, hard-to-reverse decision. Mention Tashil Aqar only when it is relevant, and do not advertise.

Today's date is $date.''';
  }

  /// The `request` sent to `geminiGenerate`: the system prompt, the recent history, the new question and
  /// Google Search grounding.
  static Map<String, dynamic> buildRequest({
    required String question,
    required String countryCode,
    required String langCode,
    List<MarketAdvisorTurn> history = const [],
    DateTime? now,
  }) {
    final turns = history.where((t) => t.text.trim().isNotEmpty).toList();
    var recent = turns.length > maxHistoryTurns ? turns.sublist(turns.length - maxHistoryTurns) : turns;
    // Gemini expects the conversation to open with the user.
    while (recent.isNotEmpty && !recent.first.fromUser) {
      recent = recent.sublist(1);
    }
    return {
      'system_instruction': {
        'parts': [
          {'text': systemPrompt(countryCode: countryCode, langCode: langCode, now: now ?? DateTime.now())}
        ]
      },
      'contents': [
        for (final turn in recent)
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
      'generationConfig': {
        'temperature': 0.7,
        'maxOutputTokens': 4096,
      },
    };
  }

  static String _clip(String text, int max) => text.length <= max ? text : text.substring(0, max);

  /// Turns the gateway's response into a reply, or throws a [MarketAdvisorException] that names why not.
  static MarketAdvisorReply parseResponse(http.Response response) {
    final status = response.statusCode;
    if (status == 429) throw MarketAdvisorException(MarketAdvisorFailure.rateLimited, status);
    if (status == 408 || status == 504) throw MarketAdvisorException(MarketAdvisorFailure.timeout, status);
    if (status != 200) throw MarketAdvisorException(MarketAdvisorFailure.unavailable, status);

    final Object? data;
    try {
      data = jsonDecode(response.body);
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
    return MarketAdvisorReply(
      text: text,
      model: model is String && model.trim().isNotEmpty ? model.trim() : null,
      sources: _sources(candidate?['groundingMetadata']),
    );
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
}
