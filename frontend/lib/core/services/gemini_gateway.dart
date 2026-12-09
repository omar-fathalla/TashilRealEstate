import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:tashil_real_estate/core/services/session_guard.dart';

/// The AI features the `geminiGenerate` Cloud Function accepts. The server decides which of
/// them signed-out visitors may use and how often.
enum GeminiFeature {
  valuation('valuation'),
  geocoding('geocoding'),
  marketIndex('market_index'),
  imageModeration('image_moderation'),
  voiceBroker('voice_broker'),
  semanticSearch('semantic_search'),
  legalAdvisor('legal_advisor'),
  onboarding('onboarding'),
  documentOcr('document_ocr');

  const GeminiFeature(this.wireName);
  final String wireName;
}

typedef GeminiCallable = Future<Object?> Function(Map<String, dynamic> payload);

/// The only way the app talks to Gemini. Requests go to the `geminiGenerate` callable,
/// which holds the API key in Secret Manager; the client never sees a key or a Gemini URL.
///
/// Results come back as an [http.Response] in Gemini's own JSON shape, so callers keep
/// parsing `candidates[0].content.parts`. Failures become non-200 responses, never throws.
class GeminiGateway {
  GeminiGateway._();

  static const String functionName = 'geminiGenerate';

  @visibleForTesting
  static GeminiCallable? callOverride;

  static Future<Object?> _invoke(Map<String, dynamic> payload, Duration timeout) async {
    final override = callOverride;
    if (override != null) return override(payload);
    final callable = FirebaseFunctions.instance.httpsCallable(
      functionName,
      options: HttpsCallableOptions(timeout: timeout),
    );
    final result = await SessionGuard.instance.run(() => callable.call<Object?>(payload));
    return result.data;
  }

  // Identical requests that overlap share one server call, so a double tap or two handlers
  // firing for one action cost a single rate-limited request.
  static final Map<String, Future<http.Response>> _inFlight = {};

  @visibleForTesting
  static int get inFlightCount => _inFlight.length;

  /// TAQ-291: the model id the server actually answered with (the response's
  /// `modelVersion`). Only a plain model id is kept; nothing else from the
  /// server config is exposed. Null until the first successful call.
  static final ValueNotifier<String?> servedModel = ValueNotifier<String?>(null);
  static final RegExp _modelId = RegExp(r'^[a-z0-9][a-z0-9.\-]{0,63}$');

  @visibleForTesting
  static void recordServedModel(Object? value) {
    if (value is String && _modelId.hasMatch(value.trim())) servedModel.value = value.trim();
  }

  static Future<http.Response> generate({
    required GeminiFeature feature,
    required Map<String, dynamic> request,
    Duration timeout = const Duration(seconds: 55),
    String? requestId,
    Map<String, Object>? context,
    Duration? serverDeadline,
  }) {
    // TAQ-326: no model is sent; the server picks it.
    final payload = <String, dynamic>{
      'feature': feature.wireName,
      'request': request,
      // TAQ-334: a run's idempotency key; a retry with the same key is answered once.
      if (requestId != null) 'requestId': requestId,
      // TAQ-342: e.g. the valuation's country, so the server can check the answer's currency.
      if (context != null) 'context': context,
      // TAQ-409: how long this app waits. The server stops asking Gemini a few seconds before that
      // and gives the quota unit back, so an answer the app has stopped waiting for is never charged.
      if (serverDeadline != null) 'deadlineMs': serverDeadline.inMilliseconds,
    };
    final String key;
    try {
      key = jsonEncode(payload);
    } catch (_) {
      return _send(feature, payload, timeout);
    }
    final pending = _inFlight[key];
    if (pending != null) return pending;
    final call = _send(feature, payload, timeout);
    _inFlight[key] = call;
    call.whenComplete(() => _inFlight.remove(key));
    return call;
  }

  /// TAQ-427: how long the app waited for one call, from the first line of the call to its end. The
  /// server logs only its own handler time, so this is what splits the phone's and network's share from it.
  /// Only the feature, the status and the milliseconds are logged, never the request or the answer.
  static void _logElapsed(GeminiFeature feature, Stopwatch watch, int status, Duration timeout) {
    debugPrint('[TAQ-427] ${feature.wireName} status=$status elapsed=${watch.elapsedMilliseconds}ms waits=${timeout.inMilliseconds}ms');
  }

  static Future<http.Response> _send(GeminiFeature feature, Map<String, dynamic> payload, Duration timeout) async {
    final watch = Stopwatch()..start();
    try {
      final data = await _invoke(payload, timeout).timeout(timeout);
      if (data is Map) recordServedModel(data['modelVersion']);
      _logElapsed(feature, watch, 200, timeout);
      return http.Response(jsonEncode(data), 200, headers: _jsonHeaders);
    } on FirebaseFunctionsException catch (error) {
      final status = statusForCode(error.code);
      _logElapsed(feature, watch, status, timeout);
      return _failure(status, error.message ?? error.code, details: _plainDetails(error.details));
    } on TimeoutException {
      _logElapsed(feature, watch, 504, timeout);
      return _failure(504, 'deadline-exceeded');
    } catch (error) {
      debugPrint('GeminiGateway ${feature.wireName} failed: ${error.runtimeType}');
      _logElapsed(feature, watch, 503, timeout);
      return _failure(503, 'unavailable');
    }
  }

  static const Map<String, String> _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

  // TAQ-322: keeps the server's quota details (plain values only), e.g. which allowance ran out.
  static Map<String, Object>? _plainDetails(Object? details) {
    if (details is! Map) return null;
    final plain = <String, Object>{};
    details.forEach((key, value) {
      if (key is String && (value is String || value is num || value is bool)) plain[key] = value;
    });
    return plain.isEmpty ? null : plain;
  }

  static http.Response _failure(int status, String message, {Map<String, Object>? details}) => http.Response(
        jsonEncode({
          'error': {'code': status, 'message': message, if (details != null) 'details': details}
        }),
        status,
        headers: _jsonHeaders,
      );

  @visibleForTesting
  static int statusForCode(String code) {
    switch (code) {
      case 'invalid-argument':
        return 400;
      case 'unauthenticated':
        return 401;
      case 'permission-denied':
        return 403;
      case 'resource-exhausted':
        return 429;
      case 'deadline-exceeded':
        return 504;
      default:
        return 503;
    }
  }
}
