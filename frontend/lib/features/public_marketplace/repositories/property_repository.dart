import 'dart:async';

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
    _sampleIds = _idsIn(_countryCache);
    _watchFirestore();
  }

  /// A repository fed by [cloud] instead of Firestore, for tests.
  @visibleForTesting
  PropertyRepository.forTesting(Stream<List<PropertyItem>> cloud, {bool demo = false}) : _countryCache = initialCache(demo: demo) {
    _sampleIds = _idsIn(_countryCache);
    _listen(cloud);
  }

  static Set<String> _idsIn(Map<String, List<PropertyItem>> cache) => {for (final l in cache.values) ...l.map((p) => p.id)};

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

  StreamSubscription<List<PropertyItem>>? _cloudSub;

  /// Ids of the built-in demo listings, which no snapshot removes (demo builds only).
  late final Set<String> _sampleIds;

  /// Listings this device just published, kept until the server's copy arrives (or for
  /// [_pendingTtl]), so a new listing does not blink out between the write and the sync.
  final Map<String, DateTime> _pendingLocal = {};
  static const _pendingTtl = Duration(minutes: 5);

  /// TAQ-278: listens to the published listings instead of reading them once, so a listing the
  /// owner hides disappears, and one shown again comes back, without restarting the app.
  void _watchFirestore() {
    Stream<List<PropertyItem>> stream;
    try {
      stream = FirestoreService().watchMarketplaceProperties();
    } catch (e) {
      stream = Stream<List<PropertyItem>>.error(e);
    }
    _listen(stream);
  }

  void _listen(Stream<List<PropertyItem>> stream) {
    _cloudSub?.cancel();
    _cloudSub = stream.listen(
      applyCloudSnapshot,
      onError: (Object e) {
        debugPrint('Marketplace hydration note: $e');
        _markLoaded();
      },
    );
  }

  void _markLoaded() {
    if (!isLoaded.value) {
      isLoaded.value = true;
      updatesNotifier.value++;
    }
  }

  /// Replaces the cloud listings with [cloud]: listings no longer published are dropped, new ones
  /// added, changed ones updated (TAQ-282: the server's copy, with its public photo links,
  /// replaces this device's optimistic one).
  @visibleForTesting
  void applyCloudSnapshot(List<PropertyItem> cloud) {
    final now = DateTime.now();
    final cloudIds = {for (final p in cloud) p.id};
    _pendingLocal.removeWhere((id, at) => cloudIds.contains(id) || now.difference(at) > _pendingTtl);
    for (final entry in _countryCache.entries) {
      entry.value.removeWhere((p) => !_sampleIds.contains(p.id) && !_pendingLocal.containsKey(p.id));
    }
    for (final prop in cloud) {
      final list = _countryCache.putIfAbsent(prop.countryCode, () => []);
      list.removeWhere((p) => p.id == prop.id);
      list.insert(0, prop);
    }
    updatesNotifier.value++;
    _markLoaded();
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
    if (!_sampleIds.contains(property.id)) _pendingLocal[property.id] = DateTime.now();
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
    _pendingLocal.remove(propertyId);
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
