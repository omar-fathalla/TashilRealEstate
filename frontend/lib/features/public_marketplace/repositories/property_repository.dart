import 'package:flutter/foundation.dart';
import '../models/property_item.dart';
import '../../../core/utils/search_tokenizer.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/config/demo_data.dart';

class PaginatedResult {
  final List<PropertyItem> items;
  final bool hasMore;
  final int totalCount;

  const PaginatedResult({
    required this.items,
    required this.hasMore,
    required this.totalCount,
  });
}

class PropertyRepository {
  static final PropertyRepository _instance = PropertyRepository._internal();
  factory PropertyRepository() => _instance;
  PropertyRepository._internal() : _countryCache = initialCache(demo: DemoData.enabled) {
    _loadFromFirestore();
  }

  /// TAQ-240: the marketplace starts empty and lists only what Firestore returns as published
  /// (`Properties` where `is_published == true`). The hard-coded [PropertyItem.sampleProperties]
  /// are fake listings with a fake agency and working contact/booking buttons, so they are seeded
  /// only in a local demo build (`--dart-define=DEMO_DATA=true`), never by default.
  @visibleForTesting
  static Map<String, List<PropertyItem>> initialCache({required bool demo}) {
    final samples = demo ? PropertyItem.sampleProperties : const <PropertyItem>[];
    return {
      'EG': samples.where((p) => p.countryCode == 'EG').toList(),
      'AE': samples.where((p) => p.countryCode == 'AE').toList(),
    };
  }

  /// False until the first published-listings load from Firestore finishes (or fails), so the
  /// marketplace can show a loading state instead of an empty one.
  final ValueNotifier<bool> isLoaded = ValueNotifier<bool>(false);

  Future<void> _loadFromFirestore() async {
    try {
      final cloudProps = await FirestoreService().getMarketplaceProperties();
      if (cloudProps.isNotEmpty) {
        for (final prop in cloudProps) {
          final list = _countryCache.putIfAbsent(prop.countryCode, () => []);
          list.removeWhere((p) => p.id == prop.id);
          list.insert(0, prop);
        }
        updatesNotifier.value++;
      }
    } catch (e) {
      debugPrint('Marketplace hydration note: $e');
    } finally {
      if (!isLoaded.value) {
        isLoaded.value = true;
        updatesNotifier.value++;
      }
    }
  }

  final ValueNotifier<int> updatesNotifier = ValueNotifier<int>(0);

  // In-memory per-country caches of published listings.
  final Map<String, List<PropertyItem>> _countryCache;

  /// Retrieves cached properties for a specific country
  List<PropertyItem> getPropertiesByCountry(String countryCode) {
    return _countryCache[countryCode] ?? [];
  }

  /// Retrieves a specific property by ID
  PropertyItem? getPropertyById(String id) {
    for (final list in _countryCache.values) {
      for (final p in list) {
        if (p.id == id) return p;
      }
    }
    return null;
  }

  /// Adds a newly published property to the top of the repository
  void addProperty(PropertyItem property) {
    final list = _countryCache.putIfAbsent(property.countryCode, () => []);
    list.removeWhere((p) => p.id == property.id);
    list.insert(0, property);
    updatesNotifier.value++;
  }

  /// Updates an existing property
  void updateProperty(PropertyItem property) {
    addProperty(property);
  }

  /// Drops a deleted property from the local cache (TAQ-245).
  void removeProperty(String propertyId) {
    for (final list in _countryCache.values) {
      list.removeWhere((p) => p.id == propertyId);
    }
    updatesNotifier.value++;
  }

  /// Paginated and filtered property query
  PaginatedResult queryProperties({
    required String countryCode,
    required String langCode,
    String searchQuery = '',
    String cityCode = 'all',
    String typeCode = 'all',
    double maxPrice = 200000,
    bool onlyFurnished = false,
    bool onlyFeatured = false,
    int page = 1,
    int pageSize = 6,
  }) {
    final allProperties = getPropertiesByCountry(countryCode);

    final filtered = allProperties.where((prop) {
      final title = prop.getTitle(langCode);
      final location = prop.getLocation(langCode);

      final matchesQuery = searchQuery.isEmpty ||
          SearchTokenizer.matches(title, searchQuery) ||
          SearchTokenizer.matches(location, searchQuery);

      final matchesCity = cityCode == 'all' || prop.cityCode == cityCode;
      final matchesType = typeCode == 'all' || prop.propertyTypeCode == typeCode;
      final matchesPrice = prop.pricePerMonth <= maxPrice;
      final matchesFurnished = !onlyFurnished || prop.isFurnished;
      final matchesFeatured = !onlyFeatured || prop.isFeatured;

      return matchesQuery && matchesCity && matchesType && matchesPrice && matchesFurnished && matchesFeatured;
    }).toList();

    final startIndex = (page - 1) * pageSize;
    if (startIndex >= filtered.length) {
      return PaginatedResult(
        items: [],
        hasMore: false,
        totalCount: filtered.length,
      );
    }

    final endIndex = (startIndex + pageSize).clamp(0, filtered.length);
    final pageItems = filtered.sublist(0, endIndex); // Accumulative for infinite scrolling

    return PaginatedResult(
      items: pageItems,
      hasMore: endIndex < filtered.length,
      totalCount: filtered.length,
    );
  }
}
