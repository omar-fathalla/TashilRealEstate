import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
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

  /// TAQ-334: how long one valuation waits for the server. Dev logs: valuation p95 10.4 s,
  /// max 17.2 s (n=31), so 20 s leaves headroom and the offline fallback comes quickly.
  @visibleForTesting
  static Duration valuationTimeout = const Duration(seconds: 20);

  static const Duration _keyReuseWindow = Duration(minutes: 9);
  _PendingValuation? _pending;

  @visibleForTesting
  void resetPendingForTesting() => _pending = null;

  static String _newRunKey() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-';
    final random = Random.secure();
    return List.generate(24, (_) => chars[random.nextInt(chars.length)]).join();
  }

  /// TAQ-334: sends one valuation with a run key. A fast failure (dead connection) is retried
  /// once with the same key inside the same time budget. When no server answer arrives, the key
  /// is kept so asking the same valuation again (e.g. after reconnecting) gets the stored answer
  /// back from the server instead of a second count.
  Future<http.Response> _sendValuation(Map<String, dynamic> request) async {
    final fingerprint = jsonEncode(request);
    final now = DateTime.now();
    final pending = _pending;
    final reuse = pending != null && pending.fingerprint == fingerprint && now.difference(pending.startedAt) < _keyReuseWindow;
    final run = reuse ? pending : _PendingValuation(_newRunKey(), fingerprint, now);
    _pending = run;
    final watch = Stopwatch()..start();
    var response = await GeminiGateway.generate(
      feature: GeminiFeature.valuation,
      request: request,
      requestId: run.key,
      timeout: valuationTimeout,
    );
    final left = valuationTimeout - watch.elapsed - const Duration(seconds: 1);
    if (response.statusCode == 503 && watch.elapsed < const Duration(seconds: 5) && left > const Duration(seconds: 3)) {
      await Future<void>.delayed(const Duration(seconds: 1));
      response = await GeminiGateway.generate(
        feature: GeminiFeature.valuation,
        request: request,
        requestId: run.key,
        timeout: left,
      );
    }
    if (response.statusCode != 503 && response.statusCode != 504) _pending = null;
    return response;
  }

  /// Performs a smart AI valuation for a real estate unit
  Future<SmartValuationModel> estimateRentalValue({
    required String countryCode, // 'EG' or 'AE'
    required String cityOrArea,
    String? verifiedAddress,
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

    try {
      final verification = await LocationGeocodingService().verifyAndCorrectAddress(
        targetAddress,
        countryCode: countryCode,
      );
      if (verification.isVerified && verification.formattedAddress.isNotEmpty) {
        targetAddress = verification.formattedAddress;
      }
    } catch (_) {
      // Keep targetAddress as input if geocoding service encounters a hiccup
    }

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
    var reachedServer = false;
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
            'maxOutputTokens': 1500,
            'responseMimeType': 'application/json',
          }
      };
      final response = await _sendValuation(request);

      reachedServer = true;
      // TAQ-330: 503/504 mean no server answer (offline or timed out): the count is last known.
      if (response.statusCode == 503 || response.statusCode == 504) _noServerAnswer(quota);
      if (response.statusCode == 429) quotaRefusal = _valuationQuotaRefusal(response.body);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        // TAQ-322: the answer carries the server's count after this valuation.
        quota.applyServerQuota(data is Map ? data['quota'] : null);
        final candidate = data['candidates']?[0];
        final rawText = candidate?['content']?['parts']?[0]?['text'];
        final groundingMeta = candidate?['groundingMetadata'];

        List<String> detectedQueries = [];
        if (groundingMeta != null && groundingMeta['webSearchQueries'] is List) {
          detectedQueries = (groundingMeta['webSearchQueries'] as List)
              .map((e) => e.toString())
              .where((q) => q.isNotEmpty)
              .toList();
        }

        if (rawText != null) {
          final cleanedJson = _cleanJsonString(rawText);
          final Map<String, dynamic> parsed = Map<String, dynamic>.from(jsonDecode(cleanedJson));
          if (detectedQueries.isNotEmpty) {
            parsed['searchQueries'] = detectedQueries;
          } else if (parsed['searchQueries'] == null || (parsed['searchQueries'] as List).isEmpty) {
            parsed['searchQueries'] = [sampleQuery];
          }
          // TAQ-259: grounded only when Google Search grounding actually ran.
          parsed['isGrounded'] = detectedQueries.isNotEmpty;
          parsed['verifiedAddress'] = parsed['verifiedAddress'] ?? targetAddress;
          parsed['groundingSources'] = parsed['groundingSources'] ?? defaultSources;

          return SmartValuationModel.fromJson(
              SmartValuationModel.toMonthly(parsed, countryCode: countryCode, areaSqm: areaSqm), currency, countryCode);
        }
      }
    } catch (e) {
      // If network fails or API is temporarily blocked, gracefully use statistical fallback
      // TAQ-330: no answer from the server: the shown count becomes the last known one.
      if (!reachedServer) _noServerAnswer(quota);
    }

    // TAQ-322: the server refused because today's allowance is used up: say so, no estimate.
    if (quotaRefusal != null) {
      quota.markExhausted(details: quotaRefusal);
      throw QuotaExceededException('Daily valuation quota reached for today.');
    }

    // 4. Offline indicative estimate (TAQ-259: labelled as such; no invented comps). Only the
    // server counts valuations (a 200 from the AI); an offline or failed run is never counted.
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
