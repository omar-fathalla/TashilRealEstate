import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:tashil_real_estate/core/services/app_check_service.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/services/valuation_timing.dart';
import 'package:tashil_real_estate/core/services/valuation_quota.dart';
import 'package:tashil_real_estate/core/services/location/location_geocoding_service.dart';
import 'package:tashil_real_estate/features/smart_valuation/models/smart_valuation_model.dart';
import 'package:tashil_real_estate/features/smart_valuation/valuation_text.dart';

class QuotaExceededException implements Exception {
  final String message;
  QuotaExceededException(this.message);
  @override
  String toString() => message;
}

/// Service that leverages Google Gemini Flash API for Real Estate AI Valuation (Zestimate)
class GeminiAiService {
  static final GeminiAiService _instance = GeminiAiService._internal();
  factory GeminiAiService() => _instance;
  GeminiAiService._internal();

  /// TAQ-334/342: how long one valuation waits for the server. Dev logs (retest 9, 4,096-token
  /// cap): server max 12.0 s; earlier max 17.2 s (n=31). 28 s = that max plus about 10 s.
  @visibleForTesting
  static Duration valuationTimeout = const Duration(seconds: 28);

  /// TAQ-342 (Plan T): the one automatic retry runs only with at least this much time left.
  static const Duration minRetryBudget = Duration(seconds: 12);

  /// TAQ-342 (Plan T): the address check before a valuation waits at most this long.
  static const Duration geocodeBudget = Duration(seconds: 2);

  /// Test stand-in for the address check: returns the corrected address, or null.
  @visibleForTesting
  static Future<String?> Function(String address, String countryCode)? geocodeOverride;

  /// The last valuation's timing (tests).
  @visibleForTesting
  static ValuationTiming? lastTiming;

  /// The time the last valuation's first call was given (tests).
  @visibleForTesting
  static Duration? lastFirstCallTimeout;

  static Future<String?> _geocode(String address, String countryCode) async {
    final override = geocodeOverride;
    if (override != null) return override(address, countryCode);
    // TAQ-342 T2: one Nominatim lookup, no Gemini fallback, abandoned after the 2 s budget.
    return LocationGeocodingService().lookupOnce(address, countryCode: countryCode, timeout: geocodeBudget);
  }

  static void _logTiming(ValuationTiming timing, Stopwatch total) {
    timing.totalMs = total.elapsedMilliseconds;
    debugPrint(timing.toLogLine());
  }

  static const Duration _keyReuseWindow = Duration(minutes: 9);
  _PendingValuation? _pending;

  @visibleForTesting
  void resetPendingForTesting() => _pending = null;

  static String _newRunKey() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-';
    final random = Random.secure();
    return List.generate(24, (_) => chars[random.nextInt(chars.length)]).join();
  }

  /// TAQ-334: sends one valuation with a run key. When no usable answer arrives, the key is kept
  /// so asking the same valuation again gets the server's stored answer instead of a second count.
  /// TAQ-342: at most one automatic retry per run (same key, same time budget): after a fast
  /// failure (dead connection), or when the server refunded an unusable answer (invalid_output).
  /// The key is dropped only after a usable answer or when today's allowance is used up.
  Future<http.Response> _sendValuation(
    Map<String, dynamic> request,
    String countryCode,
    ValuationTiming timing,
    Stopwatch sinceTap,
  ) async {
    final fingerprint = jsonEncode(request);
    final now = DateTime.now();
    final pending = _pending;
    final reuse = pending != null && pending.fingerprint == fingerprint && now.difference(pending.startedAt) < _keyReuseWindow;
    final run = reuse ? pending : _PendingValuation(_newRunKey(), fingerprint, now);
    _pending = run;
    final watch = Stopwatch()..start();
    final context = <String, Object>{'country': countryCode == 'AE' ? 'AE' : 'EG'};
    timing.calls = 1;
    // TAQ-342 T2: one budget from the tap, the address check included.
    var first = valuationTimeout - sinceTap.elapsed;
    if (first < const Duration(seconds: 1)) first = const Duration(seconds: 1);
    lastFirstCallTimeout = first;
    var response = await GeminiGateway.generate(
      feature: GeminiFeature.valuation,
      request: request,
      requestId: run.key,
      context: context,
      timeout: first,
    );
    final left = valuationTimeout - sinceTap.elapsed - const Duration(seconds: 1);
    final fastFailure = response.statusCode == 503 && watch.elapsed < const Duration(seconds: 5);
    if ((fastFailure || _isInvalidOutput(response)) && left >= minRetryBudget) {
      await Future<void>.delayed(const Duration(seconds: 1));
      timing.calls = 2;
      response = await GeminiGateway.generate(
        feature: GeminiFeature.valuation,
        request: request,
        requestId: run.key,
        context: context,
        timeout: left,
      );
    }
    if (response.statusCode == 429 && _valuationQuotaRefusal(response.body) != null) _pending = null;
    timing.status = response.statusCode;
    timing.sendMs = watch.elapsedMilliseconds;
    return response;
  }

  /// Performs a smart AI valuation for a real estate unit
  Future<SmartValuationModel> estimateRentalValue({
    required String countryCode, // 'EG' or 'AE'
    required String cityOrArea,
    String? verifiedAddress,
    bool areaPicked = false, // TAQ-342 T2: picked from suggestions: no address lookup
    Stopwatch? sinceTap, // TAQ-342 T2: started at the tap; the budget and totalMs count from it
    required String propertyType, // 'apartment', 'villa', 'chalet', 'studio', 'penthouse'
    required int areaSqm,
    required int bedrooms,
    required int bathrooms,
    required String finishingType, // 'luxury', 'super_lux', 'semi_finished'
    required bool isFurnished,
    required List<String> specialAmenities,
    required String langCode, // 'ar', 'en', 'hi'
  }) async {
    // 1. TAQ-322: the server counts and enforces the daily allowance; the app only stops early
    // when the server has already said today's allowance is used up.
    final quota = ValuationQuota.instance;
    if (quota.knownExhausted) {
      throw QuotaExceededException('Daily valuation quota reached for today.');
    }

    final currency = countryCode == 'AE' ? 'AED' : 'EGP';

    // 2. Address Verification & Autocorrection via Google Maps Geocoding
    String targetAddress = (verifiedAddress != null && verifiedAddress.trim().isNotEmpty)
        ? verifiedAddress.trim()
        : cityOrArea.trim();

    // TAQ-342 (Plan T): the App Check token is warmed (at most 1 s) while the address is checked;
    // an address already picked/verified isn't checked again, and the check waits at most 2 s.
    final timing = ValuationTiming(country: countryCode == 'AE' ? 'AE' : 'EG');
    lastTiming = timing;
    final total = sinceTap ?? (Stopwatch()..start());
    final appCheck = AppCheckService().prefetch().then((value) {
      timing.appCheck = value;
      timing.appCheckMs = total.elapsedMilliseconds;
    });
    final skipGeocode = areaPicked || (verifiedAddress != null && verifiedAddress.trim().isNotEmpty);
    if (!skipGeocode) {
      // Once per tap: the automatic retry reuses this result.
      final geoWatch = Stopwatch()..start();
      try {
        final corrected = await _geocode(targetAddress, countryCode).timeout(geocodeBudget);
        if (corrected != null) targetAddress = corrected;
        timing.geocode = GeocodeOutcome.ok;
      } on TimeoutException {
        timing.geocode = GeocodeOutcome.timeout;
      } catch (_) {
        // Keep targetAddress as input if geocoding service encounters a hiccup
        timing.geocode = GeocodeOutcome.fail;
      }
      timing.geocodeMs = geoWatch.elapsedMilliseconds;
    }
    await appCheck;

    // 3. Build Structured System Prompt with Top 4 Portals Google Grounding for Gemini Flash
    final isAE = countryCode == 'AE';
    final portalNames = isAE
        ? 'Bayut, Property Finder, Dubizzle, Aqarmap'
        : 'Aqarmap (عقار ماب), Property Finder (بروبرتي فايندر), Dubizzle (دوبيزل), Bayut (بيوت)';
    final defaultSources = isAE
        ? ['Bayut', 'Property Finder', 'Dubizzle', 'Aqarmap']
        : ['عقار ماب (Aqarmap)', 'بروبرتي فايندر (Property Finder)', 'دوبيزل (Dubizzle)', 'بيوت (Bayut)'];
    final sampleQuery = isAE
        ? 'apartments for rent in $targetAddress $areaSqm sqm'
        : 'شقق للايجار في $targetAddress $areaSqm متر';

    final prompt = '''
You are a senior PropTech AI Valuation Expert specializing in Egyptian and UAE real estate markets.
Search Google across the top 4 certified real estate portals ($portalNames) for real-world rental listings in $targetAddress ($cityOrArea, $countryCode) matching this property:

Country: $countryCode ($currency)
Area/City: $targetAddress
Property Type: $propertyType
Area in m²: $areaSqm
Bedrooms: $bedrooms
Bathrooms: $bathrooms
Finishing: $finishingType
Furnished: ${isFurnished ? "Fully Furnished" : "Unfurnished"}
Amenities: ${specialAmenities.join(', ')}
Output Language: $langCode

Search the top 4 portals to find actual, active comparable listings with real pricing in $targetAddress.

IMPORTANT: every rent figure you return (estimatedRent, minRent, maxRent, pricePerSqm, rentPrice) MUST be a MONTHLY rent in $currency.
Many portals (especially in the UAE) list YEARLY rent; divide those by 12 before returning them.

You MUST return a valid JSON object ONLY (no markdown code fences, no extra words) with this exact schema:
{
  "rentPeriod": "monthly",
  "currency": "$currency",
  "estimatedRent": <MONTHLY rent in $currency, reasonable for this area and specs based on active market comps>,
  "minRent": <number, 10% lower than estimated>,
  "maxRent": <number, 12% higher than estimated>,
  "pricePerSqm": <number, estimatedRent / $areaSqm>,
  "confidenceScore": <integer 0-100: how closely the comparable listings you actually found match; use a low value when you found few or none>,
  "marketDemand": <"high" | "moderate" | "very_high">,
  "marketAnalysis": <a concise 1-2 sentence market trend summary in $langCode citing real active market dynamics in $targetAddress>,
  "isGrounded": true,
  "verifiedAddress": "$targetAddress",
  "groundingSources": [${defaultSources.map((s) => '"$s"').join(', ')}],
  "searchQueries": ["$sampleQuery"],
  "comparableUnits": [
    {
      "title": <comparable listing title from portal 1 in $langCode>,
      "location": <district or area name of this comparable, written in $langCode>,
      "rentPrice": <real price in $currency>,
      "areaSqm": <similar area>,
      "sourcePortal": "${defaultSources[0]}",
      "isVerified": true,
      "sourceUrl": "https://www.google.com/search?q=${Uri.encodeComponent('$targetAddress ${defaultSources[0]} rent')}"
    },
    {
      "title": <comparable listing title from portal 2 in $langCode>,
      "location": <district or area name of this comparable, written in $langCode>,
      "rentPrice": <real price in $currency>,
      "areaSqm": <similar area>,
      "sourcePortal": "${defaultSources[1]}",
      "isVerified": true,
      "sourceUrl": "https://www.google.com/search?q=${Uri.encodeComponent('$targetAddress ${defaultSources[1]} rent')}"
    },
    {
      "title": <comparable listing title from portal 3 in $langCode>,
      "location": <district or area name of this comparable, written in $langCode>,
      "rentPrice": <real price in $currency>,
      "areaSqm": <similar area>,
      "sourcePortal": "${defaultSources[2]}",
      "isVerified": true,
      "sourceUrl": "https://www.google.com/search?q=${Uri.encodeComponent('$targetAddress ${defaultSources[2]} rent')}"
    },
    {
      "title": <comparable listing title from portal 4 in $langCode>,
      "location": <district or area name of this comparable, written in $langCode>,
      "rentPrice": <real price in $currency>,
      "areaSqm": <similar area>,
      "sourcePortal": "${defaultSources[3]}",
      "isVerified": true,
      "sourceUrl": "https://www.google.com/search?q=${Uri.encodeComponent('$targetAddress ${defaultSources[3]} rent')}"
    }
  ],
  "optimizationTips": [
    <tip 1 to increase rental yield in $langCode>,
    <tip 2 to attract high quality tenants in $langCode>
  ]
}
''';

    Map<String, dynamic>? quotaRefusal;
    try {
      final request = <String, dynamic>{
          'contents': [
            {
              'parts': [
                {'text': prompt}
              ]
            }
          ],
          'tools': [
            {
              'google_search': {}
            }
          ],
          'generationConfig': {
            'temperature': 0.2,
            'maxOutputTokens': 4096,
            'responseMimeType': 'application/json',
          }
      };
      final response = await _sendValuation(request, countryCode, timing, total);
      timing.reason = response.statusCode == 200
          ? ValuationEndReason.notUsable
          : _isInvalidOutput(response)
              ? ValuationEndReason.invalidOutput
              : response.statusCode == 504
                  ? ValuationEndReason.timeout
                  : response.statusCode == 503
                      ? ValuationEndReason.unavailable
                      : response.statusCode == 429
                          ? ValuationEndReason.refused
                          : ValuationEndReason.error;

      if (response.statusCode == 429) quotaRefusal = _valuationQuotaRefusal(response.body);
      final data = response.statusCode == 200 ? jsonDecode(response.body) : null;
      // TAQ-342: parse first; only a usable answer is a counted valuation.
      final usable = data == null ? null : _usableValuation(data, currency);
      if (usable != null) {
        final candidate = data['candidates'][0];
        final groundingMeta = candidate is Map ? candidate['groundingMetadata'] : null;

        List<String> detectedQueries = [];
        if (groundingMeta != null && groundingMeta['webSearchQueries'] is List) {
          detectedQueries = (groundingMeta['webSearchQueries'] as List)
              .map((e) => e.toString())
              .where((q) => q.isNotEmpty)
              .toList();
        }

        {
          final parsed = usable;
          if (detectedQueries.isNotEmpty) {
            parsed['searchQueries'] = detectedQueries;
          } else if (parsed['searchQueries'] == null || (parsed['searchQueries'] as List).isEmpty) {
            parsed['searchQueries'] = [sampleQuery];
          }
          // TAQ-259: grounded only when Google Search grounding actually ran.
          parsed['isGrounded'] = detectedQueries.isNotEmpty;
          parsed['verifiedAddress'] = parsed['verifiedAddress'] ?? targetAddress;
          parsed['groundingSources'] = parsed['groundingSources'] ?? defaultSources;

          final model = SmartValuationModel.fromJson(
              SmartValuationModel.toMonthly(parsed, countryCode: countryCode, areaSqm: areaSqm), currency, countryCode);
          // TAQ-322: the answer carries the server's count after this valuation.
          quota.applyServerQuota(data['quota']);
          _pending = null;
          timing
            ..outcome = ValuationOutcome.ai
            ..reason = ValuationEndReason.ok;
          _logTiming(timing, total);
          return model;
        }
      }
    } catch (e) {
      // If network fails or API is temporarily blocked, gracefully use statistical fallback.
    }

    // TAQ-322: the server refused because today's allowance is used up: say so, no estimate.
    if (quotaRefusal != null) {
      quota.markExhausted(details: quotaRefusal);
      timing.outcome = ValuationOutcome.quota;
      _logTiming(timing, total);
      throw QuotaExceededException('Daily valuation quota reached for today.');
    }

    // 4. Offline indicative estimate (TAQ-259: labelled as such; no invented comps). Only the
    // server counts valuations (a usable AI answer); an offline or failed run is never counted.
    // TAQ-330/342: no usable answer: the shown count is last known and is asked for again at once.
    _noServerAnswer(quota);
    timing.outcome = ValuationOutcome.offline;
    _logTiming(timing, total);
    return _generateStatisticalValuation(
      countryCode: countryCode,
      cityOrArea: cityOrArea,
      verifiedAddress: targetAddress,
      propertyType: propertyType,
      areaSqm: areaSqm,
      bedrooms: bedrooms,
      isFurnished: isFurnished,
      finishingType: finishingType,
      currency: currency,
      langCode: langCode,
    );
  }

  /// The details of a 429 that means "today's valuation allowance is used up" (not a busy AI).
  // TAQ-334: no answer reached the app: the count is last known now, and is asked for again at
  // once so it turns live (with the server's true number) as soon as the connection is back.
  static void _noServerAnswer(ValuationQuota quota) {
    quota.markOffline();
    unawaited(quota.refresh());
  }

  /// TAQ-342: the server refunded the run because Gemini's answer could not be used.
  static bool _isInvalidOutput(http.Response response) {
    if (response.statusCode != 503) return false;
    try {
      final data = jsonDecode(response.body);
      final details = data is Map && data['error'] is Map ? (data['error'] as Map)['details'] : null;
      return details is Map && details['reason'] == 'invalid_output';
    } catch (_) {
      return false;
    }
  }

  /// TAQ-342: the answer's JSON when it is usable: all non-thought text parts joined, a JSON
  /// object, a positive monthly estimatedRent and the country's own currency. Otherwise null.
  Map<String, dynamic>? _usableValuation(Object? data, String currency) {
    if (data is! Map) return null;
    final candidates = data['candidates'];
    if (candidates is! List || candidates.isEmpty || candidates.first is! Map) return null;
    final content = (candidates.first as Map)['content'];
    final parts = content is Map ? content['parts'] : null;
    if (parts is! List) return null;
    final text = parts
        .whereType<Map>()
        .where((part) => part['thought'] != true && part['text'] is String)
        .map((part) => part['text'] as String)
        .join();
    if (text.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(_cleanJsonString(text));
      if (decoded is! Map) return null;
      final parsed = Map<String, dynamic>.from(decoded);
      final rent = parsed['estimatedRent'];
      if (rent is! num || !rent.isFinite || rent <= 0) return null;
      if (parsed['currency'] != currency) return null;
      return parsed;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? _valuationQuotaRefusal(String body) {
    try {
      final data = jsonDecode(body);
      final details = data is Map && data['error'] is Map ? (data['error'] as Map)['details'] : null;
      if (details is Map && details['quota'] == 'valuation') return Map<String, dynamic>.from(details);
    } catch (_) {}
    return null;
  }

  String _cleanJsonString(String raw) {
    String cleaned = raw.trim();
    if (cleaned.startsWith('```json')) {
      cleaned = cleaned.substring(7);
    } else if (cleaned.startsWith('```')) {
      cleaned = cleaned.substring(3);
    }
    if (cleaned.endsWith('```')) {
      cleaned = cleaned.substring(0, cleaned.length - 3);
    }
    return cleaned.trim();
  }

  SmartValuationModel _generateStatisticalValuation({
    required String countryCode,
    required String cityOrArea,
    String? verifiedAddress,
    required String propertyType,
    required int areaSqm,
    required int bedrooms,
    required bool isFurnished,
    required String finishingType,
    required String currency,
    required String langCode,
  }) {
    final rawLoc = (verifiedAddress != null && verifiedAddress.isNotEmpty) ? verifiedAddress : cityOrArea;
    // TAQ-289: an English or Hindi estimate never embeds the Arabic geocoded address.
    final displayLoc = ValuationText.inLanguage(rawLoc, langCode,
        fallback: ValuationText.inLanguage(cityOrArea, langCode, fallback: langCode == 'hi' ? 'इस क्षेत्र' : 'this area'));

    // Base rates per square meter for Egypt & UAE prime zones
    double baseRatePerSqm = countryCode == 'AE' ? 110.0 : 120.0;

    // TAQ-295: match the area on the stored address and the owner's text in every language, so the
    // same input gives the same offline number in AR and EN.
    final lower = '$rawLoc $cityOrArea'.toLowerCase();
    if (lower.contains('zayed') || lower.contains('زايد')) baseRatePerSqm = 140.0;
    if (lower.contains('tagamoa') || lower.contains('تجمع') || lower.contains('cairo')) baseRatePerSqm = 150.0;
    if (lower.contains('coast') || lower.contains('ساحل')) baseRatePerSqm = 220.0;
    if (lower.contains('marina') || lower.contains('مارينا')) baseRatePerSqm = 135.0;
    if (lower.contains('downtown') || lower.contains('khalifa') || lower.contains('خليفة')) baseRatePerSqm = 160.0;
    if (lower.contains('palm') || lower.contains('جميرا')) baseRatePerSqm = 240.0;
    if (lower.contains('gomrok') || lower.contains('جمرك') || lower.contains('alex') || lower.contains('إسكندرية')) baseRatePerSqm = 115.0;

    double multiplier = 1.0;
    if (isFurnished) multiplier += 0.35;
    if (finishingType == 'luxury' || finishingType == 'ultra_lux') multiplier += 0.20;
    if (propertyType == 'villa') multiplier += 0.25;

    final rawEstimate = (areaSqm * baseRatePerSqm * multiplier).roundToDouble();
    final estimatedRent = (rawEstimate / 500).round() * 500.0;
    final minRent = ((estimatedRent * 0.90) / 250).round() * 250.0;
    final maxRent = ((estimatedRent * 1.12) / 250).round() * 250.0;
    final pricePerSqm = (estimatedRent / areaSqm).roundToDouble();

    final isAE = countryCode == 'AE';

    String marketAnalysis;
    List<String> tips;

    if (langCode == 'en') {
      marketAnalysis = 'Rough offline estimate for $displayLoc from a fixed rent-per-sqm table built into the app and the unit\'s specs. It is not market data and not from live listings.';
      tips = [
        'Furnishing with modern hotel-standard furniture can increase monthly rent by 30%.',
        'Offering semi-annual payments attracts long-term verified expat tenants.',
      ];
    } else if (langCode == 'hi') {
      marketAnalysis = '$displayLoc के लिए मोटा ऑफ़लाइन अनुमान: ऐप में बनी प्रति वर्ग मीटर किराये की तय तालिका और यूनिट विवरण से। यह बाज़ार डेटा नहीं है और लाइव लिस्टिंग पर आधारित नहीं है।';
      tips = [
        'होटल-मानक फर्नीचर से मासिक किराया 30% तक बढ़ सकता है।',
        'अर्ध-वार्षिक भुगतान से दीर्घकालिक किरायेदार आकर्षित होते हैं।',
      ];
    } else {
      marketAnalysis = 'تقدير تقريبي دون اتصال لـ $displayLoc من جدول ثابت لسعر المتر مضمَّن في التطبيق ومن مواصفات الوحدة. ليس بيانات سوق ولا من إعلانات فعلية.';
      tips = [
        'تجهيز الوحدة بفرش فندقي حديث يرفع القيمة الإيجارية بنسبة تصل إلى 30%.',
        'توفير نظام الدفع نصف السنوي يجذب المستأجرين الأكثر التزاماً واستقراراً.',
      ];
    }

    final searchQueries = [
      isAE
          ? 'apartments for rent in $displayLoc $areaSqm sqm'
          : 'شقق للايجار في $displayLoc $areaSqm متر',
    ];

    return SmartValuationModel(
      estimatedRent: estimatedRent,
      minRent: minRent,
      maxRent: maxRent,
      pricePerSqm: pricePerSqm,
      // TAQ-259: an offline estimate claims no accuracy, demand level, comps or sources.
      confidenceScore: 0,
      marketDemand: 'moderate',
      marketAnalysis: marketAnalysis,
      comparableUnits: const [],
      optimizationTips: tips,
      currency: currency,
      countryCode: countryCode,
      isGrounded: false,
      isOfflineEstimate: true,
      verifiedAddress: displayLoc,
      groundingSources: const [],
      searchQueries: searchQueries,
    );
  }

}

class _PendingValuation {
  _PendingValuation(this.key, this.fingerprint, this.startedAt);
  final String key;
  final String fingerprint;
  final DateTime startedAt;
}
