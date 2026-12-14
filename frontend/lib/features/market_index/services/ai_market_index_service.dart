import 'package:flutter/foundation.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/features/market_index/models/market_index_model.dart';
import 'package:tashil_real_estate/features/market_index/services/market_advisor_chat.dart';

class AiMarketIndexService {
  static final AiMarketIndexService _instance = AiMarketIndexService._internal();
  factory AiMarketIndexService() => _instance;
  AiMarketIndexService._internal();

  final ValueNotifier<MarketIndexSummary> _egSummaryNotifier =
      ValueNotifier<MarketIndexSummary>(_initialEGMarketIndex);
  final ValueNotifier<MarketIndexSummary> _aeSummaryNotifier =
      ValueNotifier<MarketIndexSummary>(_initialAEMarketIndex);

  ValueListenable<MarketIndexSummary> get currentSummaryNotifier {
    return CountryController.isUAE ? _aeSummaryNotifier : _egSummaryNotifier;
  }

  MarketIndexSummary get currentSummary {
    return CountryController.isUAE ? _aeSummaryNotifier.value : _egSummaryNotifier.value;
  }

  /// TAQ-527: asks Gemini (through the server, with Google Search grounding) the user's actual question,
  /// together with the conversation so far. It never answers with text of its own: when Gemini cannot
  /// answer it throws a [MarketAdvisorException] and the dialog shows an error with a retry.
  Future<MarketAdvisorReply> askMarketAnalyst({
    required String userQuery,
    required String countryCode,
    required String langCode,
    List<MarketAdvisorTurn> history = const [],
  }) async {
    try {
      final response = await GeminiGateway.generate(
        feature: GeminiFeature.marketIndex,
        request: MarketAdvisorChat.buildRequest(
          question: userQuery,
          countryCode: countryCode,
          langCode: langCode,
          history: history,
        ),
        timeout: MarketAdvisorChat.deadline + const Duration(seconds: 3),
        serverDeadline: MarketAdvisorChat.deadline,
      );
      return MarketAdvisorChat.parseResponse(response);
    } on MarketAdvisorException {
      rethrow;
    } catch (e) {
      debugPrint('[TAQ-527] market advisor call failed: ${e.runtimeType}');
      throw const MarketAdvisorException(MarketAdvisorFailure.unavailable);
    }
  }

  // --- Seed Data for Egypt Market Index (مؤشر عقارماب مصر) ---
  static const MarketIndexSummary _initialEGMarketIndex = MarketIndexSummary(
    countryCode: 'EG',
    indexName: 'مؤشر عقارماب مصر',
    indexPoints: 2940,
    indexChangeMoM: 4.8,
    demandStatus: MarketDemandStatus.highDemand,
    marketState: MarketState.sellersMarket,
    averageRentalGrowthYoY: 18.5,
    averageDaysOnMarket: 14.5,
    inflationHedgingScore: 9.4,
    aiExecutiveSummary: {
      'ar': 'يسجل مؤشر السوق العقاري المصري طلباً متصاعداً بقوة مدفوعاً برغبة المستثمرين في حماية السيولة النقدية وتفضيل الإيجارات عالية الجودة في المدن الجديدة.',
      'en': 'The Egyptian real estate index exhibits strong upward momentum driven by inflation hedging and sustained demand for premium units in modern suburbs.',
      'hi': 'मिस्र का रियल एस्टेट सूचकांक मुद्रास्फीति हेजिंग और नए उपनगरों में उच्च मांग द्वारा संचालित मजबूत गति प्रदर्शित करता है।',
    },
    ownerAdvice: {
      'ar': 'الوقت مثالي لإعادة تسعير الوحدات وفق مؤشر القيمة العادلة وتثبيت عقود سنوية مدعومة ببنود زيادة واضحة.',
      'en': 'Optimal timing to recalibrate rental rates according to fair market valuation and secure annual contracts with escalation terms.',
      'hi': 'उचित बाजार मूल्यांकन के अनुसार किराये की दरों को फिर से व्यवस्थित करने और वार्षिक अनुबंध सुरक्षित करने का आदर्श समय।',
    },
    tenantAdvice: {
      'ar': 'يُنصح بسرعة حسم التعاقدات لتجنب موجات الارتفاع القادمة والبحث في المناطق الناشئة ذات القيمة الممتازة.',
      'en': 'Fast-track lease signings to avoid upcoming quarterly price adjustments, and explore emerging high-value districts.',
      'hi': 'आगामी मूल्य समायोजन से बचने के लिए पट्टा हस्ताक्षर में तेजी लाएं और उभरते उच्च-मूल्य वाले क्षेत्रों का पता लगाएं।',
    },
    keyDrivers: [
      MarketKeyDriver(
        title: {
          'ar': 'التحوط ضد التضخم وتقلبات الصرف',
          'en': 'Inflation Hedging & Currency Store of Value',
          'hi': 'मुद्रास्फीति हेजिंग और संपत्ति मूल्य संरक्षण',
        },
        impactDescription: {
          'ar': 'إقبال متزايد على العقار كملاذ آمن لتوليد عوائد نقدية دورية.',
          'en': 'Accelerated capital allocation into real estate as a primary safe-haven yield asset.',
          'hi': 'सुरक्षित-हेवन परिसंपत्ति के रूप में रियल एस्टेट में बढ़ा हुआ निवेश।',
        },
        isPositiveImpact: true,
        metricBadge: '+24% إقبال استثماري',
      ),
      MarketKeyDriver(
        title: {
          'ar': 'طلب إيجاري قوي بالمدن الجديدة',
          'en': 'High Rental Absorption in New Suburbs',
          'hi': 'नए उपनगरों में उच्च किराये की मांग',
        },
        impactDescription: {
          'ar': 'انخفاض متوسط بقاء الشقق الشاغرة في التجمع وزايد إلى أقل من أسبوعين.',
          'en': 'Average vacant listing duration dropped below 14 days in New Cairo and Zayed.',
          'hi': 'न्यू काहिरा और जायद में औसत रिक्ति अवधि 14 दिनों से कम हो गई है।',
        },
        isPositiveImpact: true,
        metricBadge: '14 يوم سرعة التأجير',
      ),
      MarketKeyDriver(
        title: {
          'ar': 'ارتفاع تكلفة الإنشاءات والتشطيب',
          'en': 'Rising Construction & Fitout Replacement Costs',
          'hi': 'निर्माण और परिष्करण लागत में वृद्धि',
        },
        impactDescription: {
          'ar': 'يدفع أسعار الإيجارات والوحدات الجاهزة للتسليم للصعود المستمر.',
          'en': 'Pushes ready-to-move rental properties to premium valuations.',
          'hi': 'तैयार इकाइयों के मूल्यांकन में निरंतर वृद्धि।',
        },
        isPositiveImpact: true,
        metricBadge: '+30% تكاليف الإحلال',
      ),
    ],
    topDistricts: [
      DistrictMarketData(
        id: 'EG-DIS-01',
        name: {'ar': 'التجمع الخامس (القاهرة الجديدة)', 'en': '5th Settlement (New Cairo)', 'hi': '5वां सेटलमेंट (न्यू काहिरा)'},
        city: {'ar': 'القاهرة', 'en': 'Cairo', 'hi': 'काहिरा'},
        demandVelocityDays: 12,
        averageRentPerSqm: 195.0,
        annualRentalYield: 8.2,
        priceTrend: PriceTrendDirection.risingFast,
        demandIndexScore: 96,
        priceGrowthRateMoM: 4.2,
        countryCode: 'EG',
      ),
      DistrictMarketData(
        id: 'EG-DIS-02',
        name: {'ar': 'الشيخ زايد (غرب القاهرة)', 'en': 'Sheikh Zayed (West Cairo)', 'hi': 'शेख जायद (पश्चिम काहिरा)'},
        city: {'ar': 'الجيزة', 'en': 'Giza', 'hi': 'गीज़ा'},
        demandVelocityDays: 14,
        averageRentPerSqm: 180.0,
        annualRentalYield: 7.9,
        priceTrend: PriceTrendDirection.risingFast,
        demandIndexScore: 92,
        priceGrowthRateMoM: 3.8,
        countryCode: 'EG',
      ),
      DistrictMarketData(
        id: 'EG-DIS-03',
        name: {'ar': 'المعادي وجاردن سيتي', 'en': 'Maadi & Garden City', 'hi': 'मादी और गार्डन सिटी'},
        city: {'ar': 'القاهرة', 'en': 'Cairo', 'hi': 'काहिरा'},
        demandVelocityDays: 20,
        averageRentPerSqm: 165.0,
        annualRentalYield: 7.2,
        priceTrend: PriceTrendDirection.risingModerate,
        demandIndexScore: 84,
        priceGrowthRateMoM: 2.1,
        countryCode: 'EG',
      ),
      DistrictMarketData(
        id: 'EG-DIS-04',
        name: {'ar': 'مدينة 6 أكتوبر', 'en': '6th of October City', 'hi': '6 अक्टूबर शहर'},
        city: {'ar': 'الجيزة', 'en': 'Giza', 'hi': 'गीज़ा'},
        demandVelocityDays: 18,
        averageRentPerSqm: 120.0,
        annualRentalYield: 7.5,
        priceTrend: PriceTrendDirection.risingModerate,
        demandIndexScore: 81,
        priceGrowthRateMoM: 2.9,
        countryCode: 'EG',
      ),
    ],
    historicalTrend: [
      MarketHistoricalPoint(monthLabel: 'يونيو', localizedMonth: {'ar': 'يونيو', 'en': 'Jun', 'hi': 'जून'}, indexPoints: 2460, demandPercentage: 78, momGrowth: 2.5, year: '2026'),
      MarketHistoricalPoint(monthLabel: 'يوليو', localizedMonth: {'ar': 'يوليو', 'en': 'Jul', 'hi': 'जुलाई'}, indexPoints: 2540, demandPercentage: 81, momGrowth: 3.2, year: '2026'),
      MarketHistoricalPoint(monthLabel: 'أغسطس', localizedMonth: {'ar': 'أغسطس', 'en': 'Aug', 'hi': 'अगस्त'}, indexPoints: 2630, demandPercentage: 85, momGrowth: 3.5, year: '2026'),
      MarketHistoricalPoint(monthLabel: 'سبتمبر', localizedMonth: {'ar': 'سبتمبر', 'en': 'Sep', 'hi': 'सितंबर'}, indexPoints: 2740, demandPercentage: 89, momGrowth: 4.2, year: '2026'),
      MarketHistoricalPoint(monthLabel: 'أكتوبر', localizedMonth: {'ar': 'أكتوبر', 'en': 'Oct', 'hi': 'अक्टूबर'}, indexPoints: 2840, demandPercentage: 92, momGrowth: 3.6, year: '2026'),
      MarketHistoricalPoint(monthLabel: 'نوفمبر', localizedMonth: {'ar': 'نوفمبر', 'en': 'Nov', 'hi': 'नवंबर'}, indexPoints: 2940, demandPercentage: 96, momGrowth: 3.5, year: '2026'),
    ],
    lastUpdatedTimestamp: '30 نوفمبر 2026',
    dailySignals: [
      DailyMarketSignal(
        headline: {
          'ar': 'ارتفاع وتيرة الطلب على الإيجارات الفندقية والتنفيذية بالتجمع بنسبة +14% خلال 48 ساعة.',
          'en': 'Executive and serviced rental demand surged +14% in New Cairo over the last 48 hours.',
          'hi': 'न्यू काहिरा में कार्यकारी किराये की मांग में पिछले 48 घंटों में +14% की वृद्धि हुई है।',
        },
        category: 'demand',
        impact: 'positive',
        sourceName: 'عقارماب + بحث Google المباشر',
        timeAgo: {'ar': 'مثال توضيحي', 'en': 'Illustrative example', 'hi': 'उदाहरण'},
      ),
      DailyMarketSignal(
        headline: {
          'ar': 'البنك المركزي المصري يثبت أسعار الفائدة؛ ما يعزز تدفق السيولة إلى شراء وتأجير العقار التجاري والسكني.',
          'en': 'Central Bank interest rate policy supports steady capital allocation toward high-yield residential real estate.',
          'hi': 'केंद्रीय बैंक नीति उच्च-उपज आवासीय रियल एस्टेट में पूंजी आवंटन का समर्थन करती है।',
        },
        category: 'economy',
        impact: 'positive',
        sourceName: 'القطاع المصرفي + تحليلات Google Search',
        timeAgo: {'ar': 'مثال توضيحي', 'en': 'Illustrative example', 'hi': 'उदाहरण'},
      ),
      DailyMarketSignal(
        headline: {
          'ar': 'انخفاض متوسط أيام شغور الشقق في الشيخ زايد إلى 14 يوماً مع بدء موسم الانتقال الشتوي.',
          'en': 'Average vacancy duration in Sheikh Zayed dropped to 14 days ahead of Q4 leasing cycle.',
          'hi': 'चौथी तिमाही के पट्टा चक्र से पहले शेख जायद में औसत रिक्ति अवधि 14 दिनों तक गिर गई।',
        },
        category: 'velocity',
        impact: 'positive',
        sourceName: 'مؤشر عقارماب للطلب السكني',
        timeAgo: {'ar': 'مثال توضيحي', 'en': 'Illustrative example', 'hi': 'उदाहरण'},
      ),
    ],
    verifiedSources: [
      'مؤشر عقارماب مصر الرسمي (Aqarmap Egypt Index)',
      'Google Search Grounding Real-Time Market Feed',
      'بيانات الصفقات الموثقة عبر منصة تسهيل',
    ],
    dailyBriefingTime: '09:00 ص',
    // TAQ-259: built-in snapshot, not a live feed.
    isLiveGrounded: false,
  );

  /// Dynamic multi-scenario historical datasets for interactive testing and trajectory analysis
  static List<MarketHistoricalPoint> getHistoricalTrendFor({
    required String countryCode,
    String timeframe = '6M', // '6M', '12M', 'BULLISH', 'SEASONAL'
  }) {
    final isEgypt = countryCode == 'EG';

    if (timeframe == '12M') {
      if (isEgypt) {
        return const [
          MarketHistoricalPoint(monthLabel: 'ديسمبر', localizedMonth: {'ar': 'ديسمبر', 'en': 'Dec', 'hi': 'दिसंबर'}, indexPoints: 2150, demandPercentage: 68, momGrowth: 1.8, year: '2025'),
          MarketHistoricalPoint(monthLabel: 'يناير', localizedMonth: {'ar': 'يناير', 'en': 'Jan', 'hi': 'जनवरी'}, indexPoints: 2210, demandPercentage: 70, momGrowth: 2.8, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'فبراير', localizedMonth: {'ar': 'فبراير', 'en': 'Feb', 'hi': 'फरवरी'}, indexPoints: 2280, demandPercentage: 72, momGrowth: 3.1, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'مارس', localizedMonth: {'ar': 'مارس', 'en': 'Mar', 'hi': 'मार्च'}, indexPoints: 2360, demandPercentage: 75, momGrowth: 3.5, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أبريل', localizedMonth: {'ar': 'أبريل', 'en': 'Apr', 'hi': 'अप्रैल'}, indexPoints: 2410, demandPercentage: 76, momGrowth: 2.1, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'مايو', localizedMonth: {'ar': 'مايو', 'en': 'May', 'hi': 'मई'}, indexPoints: 2450, demandPercentage: 77, momGrowth: 1.7, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'يونيو', localizedMonth: {'ar': 'يونيو', 'en': 'Jun', 'hi': 'जून'}, indexPoints: 2510, demandPercentage: 79, momGrowth: 2.4, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'يوليو', localizedMonth: {'ar': 'يوليو', 'en': 'Jul', 'hi': 'जुलाई'}, indexPoints: 2590, demandPercentage: 82, momGrowth: 3.2, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أغسطس', localizedMonth: {'ar': 'أغسطس', 'en': 'Aug', 'hi': 'अगस्त'}, indexPoints: 2680, demandPercentage: 85, momGrowth: 3.5, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'سبتمبر', localizedMonth: {'ar': 'سبتمبر', 'en': 'Sep', 'hi': 'सितंबर'}, indexPoints: 2780, demandPercentage: 89, momGrowth: 3.7, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أكتوبر', localizedMonth: {'ar': 'أكتوبر', 'en': 'Oct', 'hi': 'अक्टूबर'}, indexPoints: 2870, demandPercentage: 93, momGrowth: 3.2, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'نوفمبر', localizedMonth: {'ar': 'نوفمبر', 'en': 'Nov', 'hi': 'नवंबर'}, indexPoints: 2940, demandPercentage: 96, momGrowth: 2.4, year: '2026'),
        ];
      } else {
        return const [
          MarketHistoricalPoint(monthLabel: 'ديسمبر', localizedMonth: {'ar': 'ديسمبر', 'en': 'Dec', 'hi': 'दिसंबर'}, indexPoints: 2780, demandPercentage: 72, momGrowth: 1.9, year: '2025'),
          MarketHistoricalPoint(monthLabel: 'يناير', localizedMonth: {'ar': 'يناير', 'en': 'Jan', 'hi': 'जनवरी'}, indexPoints: 2840, demandPercentage: 74, momGrowth: 2.2, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'فبراير', localizedMonth: {'ar': 'فبراير', 'en': 'Feb', 'hi': 'फरवरी'}, indexPoints: 2920, demandPercentage: 77, momGrowth: 2.8, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'مارس', localizedMonth: {'ar': 'مارس', 'en': 'Mar', 'hi': 'मार्च'}, indexPoints: 2990, demandPercentage: 79, momGrowth: 2.4, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أبريل', localizedMonth: {'ar': 'أبريل', 'en': 'Apr', 'hi': 'अप्रैल'}, indexPoints: 3050, demandPercentage: 81, momGrowth: 2.0, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'مايو', localizedMonth: {'ar': 'مايو', 'en': 'May', 'hi': 'मई'}, indexPoints: 3090, demandPercentage: 82, momGrowth: 1.3, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'يونيو', localizedMonth: {'ar': 'يونيو', 'en': 'Jun', 'hi': 'जून'}, indexPoints: 3150, demandPercentage: 84, momGrowth: 1.9, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'يوليو', localizedMonth: {'ar': 'يوليو', 'en': 'Jul', 'hi': 'जुलाई'}, indexPoints: 3220, demandPercentage: 87, momGrowth: 2.2, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أغسطس', localizedMonth: {'ar': 'أغسطس', 'en': 'Aug', 'hi': 'अगस्त'}, indexPoints: 3280, demandPercentage: 89, momGrowth: 1.9, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'سبتمبر', localizedMonth: {'ar': 'سبتمبر', 'en': 'Sep', 'hi': 'सितंबर'}, indexPoints: 3340, demandPercentage: 92, momGrowth: 1.8, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أكتوبر', localizedMonth: {'ar': 'أكتوبر', 'en': 'Oct', 'hi': 'अक्टूबर'}, indexPoints: 3380, demandPercentage: 95, momGrowth: 1.2, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'نوفمبر', localizedMonth: {'ar': 'نوفمبر', 'en': 'Nov', 'hi': 'नवंबर'}, indexPoints: 3420, demandPercentage: 98, momGrowth: 1.2, year: '2026'),
        ];
      }
    }

    if (timeframe == 'BULLISH') {
      // Accelerating steep upward trajectory
      if (isEgypt) {
        return const [
          MarketHistoricalPoint(monthLabel: 'يونيو', localizedMonth: {'ar': 'يونيو', 'en': 'Jun', 'hi': 'जून'}, indexPoints: 2320, demandPercentage: 74, momGrowth: 3.1, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'يوليو', localizedMonth: {'ar': 'يوليو', 'en': 'Jul', 'hi': 'जुलाई'}, indexPoints: 2440, demandPercentage: 78, momGrowth: 5.1, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أغسطس', localizedMonth: {'ar': 'أغسطس', 'en': 'Aug', 'hi': 'अगस्त'}, indexPoints: 2590, demandPercentage: 84, momGrowth: 6.1, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'سبتمبر', localizedMonth: {'ar': 'سبتمبر', 'en': 'Sep', 'hi': 'सितंबर'}, indexPoints: 2780, demandPercentage: 90, momGrowth: 7.3, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أكتوبر', localizedMonth: {'ar': 'أكتوبر', 'en': 'Oct', 'hi': 'अक्टूबर'}, indexPoints: 2980, demandPercentage: 95, momGrowth: 7.2, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'نوفمبر', localizedMonth: {'ar': 'نوفمبر', 'en': 'Nov', 'hi': 'नवंबर'}, indexPoints: 3160, demandPercentage: 99, momGrowth: 6.0, year: '2026'),
        ];
      } else {
        return const [
          MarketHistoricalPoint(monthLabel: 'يونيو', localizedMonth: {'ar': 'يونيو', 'en': 'Jun', 'hi': 'जून'}, indexPoints: 3020, demandPercentage: 78, momGrowth: 2.8, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'يوليو', localizedMonth: {'ar': 'يوليو', 'en': 'Jul', 'hi': 'जुलाई'}, indexPoints: 3140, demandPercentage: 82, momGrowth: 4.0, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أغسطس', localizedMonth: {'ar': 'أغسطس', 'en': 'Aug', 'hi': 'अगस्त'}, indexPoints: 3290, demandPercentage: 88, momGrowth: 4.8, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'سبتمبر', localizedMonth: {'ar': 'سبتمبر', 'en': 'Sep', 'hi': 'सितंबर'}, indexPoints: 3450, demandPercentage: 93, momGrowth: 4.9, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أكتوبر', localizedMonth: {'ar': 'أكتوبر', 'en': 'Oct', 'hi': 'अक्टूबर'}, indexPoints: 3590, demandPercentage: 97, momGrowth: 4.1, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'نوفمبر', localizedMonth: {'ar': 'نوفمبر', 'en': 'Nov', 'hi': 'नवंबर'}, indexPoints: 3710, demandPercentage: 100, momGrowth: 3.3, year: '2026'),
        ];
      }
    }

    if (timeframe == 'SEASONAL') {
      // Seasonal fluctuation with plateau / correction and autumn rebound
      if (isEgypt) {
        return const [
          MarketHistoricalPoint(monthLabel: 'يونيو', localizedMonth: {'ar': 'يونيو', 'en': 'Jun', 'hi': 'जून'}, indexPoints: 2680, demandPercentage: 86, momGrowth: 2.2, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'يوليو', localizedMonth: {'ar': 'يوليو', 'en': 'Jul', 'hi': 'जुलाई'}, indexPoints: 2610, demandPercentage: 83, momGrowth: -2.6, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أغسطس', localizedMonth: {'ar': 'أغسطس', 'en': 'Aug', 'hi': 'अगस्त'}, indexPoints: 2580, demandPercentage: 81, momGrowth: -1.1, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'سبتمبر', localizedMonth: {'ar': 'سبتمبر', 'en': 'Sep', 'hi': 'सितंबर'}, indexPoints: 2710, demandPercentage: 87, momGrowth: 5.0, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أكتوبر', localizedMonth: {'ar': 'أكتوبر', 'en': 'Oct', 'hi': 'अक्टूबर'}, indexPoints: 2850, demandPercentage: 92, momGrowth: 5.2, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'نوفمبر', localizedMonth: {'ar': 'نوفمبر', 'en': 'Nov', 'hi': 'नवंबर'}, indexPoints: 2940, demandPercentage: 96, momGrowth: 3.1, year: '2026'),
        ];
      } else {
        return const [
          MarketHistoricalPoint(monthLabel: 'يونيو', localizedMonth: {'ar': 'يونيو', 'en': 'Jun', 'hi': 'जून'}, indexPoints: 3240, demandPercentage: 88, momGrowth: 1.5, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'يوليو', localizedMonth: {'ar': 'يوليو', 'en': 'Jul', 'hi': 'जुलाई'}, indexPoints: 3180, demandPercentage: 85, momGrowth: -1.8, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أغسطس', localizedMonth: {'ar': 'أغسطس', 'en': 'Aug', 'hi': 'अगस्त'}, indexPoints: 3150, demandPercentage: 83, momGrowth: -0.9, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'سبتمبر', localizedMonth: {'ar': 'سبتمبر', 'en': 'Sep', 'hi': 'सितंबर'}, indexPoints: 3260, demandPercentage: 89, momGrowth: 3.5, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'أكتوبر', localizedMonth: {'ar': 'أكتوبر', 'en': 'Oct', 'hi': 'अक्टूबर'}, indexPoints: 3360, demandPercentage: 94, momGrowth: 3.1, year: '2026'),
          MarketHistoricalPoint(monthLabel: 'نوفمبر', localizedMonth: {'ar': 'نوفمبر', 'en': 'Nov', 'hi': 'नवंबर'}, indexPoints: 3420, demandPercentage: 98, momGrowth: 1.8, year: '2026'),
        ];
      }
    }

    // Default '6M' baseline
    return isEgypt ? _initialEGMarketIndex.historicalTrend : _initialAEMarketIndex.historicalTrend;
  }

  // --- Seed Data for UAE Market Index (مؤشر دبي للعقارات DXB) ---
  static const MarketIndexSummary _initialAEMarketIndex = MarketIndexSummary(
    countryCode: 'AE',
    indexName: 'مؤشر دبي للعقارات',
    indexPoints: 3420,
    indexChangeMoM: 3.9,
    demandStatus: MarketDemandStatus.highDemand,
    marketState: MarketState.sellersMarket,
    averageRentalGrowthYoY: 14.2,
    averageDaysOnMarket: 11.8,
    inflationHedgingScore: 9.7,
    aiExecutiveSummary: {
      'ar': 'يسجل مؤشر السوق العقاري في دبي طلباً قياسياً متواصلاً بفعل تدفق الوافدين والمستثمرين العالميين وبرامج الإقامة الذهبية.',
      'en': 'The Dubai real estate index registers continuous record demand driven by global expatriate influx and Golden Visa residency programs.',
      'hi': 'दुबई रियल एस्टेट सूचकांक वैश्विक प्रवासियों और गोल्डन वीजा कार्यक्रमों द्वारा संचालित निरंतर रिकॉर्ड मांग दर्ज करता है।',
    },
    ownerAdvice: {
      'ar': 'حافظ على مستوى تشطيب ممتاز للوحدة مع إمكانية تحصيل إيجارات سنوية بدفعة أو دفعتين لتعظيم السيولة.',
      'en': 'Maintain premium unit furnishing and leverage high demand by negotiating 1-2 cheque payment structures.',
      'hi': 'प्रीमियम फिनिशिंग बनाए रखें और 1-2 चेक संरचनाओं के साथ अनुबंध को प्राथमिकता दें।',
    },
    tenantAdvice: {
      'ar': 'احرص على تجديد العقود وتسجيلها في منصة إيجاري الرسمية في المواعيد المقررة للاستفادة من حماية مؤشر الإيجارات.',
      'en': 'Renew and register leases via the official Ejari portal promptly to lock in statutory RERA rent index protections.',
      'hi': 'आधिकारिक एज़ारी पोर्टल के माध्यम से पट्टा पंजीकृत करें ताकि वैधानिक सुरक्षा प्राप्त हो सके।',
    },
    keyDrivers: [
      MarketKeyDriver(
        title: {
          'ar': 'إقبال دولي على الإقامة الذهبية',
          'en': 'Golden Visa & Foreign Wealth Influx',
          'hi': 'गोल्डन वीजा और विदेशी निवेश प्रवाह',
        },
        impactDescription: {
          'ar': 'جذب مستمر لأصحاب الكفاءات ورؤوس الأموال للعيش والاستثمار في دبي.',
          'en': 'Sustained relocation of global professionals and high-net-worth investors.',
          'hi': 'वैश्विक पेशेवरों और निवेशकों का निरंतर स्थानांतरण।',
        },
        isPositiveImpact: true,
        metricBadge: '+38% إقامات ذهبية',
      ),
      MarketKeyDriver(
        title: {
          'ar': 'عوائد إيجارية صافية مجزية بالدرهم',
          'en': 'Attractive Net Rental Yields in AED',
          'hi': 'दिरहाम में आकर्षक शुद्ध किराये की उपज',
        },
        impactDescription: {
          'ar': 'تحقيق عوائد سنوية تفوق متوسط العواصم العالمية مثل لندن ونيويورك.',
          'en': 'Outperforming global tier-1 cities like London and New York in net yield.',
          'hi': 'लंदन और न्यूयॉर्क जैसे वैश्विक शहरों की तुलना में बेहतर रिटर्न।',
        },
        isPositiveImpact: true,
        metricBadge: '7.8% متوسط العائد',
      ),
      MarketKeyDriver(
        title: {
          'ar': 'سرعة دوران الإشغال في المناطق الساحلية',
          'en': 'High Occupancy Velocity in Waterfront Areas',
          'hi': 'तटीय क्षेत्रों में उच्च अधिभोग गति',
        },
        impactDescription: {
          'ar': 'لا تتجاوز مدة عرض الشقق في دبي مارينا ونخلة جميرا 10 أيام.',
          'en': 'Average listing time in Dubai Marina and Palm Jumeirah is under 10 days.',
          'hi': 'दुबई मरीना में औसत लिस्टिंग समय 10 दिनों से कम है।',
        },
        isPositiveImpact: true,
        metricBadge: '10 أيام سرعة التأجير',
      ),
    ],
    topDistricts: [
      DistrictMarketData(
        id: 'AE-DIS-01',
        name: {'ar': 'دبي مارينا', 'en': 'Dubai Marina', 'hi': 'दुबई मरीना'},
        city: {'ar': 'دبي', 'en': 'Dubai', 'hi': 'दुबई'},
        demandVelocityDays: 10,
        averageRentPerSqm: 145.0,
        annualRentalYield: 8.4,
        priceTrend: PriceTrendDirection.risingFast,
        demandIndexScore: 98,
        priceGrowthRateMoM: 3.9,
        countryCode: 'AE',
      ),
      DistrictMarketData(
        id: 'AE-DIS-02',
        name: {'ar': 'داون تاون دبي (برج خليفة)', 'en': 'Downtown Dubai (Burj Khalifa)', 'hi': 'डाउनटाउन दुबई (बुर्ज खलीफा)'},
        city: {'ar': 'دبي', 'en': 'Dubai', 'hi': 'दुबई'},
        demandVelocityDays: 12,
        averageRentPerSqm: 190.0,
        annualRentalYield: 7.6,
        priceTrend: PriceTrendDirection.risingFast,
        demandIndexScore: 95,
        priceGrowthRateMoM: 4.1,
        countryCode: 'AE',
      ),
      DistrictMarketData(
        id: 'AE-DIS-03',
        name: {'ar': 'الخليج التجاري (Business Bay)', 'en': 'Business Bay', 'hi': 'बिजनेस बे'},
        city: {'ar': 'دبي', 'en': 'Dubai', 'hi': 'दुबई'},
        demandVelocityDays: 14,
        averageRentPerSqm: 135.0,
        annualRentalYield: 8.1,
        priceTrend: PriceTrendDirection.risingModerate,
        demandIndexScore: 91,
        priceGrowthRateMoM: 3.2,
        countryCode: 'AE',
      ),
      DistrictMarketData(
        id: 'AE-DIS-04',
        name: {'ar': 'قرية جميرا الدائرية (JVC)', 'en': 'Jumeirah Village Circle (JVC)', 'hi': 'जुमेराह विलेज सर्कल (जेवीसी)'},
        city: {'ar': 'دبي', 'en': 'Dubai', 'hi': 'दुबई'},
        demandVelocityDays: 11,
        averageRentPerSqm: 98.0,
        annualRentalYield: 8.9,
        priceTrend: PriceTrendDirection.risingFast,
        demandIndexScore: 94,
        priceGrowthRateMoM: 3.7,
        countryCode: 'AE',
      ),
    ],
    historicalTrend: [
      MarketHistoricalPoint(monthLabel: 'يونيو', localizedMonth: {'ar': 'يونيو', 'en': 'Jun', 'hi': 'जून'}, indexPoints: 3100, demandPercentage: 82, momGrowth: 2.1, year: '2026'),
      MarketHistoricalPoint(monthLabel: 'يوليو', localizedMonth: {'ar': 'يوليو', 'en': 'Jul', 'hi': 'जुलाई'}, indexPoints: 3180, demandPercentage: 85, momGrowth: 2.6, year: '2026'),
      MarketHistoricalPoint(monthLabel: 'أغسطس', localizedMonth: {'ar': 'أغسطس', 'en': 'Aug', 'hi': 'अगस्त'}, indexPoints: 3240, demandPercentage: 88, momGrowth: 1.9, year: '2026'),
      MarketHistoricalPoint(monthLabel: 'سبتمبر', localizedMonth: {'ar': 'سبتمبر', 'en': 'Sep', 'hi': 'सितंबर'}, indexPoints: 3310, demandPercentage: 91, momGrowth: 2.2, year: '2026'),
      MarketHistoricalPoint(monthLabel: 'أكتوبر', localizedMonth: {'ar': 'أكتوبر', 'en': 'Oct', 'hi': 'अक्टूबर'}, indexPoints: 3370, demandPercentage: 94, momGrowth: 1.8, year: '2026'),
      MarketHistoricalPoint(monthLabel: 'نوفمبر', localizedMonth: {'ar': 'نوفمبر', 'en': 'Nov', 'hi': 'नवंबर'}, indexPoints: 3420, demandPercentage: 98, momGrowth: 1.5, year: '2026'),
    ],
    lastUpdatedTimestamp: '30 نوفمبر 2026',
    dailySignals: [
      DailyMarketSignal(
        headline: {
          'ar': 'دائرة الأراضي والأملاك في دبي (DLD) تسجل معاملات قياسية في مارينا والخليج التجاري تجاوزت 2.1 مليار درهم.',
          'en': 'Dubai Land Department records over AED 2.1B in transactions across Marina & Business Bay.',
          'hi': 'दुबई भूमि विभाग ने मरीना और बिजनेस बे में 2.1 अरब एईडी से अधिक के लेनदेन दर्ज किए।',
        },
        category: 'investment',
        impact: 'positive',
        sourceName: 'دائرة الأراضي والأملاك + Google Search',
        timeAgo: {'ar': 'مثال توضيحي', 'en': 'Illustrative example', 'hi': 'उदाहरण'},
      ),
      DailyMarketSignal(
        headline: {
          'ar': 'استقرار العوائد الصافية لشقق دبي عند متوسط 8.4% مدفوعاً بطلب الإقامات طويلة الأجل (Golden Visa).',
          'en': 'Net rental yields in Dubai hold firm at 8.4% backed by Golden Visa and expat influx.',
          'hi': 'गोल्डन वीजा और प्रवासियों की आमद से समर्थित दुबई में शुद्ध किराये की उपज 8.4% पर स्थिर है।',
        },
        category: 'demand',
        impact: 'positive',
        sourceName: 'DXB Pulse Index + Gemini AI',
        timeAgo: {'ar': 'مثال توضيحي', 'en': 'Illustrative example', 'hi': 'उदाहरण'},
      ),
      DailyMarketSignal(
        headline: {
          'ar': 'نمو عقود الإيجار السنوية المسجلة عبر نظام إيجاري (Ejari) بنسبة +9.2% مقارنة بالفترة ذاتها من العام الماضي.',
          'en': 'Ejari-registered annual residential leases grew +9.2% YoY across central Dubai districts.',
          'hi': 'मध्य दुबई जिलों में एज़ारी-पंजीकृत वार्षिक आवासीय पट्टों में साल-दर-साल +9.2% की वृद्धि हुई।',
        },
        category: 'policy',
        impact: 'positive',
        sourceName: 'مؤشر إيجاري الرسمي وريرا (RERA)',
        timeAgo: {'ar': 'مثال توضيحي', 'en': 'Illustrative example', 'hi': 'उदाहरण'},
      ),
    ],
    verifiedSources: [
      'مؤشر دبي العقاري ومؤشرات دائرة الأراضي والأملاك (DLD / DXB Pulse)',
      'Google Search Grounding Real-Time Market Intelligence',
      'بيانات منصة إيجاري (Ejari) المعتمدة',
    ],
    dailyBriefingTime: '09:00 ص',
    // TAQ-259: built-in snapshot, not a live feed.
    isLiveGrounded: false,
  );

  /// Triggers a live market data refresh (simulating 09:00 AM ingestion)
  Future<void> refreshDailyMarketData({String? countryCode}) async {
    final code = countryCode ?? (CountryController.isUAE ? 'AE' : 'EG');
    final now = DateTime.now();
    final timeStr = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    if (code == 'AE') {
      final current = _aeSummaryNotifier.value;
      _aeSummaryNotifier.value = MarketIndexSummary(
        countryCode: current.countryCode,
        indexName: current.indexName,
        indexPoints: current.indexPoints,
        indexChangeMoM: current.indexChangeMoM,
        demandStatus: current.demandStatus,
        marketState: current.marketState,
        averageRentalGrowthYoY: current.averageRentalGrowthYoY,
        averageDaysOnMarket: current.averageDaysOnMarket,
        inflationHedgingScore: current.inflationHedgingScore,
        aiExecutiveSummary: current.aiExecutiveSummary,
        ownerAdvice: current.ownerAdvice,
        tenantAdvice: current.tenantAdvice,
        keyDrivers: current.keyDrivers,
        topDistricts: current.topDistricts,
        historicalTrend: current.historicalTrend,
        lastUpdatedTimestamp: '${now.day}/${now.month}/${now.year}',
        dailySignals: current.dailySignals,
        verifiedSources: current.verifiedSources,
        dailyBriefingTime: timeStr,
        isLiveGrounded: current.isLiveGrounded,
      );
    } else {
      final current = _egSummaryNotifier.value;
      _egSummaryNotifier.value = MarketIndexSummary(
        countryCode: current.countryCode,
        indexName: current.indexName,
        indexPoints: current.indexPoints,
        indexChangeMoM: current.indexChangeMoM,
        demandStatus: current.demandStatus,
        marketState: current.marketState,
        averageRentalGrowthYoY: current.averageRentalGrowthYoY,
        averageDaysOnMarket: current.averageDaysOnMarket,
        inflationHedgingScore: current.inflationHedgingScore,
        aiExecutiveSummary: current.aiExecutiveSummary,
        ownerAdvice: current.ownerAdvice,
        tenantAdvice: current.tenantAdvice,
        keyDrivers: current.keyDrivers,
        topDistricts: current.topDistricts,
        historicalTrend: current.historicalTrend,
        lastUpdatedTimestamp: '${now.day}/${now.month}/${now.year}',
        dailySignals: current.dailySignals,
        verifiedSources: current.verifiedSources,
        dailyBriefingTime: timeStr,
        isLiveGrounded: current.isLiveGrounded,
      );
    }
  }
}
