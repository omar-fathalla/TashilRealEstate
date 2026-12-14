import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../models/property_item.dart';
import '../recent_searches.dart';
import '../../../core/utils/search_tokenizer.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/signout_listeners.dart';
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
  PropertyRepository._internal() : _countryCache = initialCache(demo: DemoData.enabled), _source = _firestoreSource {
    _sampleIds = _idsIn(_countryCache);
    _listen(_source());
    _watchAuth(_firebaseUserIds);
  }

  /// A repository fed by [cloud] instead of Firestore, for tests. With [userIds] it follows those
  /// auth changes and re-subscribes through [source] (default: `cloud` again).
  @visibleForTesting
  PropertyRepository.forTesting(
    Stream<List<PropertyItem>> cloud, {
    bool demo = false,
    Stream<List<PropertyItem>> Function()? source,
    Stream<String?> Function()? userIds,
  }) : _countryCache = initialCache(demo: demo),
       _source = source ?? (() => cloud) {
    _sampleIds = _idsIn(_countryCache);
    _listen(cloud);
    if (userIds != null) _watchAuth(userIds);
  }

  /// Where the published listings come from (a new stream on every call).
  final Stream<List<PropertyItem>> Function() _source;

  static Stream<List<PropertyItem>> _firestoreSource() {
    try {
      return FirestoreService().watchMarketplaceProperties();
    } catch (e) {
      return Stream<List<PropertyItem>>.error(e);
    }
  }

  static Stream<String?> _firebaseUserIds() => FirebaseAuth.instance.authStateChanges().map((u) => u?.uid);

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

  /// TAQ-475 (Retest 24 H1): listings this device just saved, until the server's public copy
  /// arrives (or for [_pendingTtl]). Only their ids are kept: the cache is filled from the server's
  /// public copy only, never from the owner's form text (which the server may mask).
  final Map<String, DateTime> _pendingLocal = {};
  static const _pendingTtl = Duration(minutes: 5);

  /// TAQ-475: the sign-out closes every listener before signing out (TAQ-336), this one included;
  /// the auth change that follows (and every later sign-in or user switch) starts it again.
  StreamSubscription<String?>? _authSub;
  bool _authSeen = false;
  String? _authUid;

  /// True while this device waits for the server's public copy of [id] after a save.
  bool isPending(String id) {
    final at = _pendingLocal[id];
    return at != null && DateTime.now().difference(at) <= _pendingTtl;
  }

  /// TAQ-528: the listener can end. The sign-out closes every guarded listener, and one opened during
  /// the sign-out window (the auth change can land there) ends at once. TAQ-532: an end during a
  /// sign-out waits for the window to actually end ([SignOutListeners.windowEnded]) and then
  /// re-subscribes once, rather than retrying a fixed number of times that a slow sign-out can
  /// outlast. The wait is bounded: after [maxWindowWait] the marketplace shows what is there (loaded)
  /// so it never spins forever, and the re-subscribe still happens if the window ends later. Windows
  /// that end with no data in between are followed at most [_maxEndRetries] times, so it never loops
  /// tightly. Any other end just shows what is there.
  Object? _cloudToken;
  Timer? _retryTimer;
  Timer? _waitTimer;
  int _endRetries = 0;
  static const _maxEndRetries = 3;
  static const _retryStep = Duration(milliseconds: 100);

  /// How long a feed that ended inside a sign-out window waits for the window to end before it
  /// shows what it has.
  @visibleForTesting
  static Duration maxWindowWait = const Duration(seconds: 10);

  void _listen(Stream<List<PropertyItem>> stream) {
    _retryTimer?.cancel();
    _retryTimer = null;
    _waitTimer?.cancel();
    _waitTimer = null;
    _cloudSub?.cancel();
    _cloudSub = null;
    final token = Object();
    _cloudToken = token;
    // TAQ-532: a guarded stream listened to inside a sign-out window ends at once, but its done event
    // can be delivered a moment after the window closed; remember that it was opened inside one.
    final openedInWindow = SignOutListeners.signingOut;
    try {
      _cloudSub = stream.listen(
        (items) {
          _endRetries = 0;
          applyCloudSnapshot(items);
        },
        onError: (Object e) {
          debugPrint('Marketplace hydration note: $e');
          _markLoaded();
        },
        onDone: () {
          if (identical(_cloudToken, token)) _onCloudDone(openedInWindow);
        },
      );
    } catch (e) {
      debugPrint('Marketplace listen note: $e');
      _markLoaded();
    }
  }

  void _onCloudDone(bool openedInWindow) {
    _cloudSub = null;
    if (!(SignOutListeners.signingOut || openedInWindow) || _endRetries >= _maxEndRetries) {
      _markLoaded();
      return;
    }
    _endRetries++;
    final token = _cloudToken;
    _waitTimer?.cancel();
    _waitTimer = Timer(maxWindowWait, () {
      _waitTimer = null;
      if (identical(_cloudToken, token)) _markLoaded();
    });
    SignOutListeners.windowEnded.then((_) {
      if (!identical(_cloudToken, token)) return;
      _waitTimer?.cancel();
      _waitTimer = null;
      _retryTimer?.cancel();
      _retryTimer = Timer(_retryStep, () {
        _retryTimer = null;
        if (identical(_cloudToken, token)) _listen(_source());
      });
    });
  }

  /// Stops listening (tests).
  @visibleForTesting
  Future<void> dispose() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    _waitTimer?.cancel();
    _waitTimer = null;
    _cloudToken = null;
    await _authSub?.cancel();
    await _cloudSub?.cancel();
  }

  void _watchAuth(Stream<String?> Function() userIds) {
    try {
      _authSub = userIds().listen(_onAuthUser, onError: (Object e) => debugPrint('Marketplace auth note: $e'));
    } catch (e) {
      debugPrint('Marketplace: no auth stream: $e');
    }
  }

  void _onAuthUser(String? uid) {
    if (!_authSeen) {
      _authSeen = true;
      _authUid = uid;
      return;
    }
    if (uid == _authUid) return;
    _authUid = uid;
    resetForAuthChange();
  }

  /// TAQ-475 (Retest 24 H1): on sign-out, sign-in or a user switch the next user starts from the
  /// server only: the in-memory listings (marketplace list, details, saved and compare all read
  /// them), the pending saves and the recent searches are cleared, and the listener starts again.
  @visibleForTesting
  void resetForAuthChange() {
    _pendingLocal.clear();
    for (final list in _countryCache.values) {
      list.removeWhere((p) => !_sampleIds.contains(p.id));
    }
    RecentSearches.clear();
    isLoaded.value = false;
    updatesNotifier.value++;
    _endRetries = 0;
    _listen(_source());
  }

  void _markLoaded() {
    if (!isLoaded.value) {
      isLoaded.value = true;
      updatesNotifier.value++;
    }
  }

  /// Replaces the cloud listings with [cloud]: listings no longer published are dropped, new ones
  /// added, changed ones updated. Every entry is the server's public copy.
  @visibleForTesting
  void applyCloudSnapshot(List<PropertyItem> cloud) {
    final now = DateTime.now();
    final cloudIds = {for (final p in cloud) p.id};
    _pendingLocal.removeWhere((id, at) => cloudIds.contains(id) || now.difference(at) > _pendingTtl);
    for (final entry in _countryCache.entries) {
      entry.value.removeWhere((p) => !_sampleIds.contains(p.id));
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

  /// TAQ-475 (Retest 24 H1): this device just saved listing [id]. Nothing is added from the form:
  /// the listing appears (or changes) when the server's public copy arrives, and is pending until
  /// then. The previous public copy of an edited listing stays as it is.
  void awaitServerCopy(String id) {
    if (_sampleIds.contains(id)) return;
    _pendingLocal[id] = DateTime.now();
    updatesNotifier.value++;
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
