import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../../../core/services/gemini_gateway.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../public_marketplace/models/property_item.dart';
import '../models/voice_broker_message.dart';

enum VoiceBrokerState {
  idle,
  listening,
  thinking,
  speaking,
}

enum VoiceBrokerDialect {
  egyptianArabic,
  emiratiArabic,
  english,
  hindi,
}

class GeminiLiveVoiceBrokerService {
  static final GeminiLiveVoiceBrokerService _instance = GeminiLiveVoiceBrokerService._internal();
  factory GeminiLiveVoiceBrokerService() => _instance;
  GeminiLiveVoiceBrokerService._internal();

  /// State notifier for the UI (Orb, Visualizer, Button)
  final ValueNotifier<VoiceBrokerState> stateNotifier = ValueNotifier<VoiceBrokerState>(VoiceBrokerState.idle);

  /// Live audio frequency levels for waveform visualizer (0.0 to 1.0)
  final ValueNotifier<List<double>> audioWaveformNotifier = ValueNotifier<List<double>>(List.filled(24, 0.1));

  Timer? _waveformTimer;
  Timer? _speechSimulationTimer;

  void _startWaveformAnimation({required bool isSpeaking}) {
    _waveformTimer?.cancel();
    final random = Random();
    _waveformTimer = Timer.periodic(const Duration(milliseconds: 75), (timer) {
      final baseAmp = isSpeaking ? 0.75 : 0.45;
      final newBars = List<double>.generate(24, (index) {
        final variance = (sin(timer.tick * 0.3 + index * 0.4).abs() * 0.5) + (random.nextDouble() * 0.4);
        return (variance * baseAmp).clamp(0.08, 1.0);
      });
      audioWaveformNotifier.value = newBars;
    });
  }

  void _stopWaveformAnimation() {
    _waveformTimer?.cancel();
    _waveformTimer = null;
    audioWaveformNotifier.value = List.filled(24, 0.08);
  }

  /// Start simulated voice speech synthesis with realistic duration
  Future<void> speakResponseText(String text, {required VoidCallback onComplete}) async {
    stateNotifier.value = VoiceBrokerState.speaking;
    _startWaveformAnimation(isSpeaking: true);

    // Calculate realistic speaking duration based on text length (avg 180 words per minute)
    final wordCount = text.split(' ').length;
    final estimatedSeconds = (wordCount / 3.0).clamp(2.5, 9.0);

    _speechSimulationTimer?.cancel();
    _speechSimulationTimer = Timer(Duration(milliseconds: (estimatedSeconds * 1000).toInt()), () {
      _stopWaveformAnimation();
      stateNotifier.value = VoiceBrokerState.idle;
      onComplete();
    });
  }

  void stopSpeaking() {
    _speechSimulationTimer?.cancel();
    _stopWaveformAnimation();
    stateNotifier.value = VoiceBrokerState.idle;
  }

  /// TAQ-329: the opening line of the (simulated) voice broker. Built only from data already on
  /// the listing (title, price, area), in the dialect's language; no AI call and no quota use.
  VoiceBrokerMessage greeting({required PropertyItem property, required VoiceBrokerDialect dialect}) {
    final facts = listingFacts(property, dialect);
    final title = facts.title;
    final area = facts.area;
    final price = facts.price;
    final currency = facts.currency;
    final String text;
    switch (dialect) {
      case VoiceBrokerDialect.egyptianArabic:
        text = 'أهلاً بيك! معاك الوسيط الصوتي${title.isEmpty ? '' : ' لإعلان «$title»'}. المساحة $area م² والسعر $price $currency شهرياً. تحب تعرف إيه؟';
      case VoiceBrokerDialect.emiratiArabic:
        text = 'مرحبابك! معك الوسيط الصوتي${title.isEmpty ? '' : ' لإعلان «$title»'}. المساحة $area م² والسعر $price $currency شهرياً. شو تبا تعرف؟';
      case VoiceBrokerDialect.english:
        text = 'Hello! This is the voice broker${title.isEmpty ? '' : ' for "$title"'}: $area m², listed at $price $currency per month. What would you like to know?';
      case VoiceBrokerDialect.hindi:
        text = 'नमस्ते! यह वॉयस ब्रोकर है${title.isEmpty ? '' : ' "$title" के लिए'}: $area वर्ग मीटर, कीमत $price $currency प्रति माह। आप क्या जानना चाहेंगे?';
    }
    final now = DateTime.now();
    return VoiceBrokerMessage(
      id: 'msg_greeting_${now.millisecondsSinceEpoch}',
      sender: MessageSender.broker,
      text: text,
      timestamp: now,
    );
  }

  /// Send user message (voice transcription or text) to Gemini with full property context and function calling.
  ///
  /// TAQ-329: what the user types or says after the greeting may still call the AI, as feature
  /// `voiceBroker` on the gateway's shared per-caller allowance (signed in 20/min, 200/day; visitor
  /// IP 10/min, 60/day). It never uses the valuation allowance (15 / 3 a day). When the gateway
  /// refuses or is unreachable, the local scripted reply below is used.
  Future<VoiceBrokerMessage> processUserSpeech({
    required String userSpeechText,
    required PropertyItem property,
    required VoiceBrokerDialect dialect,
    required List<VoiceBrokerMessage> conversationHistory,
    String? clientName,
    String? clientPhone,
  }) async {
    stateNotifier.value = VoiceBrokerState.thinking;
    _startWaveformAnimation(isSpeaking: false);

    try {
      // 2. Build Gemini Multimodal System Prompt & Tools
      final systemPrompt = _buildSystemPrompt(property, dialect);
      final toolsPayload = _buildFunctionTools();

      final contentsPayload = <Map<String, dynamic>>[];

      // Conversation turns
      for (final msg in conversationHistory.take(6)) {
        contentsPayload.add({
          'role': msg.sender == MessageSender.user ? 'user' : 'model',
          'parts': [{'text': msg.text}],
        });
      }

      // Current User Speech
      contentsPayload.add({
        'role': 'user',
        'parts': [{'text': userSpeechText}],
      });

      final response = await GeminiGateway.generate(
        feature: GeminiFeature.voiceBroker,
        request: {
          'system_instruction': {
            'parts': [{'text': systemPrompt}]
          },
          'contents': contentsPayload,
          'tools': toolsPayload,
          'generationConfig': {
            'temperature': 0.6,
            'maxOutputTokens': 800,
          },
        },
      ).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final candidate = data['candidates']?[0];
        final content = candidate?['content'];
        final parts = content?['parts'] as List<dynamic>? ?? [];

        // Check if Gemini invoked a Function Call (tool_use)
        for (final part in parts) {
          if (part.containsKey('functionCall')) {
            final funcCall = part['functionCall'];
            final funcName = funcCall['name'] as String;
            final funcArgs = funcCall['args'] as Map<String, dynamic>? ?? {};

            return await _executeFunctionCall(
              functionName: funcName,
              args: funcArgs,
              property: property,
              dialect: dialect,
              clientName: clientName,
              clientPhone: clientPhone,
            );
          }
        }

        // Standard Text Response
        final replyText = parts.map((p) => p['text'] ?? '').join(' ').trim();
        if (replyText.isNotEmpty) {
          return VoiceBrokerMessage(
            id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
            sender: MessageSender.broker,
            text: replyText,
            timestamp: DateTime.now(),
          );
        }
      }
    } catch (e) {
      debugPrint('⚠️ [GeminiLiveVoiceBroker] API error: $e, using deterministic intelligent fallback');
    }

    // Fallback to intelligent local rules & function execution
    return _generateDeterministicResponse(
      userSpeechText: userSpeechText,
      property: property,
      dialect: dialect,
      clientName: clientName,
      clientPhone: clientPhone,
    );
  }

  /// Execute function calling tools.
  ///
  /// TAQ-333: whatever the AI asks for, the reply states only what the listing holds. A viewing
  /// is not booked with made-up names, phones or times; facilities and payment terms are not
  /// invented. Without the data the reply points to the owner or agent, or to a viewing request.
  Future<VoiceBrokerMessage> _executeFunctionCall({
    required String functionName,
    required Map<String, dynamic> args,
    required PropertyItem property,
    required VoiceBrokerDialect dialect,
    String? clientName,
    String? clientPhone,
  }) async {
    final String text;
    switch (functionName) {
      case 'book_viewing_appointment':
        text = viewingReply(property, dialect);
      case 'inquire_nearby_facilities':
        text = facilitiesReply(property, dialect);
      case 'calculate_affordability':
        text = paymentReply(property, dialect);
      default:
        text = neutralReply(property, dialect);
    }
    return _brokerMessage(text);
  }

  VoiceBrokerMessage _brokerMessage(String text) {
    final now = DateTime.now();
    return VoiceBrokerMessage(
      id: 'msg_${now.millisecondsSinceEpoch}',
      sender: MessageSender.broker,
      text: text,
      timestamp: now,
    );
  }

  /// System prompt generator tailored by country and dialect
  String _buildSystemPrompt(PropertyItem property, VoiceBrokerDialect dialect) {
    final currency = property.currencyCode == 'AED' ? 'درهم إماراتي (AED)' : 'جنيه مصري (EGP)';
    final location = property.getLocation('ar');
    final title = property.getTitle('ar');
    final price = property.pricePerMonth.toInt();

    String dialectTone = '';
    switch (dialect) {
      case VoiceBrokerDialect.egyptianArabic:
        dialectTone = '''
أنت وسيط عقاري ذكي وخبير في السوق المصري يعمل في منصة "تسهيل العقارية".
تحدث باللهجة المصرية الودودة والمهنية (زي: أهلاً بيك يا فندم، شقة تحفة في موقع متميز، نظام السداد، تأمين شهرين، قريبة جداً من المواصلات).
خلي إجاباتك موجزة وسريعة في جملتين أو ثلاثة لتناسب المحادثة الصوتية الفورية.
''';
        break;
      case VoiceBrokerDialect.emiratiArabic:
        dialectTone = '''
أنت وسيط عقاري ذكي ومستشار استثماري في السوق الإماراتي يعمل في منصة "تسهيل العقارية".
تحدث باللهجة الإماراتية والخليجية الراقية واللبقة (زي: مرحبابك الغالي، وحدة فاخرة بإطلالة مميزة، نظام 4 شيكات، قريبة من محطة المترو، يسعدني أرتبلك موعد معاينة).
خلي إجاباتك موجزة ومباشرة للمحادثة الصوتية.
''';
        break;
      case VoiceBrokerDialect.english:
        dialectTone = '''
You are an expert AI Real Estate Broker for "Tashil Real Estate".
Speak in a warm, professional, concise conversational tone. Keep replies under 3 sentences for instant voice feedback.
''';
        break;
      case VoiceBrokerDialect.hindi:
        dialectTone = '''
आप ताशिल रियल एस्टेट के एक विशेषज्ञ एआई रियल एस्टेट ब्रोकर हैं।
संक्षिप्त और विनम्र व्यावसायिक शैली में उत्तर दें। तत्काल वॉयस वार्तालाप के लिए 2-3 वाक्यों में उत्तर रखें।
''';
        break;
    }

    return '''
$dialectTone

معلومات العقار النشط الحالي الذي يسأل عنه العميل:
- عنوان العقار: $title
- الموقع والحي: $location
- كود الدولة: ${property.countryCode}
- القيمة الشهرية: $price $currency
- المساحة: ${property.areaSqM.toInt()} متر مربع
- عدد غرف النوم: ${property.bedrooms} | الحمامات: ${property.bathrooms}
- نوع العقار: ${property.propertyTypeCode}
- المرافق: مسبح، جيم، باركينج، حراسة، مكيفات، تشطيب الترا سوبر لوكس.

إذا طلب العميل حجز موعد معاينة (زي: "احجزلي معاينة"، "عاوز أشوف الشقة بكرة")، قم فوراً باستدعاء أداة `book_viewing_appointment`.
إذا سأل عن التقسيط أو الدفعة الأولى، استدعِ `calculate_affordability`.
إذا سأل عن المترو أو المدارس أو الخدمات القريبة، استدعِ `inquire_nearby_facilities`.
''';
  }

  /// Function Calling Schema for Gemini Tools
  List<Map<String, dynamic>> _buildFunctionTools() {
    return [
      {
        'function_declarations': [
          {
            'name': 'book_viewing_appointment',
            'description': 'Schedule an in-person or virtual property viewing appointment with the broker CRM.',
            'parameters': {
              'type': 'object',
              'properties': {
                'client_name': {'type': 'string', 'description': 'Name of the client'},
                'client_phone': {'type': 'string', 'description': 'Phone number or WhatsApp for confirmation'},
                'preferred_date': {'type': 'string', 'description': 'Preferred day/date (e.g. tomorrow, Saturday)'},
                'preferred_time': {'type': 'string', 'description': 'Preferred time (e.g. 5:00 PM, morning)'},
                'notes': {'type': 'string', 'description': 'Any specific client request or inspection focus'},
              },
              'required': ['client_name'],
            },
          },
          {
            'name': 'calculate_affordability',
            'description': 'Calculate down payment, installment plans, and monthly rental/mortgage affordability.',
            'parameters': {
              'type': 'object',
              'properties': {
                'down_payment': {'type': 'number', 'description': 'Down payment amount available'},
                'installment_years': {'type': 'integer', 'description': 'Installment duration in years'},
                'monthly_income': {'type': 'number', 'description': 'Client monthly income for debt ratio check'},
              },
            },
          },
          {
            'name': 'inquire_nearby_facilities',
            'description': 'Inquire distances and travel times to nearby Metro stations, schools, malls, and healthcare.',
            'parameters': {
              'type': 'object',
              'properties': {
                'facility_type': {'type': 'string', 'description': 'metro, schools, mall, hospital, or all'},
              },
            },
          },
        ]
      }
    ];
  }

  /// Intelligent deterministic fallback for offline or quick interaction
  VoiceBrokerMessage _generateDeterministicResponse({
    required String userSpeechText,
    required PropertyItem property,
    required VoiceBrokerDialect dialect,
    String? clientName,
    String? clientPhone,
  }) {
    final lower = userSpeechText.toLowerCase();
    final now = DateTime.now();

    // TAQ-333: the scripted replies state only listing data; otherwise they point to the owner or
    // agent, or to a viewing request. No made-up bookings, distances or payment terms.
    // 1. Viewing intent
    if (lower.contains('معاين') ||
        lower.contains('احجز') ||
        lower.contains('اشوف') ||
        lower.contains('حجز') ||
        lower.contains('book') ||
        lower.contains('viewing') ||
        lower.contains('visit') ||
        lower.contains('विजिट') ||
        lower.contains('बुक')) {
      return _brokerMessage(viewingReply(property, dialect));
    }

    // 2. Metro / Transportation / Facilities intent
    if (lower.contains('مترو') ||
        lower.contains('مواصل') ||
        lower.contains('مدارس') ||
        lower.contains('مستشف') ||
        lower.contains('مول') ||
        lower.contains('قريب') ||
        lower.contains('metro') ||
        lower.contains('school') ||
        lower.contains('distance') ||
        lower.contains('मेट्रो') ||
        lower.contains('स्कूल')) {
      return _brokerMessage(facilitiesReply(property, dialect));
    }

    // 3. Payment / Cheques / Price intent
    if (lower.contains('دفع') ||
        lower.contains('تقسيط') ||
        lower.contains('شيك') ||
        lower.contains('سعر') ||
        lower.contains('إيجار') ||
        lower.contains('pay') ||
        lower.contains('price') ||
        lower.contains('rent') ||
        lower.contains('भुगतान') ||
        lower.contains('किराया')) {
      return _brokerMessage(paymentReply(property, dialect));
    }

    // 4. Default welcoming overview
    final generalReply = _getGeneralWelcomeSpeech(dialect, property);

    return VoiceBrokerMessage(
      id: 'msg_${now.millisecondsSinceEpoch}',
      sender: MessageSender.broker,
      text: generalReply,
      timestamp: now,
    );
  }

  static String _lang(VoiceBrokerDialect dialect) => switch (dialect) {
        VoiceBrokerDialect.english => 'en',
        VoiceBrokerDialect.hindi => 'hi',
        _ => 'ar',
      };

  /// Who to ask: the listing's agency name when it has one, else "the owner or agent".
  static String _contact(PropertyItem property, VoiceBrokerDialect dialect) {
    final lang = _lang(dialect);
    final agency = (property.agencyNames[lang] ?? property.agencyNames['en'] ?? property.agencyNames['ar'] ?? '').trim();
    switch (lang) {
      case 'en':
        return agency.isEmpty ? 'the owner or agent' : '"$agency"';
      case 'hi':
        return agency.isEmpty ? 'मालिक या एजेंट' : '"$agency"';
      default:
        return agency.isEmpty ? 'المالك أو الوكيل' : '«$agency»';
    }
  }

  /// TAQ-333: scripted answer to a viewing request. Nothing is booked from here.
  static String viewingReply(PropertyItem property, VoiceBrokerDialect dialect) {
    final t = listingFacts(property, dialect).title;
    final c = _contact(property, dialect);
    switch (dialect) {
      case VoiceBrokerDialect.egyptianArabic:
        return 'لحجز معاينة${t.isEmpty ? '' : ' لإعلان «$t»'}، اطلب معاينة من صفحة الإعلان أو تواصل مع $c لتحديد الميعاد.';
      case VoiceBrokerDialect.emiratiArabic:
        return 'لحجز معاينة${t.isEmpty ? '' : ' لإعلان «$t»'}، اطلب معاينة من صفحة الإعلان أو تواصل مع $c لتحديد الموعد.';
      case VoiceBrokerDialect.english:
        return 'To view${t.isEmpty ? ' this listing' : ' "$t"'}, request a viewing on the listing page or contact $c to agree a time.';
      case VoiceBrokerDialect.hindi:
        return '${t.isEmpty ? 'इस लिस्टिंग' : '"$t"'} को देखने के लिए लिस्टिंग पेज पर विजिट का अनुरोध करें या समय तय करने के लिए $c से संपर्क करें।';
    }
  }

  /// TAQ-333: scripted answer about the area: the listing's own location and features only.
  static String facilitiesReply(PropertyItem property, VoiceBrokerDialect dialect) {
    final lang = _lang(dialect);
    final location = property.getLocation(lang).trim();
    final features = (property.amenitiesMap[lang] ?? const <String>[]).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final c = _contact(property, dialect);
    final parts = <String>[];
    switch (dialect) {
      case VoiceBrokerDialect.egyptianArabic:
      case VoiceBrokerDialect.emiratiArabic:
        if (location.isNotEmpty) parts.add('الموقع حسب الإعلان: $location.');
        if (features.isNotEmpty) parts.add('المزايا المذكورة: ${features.join('، ')}.');
        parts.add(dialect == VoiceBrokerDialect.egyptianArabic
            ? 'المسافات للمترو أو المدارس أو المولات مش موجودة في الإعلان؛ اسأل $c أو احجز معاينة.'
            : 'المسافات للمترو أو المدارس أو المولات غير موجودة في الإعلان؛ تواصل مع $c أو احجز معاينة.');
      case VoiceBrokerDialect.english:
        if (location.isNotEmpty) parts.add('Location on the listing: $location.');
        if (features.isNotEmpty) parts.add('Listed features: ${features.join(', ')}.');
        parts.add('Distances to the metro, schools or malls are not in the listing; please ask $c or book a viewing.');
      case VoiceBrokerDialect.hindi:
        if (location.isNotEmpty) parts.add('लिस्टिंग में स्थान: $location।');
        if (features.isNotEmpty) parts.add('सूचीबद्ध सुविधाएँ: ${features.join(', ')}।');
        parts.add('मेट्रो, स्कूल या मॉल की दूरी लिस्टिंग में नहीं है; कृपया $c से पूछें या विजिट बुक करें।');
    }
    return parts.join(' ');
  }

  /// TAQ-333: scripted answer about price and payment: the listed price only; the listing holds
  /// no payment terms, so those are left to the owner or agent.
  static String paymentReply(PropertyItem property, VoiceBrokerDialect dialect) {
    final f = listingFacts(property, dialect);
    final c = _contact(property, dialect);
    switch (dialect) {
      case VoiceBrokerDialect.egyptianArabic:
        return 'السعر حسب الإعلان ${f.price} ${f.currency} شهرياً. طريقة الدفع (شيكات أو تأمين أو تقسيط) مش موجودة في الإعلان؛ اسأل $c.';
      case VoiceBrokerDialect.emiratiArabic:
        return 'السعر حسب الإعلان ${f.price} ${f.currency} شهرياً. طريقة الدفع (شيكات أو تأمين أو أقساط) غير موجودة في الإعلان؛ تواصل مع $c.';
      case VoiceBrokerDialect.english:
        return 'The listed price is ${f.price} ${f.currency} per month. Payment terms (cheques, deposit or instalments) are not in the listing; please ask $c.';
      case VoiceBrokerDialect.hindi:
        return 'लिस्टिंग में कीमत ${f.price} ${f.currency} प्रति माह है। भुगतान की शर्तें (चेक, जमा या किश्तें) लिस्टिंग में नहीं हैं; कृपया $c से पूछें।';
    }
  }

  /// TAQ-333: anything else the scripted broker can't answer from the listing.
  static String neutralReply(PropertyItem property, VoiceBrokerDialect dialect) {
    final c = _contact(property, dialect);
    switch (dialect) {
      case VoiceBrokerDialect.egyptianArabic:
        return 'أقدر أقولك اللي مكتوب في الإعلان بس؛ لأي تفاصيل تانية تواصل مع $c أو احجز معاينة.';
      case VoiceBrokerDialect.emiratiArabic:
        return 'أقدر أخبرك باللي مكتوب في الإعلان بس؛ لأي تفاصيل ثانية تواصل مع $c أو احجز معاينة.';
      case VoiceBrokerDialect.english:
        return 'I can only share what the listing states; for anything else please contact $c or book a viewing.';
      case VoiceBrokerDialect.hindi:
        return 'मैं केवल वही बता सकता हूँ जो लिस्टिंग में लिखा है; बाकी जानकारी के लिए कृपया $c से संपर्क करें या विजिट बुक करें।';
    }
  }

  /// TAQ-332: the scripted reply when the AI is not used (refused, offline or no answer) and the
  /// question is not about a viewing, the area or payment. It repeats only what the listing
  /// states (title, area, price), in the dialect's language; nothing invented.
  String _getGeneralWelcomeSpeech(VoiceBrokerDialect dialect, PropertyItem property) {
    final facts = listingFacts(property, dialect);
    final t = facts.title;
    switch (dialect) {
      case VoiceBrokerDialect.egyptianArabic:
        return 'حسب الإعلان${t.isEmpty ? '' : ' «$t»'}: المساحة ${facts.area} م² والسعر ${facts.price} ${facts.currency} شهرياً. تحب تسأل عن حاجة تانية؟';
      case VoiceBrokerDialect.emiratiArabic:
        return 'حسب الإعلان${t.isEmpty ? '' : ' «$t»'}: المساحة ${facts.area} م² والسعر ${facts.price} ${facts.currency} شهرياً. تبا تسأل عن شي ثاني؟';
      case VoiceBrokerDialect.english:
        return 'According to the listing${t.isEmpty ? '' : ' "$t"'}: ${facts.area} m², listed at ${facts.price} ${facts.currency} per month. Anything else you would like to ask?';
      case VoiceBrokerDialect.hindi:
        return 'लिस्टिंग के अनुसार${t.isEmpty ? '' : ' "$t"'}: ${facts.area} वर्ग मीटर, कीमत ${facts.price} ${facts.currency} प्रति माह। आप और क्या पूछना चाहेंगे?';
    }
  }

  /// The listing data the scripted lines may use (title, area, price with its currency).
  static ({String title, int area, String price, String currency}) listingFacts(
      PropertyItem property, VoiceBrokerDialect dialect) {
    final lang = switch (dialect) {
      VoiceBrokerDialect.english => 'en',
      VoiceBrokerDialect.hindi => 'hi',
      _ => 'ar',
    };
    final isAed = property.currencyCode == 'AED';
    return (
      title: property.getTitle(lang).trim(),
      area: property.areaSqM.toInt(),
      price: CurrencyFormatter.formatAmount(property.pricePerMonth, langCode: lang),
      currency: lang == 'ar' ? (isAed ? 'درهم' : 'جنيه') : property.currencyCode,
    );
  }
}
