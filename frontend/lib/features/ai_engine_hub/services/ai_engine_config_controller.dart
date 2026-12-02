import 'package:flutter/material.dart';
import '../models/ai_model_definition.dart';

/// The read-only list of AI services shown in the AI services hub. TAQ-326: it holds no model
/// catalog, token or cost figures; the model is chosen on the server.
class AiEngineConfigController extends ChangeNotifier {
  static final AiEngineConfigController _instance = AiEngineConfigController._internal();
  factory AiEngineConfigController() => _instance;

  AiEngineConfigController._internal() {
    _initCatalog();
  }

  late final List<AiServiceCategory> _categories;

  List<AiServiceCategory> get categories => List.unmodifiable(_categories);

  /// The 6 AI services and where they are used in the app.
  void _initCatalog() {
    _categories = [
      // 1. Property Ingestion (Fast Onboarding Voice & Text)
      const AiServiceCategory(
        serviceType: AiServiceType.propertyIngestion,
        titleAr: 'استخراج وتفريغ مواصفات العقار (الصوت والنص)',
        titleEn: 'Property Ingestion & Voice Transcription',
        titleHi: 'संपत्ति निष्कर्षण और आवाज प्रतिलेखन',
        icon: Icons.mic_external_on_rounded,
        usedForAr: 'تفريغ التسجيل الصوتي واستخراج بيانات الشقة (الموقع، السعر، الغرف، المرافق) وتعبئة الحقول آلياً.',
        usedForEn: 'Transcribing voice audio, extracting property attributes (location, price, rooms), and autofilling onboarding fields.',
        usedForHi: 'आवाज ऑडियो लिखना, संपत्ति विवरण (स्थान, मूल्य, कमरे) निकालना और फ़ील्ड को स्वतः भरना।',
        locationInAppAr: 'شاشة الإضافة السريعة للعقار (Fast Property Onboarding) ومودال الإملاء الصوتي الذكي.',
        locationInAppEn: 'Fast Property Onboarding screen & AI Voice Dictation Modal.',
        locationInAppHi: 'फास्ट प्रॉपर्टी ऑनबोर्डिंग स्क्रीन और एआई वॉयस डिक्टेशन मोडल।',
        featureBadge: 'Fast Onboarding',
      ),

      // 2. Marketing Copywriting & Listing Description
      const AiServiceCategory(
        serviceType: AiServiceType.marketingCopywriting,
        titleAr: 'صياغة الوصف التسويقي والإعلانات العقارية',
        titleEn: 'Marketing Copywriting & Ad Description',
        titleHi: 'विपणन विवरण और विज्ञापन लेखन',
        icon: Icons.auto_awesome_rounded,
        usedForAr: 'إنشاء وصف عقاري تسويقي احترافي بأسلوب راقٍ يبرز المزايا والمرافق ونقاط الجذب الاستثمارية.',
        usedForEn: 'Generating compelling marketing copy and SEO listing descriptions highlighting amenities and lifestyle.',
        usedForHi: 'सुविधाओं और जीवन शैली को उजागर करने वाले आकर्षक विपणन विवरण और विज्ञापन तैयार करना।',
        locationInAppAr: 'شاشة إدخال العقار وزر "توليد بالذكاء الاصطناعي" في قسم الوسائط والوصف.',
        locationInAppEn: 'Property creation screen & Generate with AI button in Media & Description step.',
        locationInAppHi: 'संपत्ति निर्माण स्क्रीन और मीडिया व विवरण अनुभाग में एआई जनरेट बटन।',
        featureBadge: 'Marketing Engine',
      ),

      // 3. Smart Valuation & Rental Comps (Zestimate)
      const AiServiceCategory(
        serviceType: AiServiceType.smartValuation,
        titleAr: 'التقييم المالي الذكي ومقارنات السوق (Zestimate)',
        titleEn: 'Smart Rental Valuation & Market Comps',
        titleHi: 'स्मार्ट किराया मूल्यांकन और बाजार तुलना',
        icon: Icons.price_check_rounded,
        usedForAr: 'تقدير القيمة الإيجارية العادلة للعقار ومقارنته بالوحدات المماثلة في أكبر المنصات العقارية المعتمدة.',
        usedForEn: 'Estimating fair market rental value and benchmarking against live certified real estate comps.',
        usedForHi: 'उचित बाजार किराया मूल्य का अनुमान लगाना और प्रमाणित वास्तविक संपत्ति से तुलना करना।',
        locationInAppAr: 'حاسبة التقييم الذكي، بطاقات العقار، ومؤشر السوق الإيجاري.',
        locationInAppEn: 'Smart Valuation Dialog, Property Cards, and Rental Market Index view.',
        locationInAppHi: 'स्मार्ट मूल्यांकन संवाद, संपत्ति कार्ड और बाजार सूचकांक।',
        featureBadge: 'Zestimate & Comps',
      ),

      // 4. Semantic Search & Vector Embeddings
      const AiServiceCategory(
        serviceType: AiServiceType.semanticSearch,
        titleAr: 'البحث الدلالي الذكي والمتجهات (Vector Embeddings)',
        titleEn: 'Semantic Search & Vector Embeddings',
        titleHi: 'सिमेंटिक सर्च और वेक्टर एम्बेडिंग',
        icon: Icons.travel_explore_rounded,
        usedForAr: 'فهم المعنى الحقيقي لعبارات البحث (مثل "شقة هادئة قريبة من المترو") ومطابقتها دلالياً مع العقارات.',
        usedForEn: 'Matching natural language queries (e.g., quiet apartment near transit) via high-dimensional vector spaces.',
        usedForHi: 'प्राकृतिक भाषा प्रश्नों का मिलान उच्च-आयामी वेक्टर रिक्त स्थान के माध्यम से करना।',
        locationInAppAr: 'شريط البحث الذكي الرئيسي ومودال البحث بالصور والأنماط المعمارية.',
        locationInAppEn: 'Global M3 Search Bar & Visual Moodboard / Architectural Search Modal.',
        locationInAppHi: 'ग्लोबल एम3 सर्च बार और विजुअल मूडबोर्ड आर्किटेक्चरल सर्च।',
        featureBadge: 'Vector Engine',
      ),

      // 5. Legal AI Advisor & Contract Clauses
      const AiServiceCategory(
        serviceType: AiServiceType.legalAdvisor,
        titleAr: 'المستشار القانوني وفحص بنود العقود الإيجارية',
        titleEn: 'Legal AI Advisor & Contract Clauses',
        titleHi: 'कानूनी एआई सलाहकार और अनुबंध की शर्तें',
        icon: Icons.balance_rounded,
        usedForAr: 'التدقيق القانوني لبنود العقود، التحقق من مطابقتها للقوانين (ريرا في دبي والقانون المصري)، وحماية الطرفين.',
        usedForEn: 'Auditing tenancy clauses, verifying compliance with RERA & Civil Code statutes, and resolving ambiguities.',
        usedForHi: 'किरायेदारी खंडों का ऑडिट करना, कानूनों के अनुपालन की पुष्टि करना और अस्पष्टताओं को हल करना।',
        locationInAppAr: 'منشئ العقود الرقمية (Lease Builder) ونافذة التدقيق القانوني الذكي.',
        locationInAppEn: 'Digital Lease Builder & AI Legal Clause Advisor Dialog.',
        locationInAppHi: 'डिजिटल लीज बिल्डर और एआई लीगल क्लॉज एडवाइजर डायलॉग।',
        featureBadge: 'Legal RAG',
      ),

      // 6. Virtual Staging & Visual AI
      const AiServiceCategory(
        serviceType: AiServiceType.virtualStaging,
        titleAr: 'الفرش الافتراضي والتوليد البصري (Visual AI)',
        titleEn: 'Virtual Staging & Visual Image Synthesis',
        titleHi: 'आभासी स्टेजिंग और विजुअल इमेज जनरेशन',
        icon: Icons.image_search_rounded,
        usedForAr: 'فرش الغرف الفارغة افتراضياً بأثاث عصري واقعي، فحص جودة الصور، والتعرف على عيوب الصيانة.',
        usedForEn: 'Room-preserving virtual staging of unfurnished spaces, photo quality moderation, and defect inspection.',
        usedForHi: 'बिना सुसज्जित स्थानों का कमरे-संरक्षण आभासी स्टेजिंग और दोष निरीक्षण।',
        locationInAppAr: 'معرض صور العقار، نافذة الفرش الافتراضي، وأداة كشف عيوب الصيانة البصرية.',
        locationInAppEn: 'Property Photo Gallery, Virtual Staging Modal, and Vision Maintenance Dialog.',
        locationInAppHi: 'संपत्ति फोटो गैलरी, वर्चुअल स्टेजिंग और विज़न मेंटेनेंस संवाद।',
        featureBadge: 'demoSimulated',
      ),
    ];
  }

  // TAQ-300: there is no model switching, reset or cost/savings estimate here. The model is
  // set on the server, so nothing in the app can change it.
}
