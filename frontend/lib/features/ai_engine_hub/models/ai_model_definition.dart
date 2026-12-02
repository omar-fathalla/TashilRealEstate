import 'package:flutter/material.dart';

/// Categories of AI tasks and services powering Tashil Real Estate
enum AiServiceType {
  /// Voice and text property specs extraction in Fast Onboarding
  propertyIngestion,

  /// Automated marketing copywriting, highlights, and listing descriptions
  marketingCopywriting,

  /// Real estate smart valuation, rental yield, and comp analysis (Zestimate)
  smartValuation,

  /// Semantic vector embeddings and hybrid multilingual property search
  semanticSearch,

  /// AI legal clause advisor, contract review, and dispute mitigation
  legalAdvisor,

  /// Room-preserving virtual staging, image moderation, and vision maintenance
  virtualStaging,
}

/// One AI service card in the read-only AI services hub (TAQ-326: no model catalog; the
/// server picks the model).
class AiServiceCategory {
  final AiServiceType serviceType;
  final String titleAr;
  final String titleEn;
  final String titleHi;
  final IconData icon;
  final String usedForAr;
  final String usedForEn;
  final String usedForHi;
  final String locationInAppAr;
  final String locationInAppEn;
  final String locationInAppHi;
  final String featureBadge;

  const AiServiceCategory({
    required this.serviceType,
    required this.titleAr,
    required this.titleEn,
    required this.titleHi,
    required this.icon,
    required this.usedForAr,
    required this.usedForEn,
    required this.usedForHi,
    required this.locationInAppAr,
    required this.locationInAppEn,
    required this.locationInAppHi,
    required this.featureBadge,
  });
}
