import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tashil_real_estate/core/services/session_guard.dart';

/// What the valuation counter shows.
@immutable
class ValuationQuotaState {
  const ValuationQuotaState({required this.limit, this.remaining, this.live = false});

  /// Valuations allowed per UTC day for this caller (15 signed in, 3 for a visitor).
  final int limit;

  /// Valuations left today, as last reported by the server; null when unknown (offline and never
  /// seen today), so the app never invents a number.
  final int? remaining;

  /// True when [remaining] came from the server during this app session; false when it is the
  /// last value the server reported earlier today (cached on this device).
  final bool live;

  bool get exhausted => remaining != null && remaining! <= 0;

  @override
  bool operator ==(Object other) =>
      other is ValuationQuotaState && other.limit == limit && other.remaining == remaining && other.live == live;

  @override
  int get hashCode => Object.hash(limit, remaining, live);
}

/// TAQ-322: the AI valuation allowance. The server (`geminiGenerate` / `aiQuotaStatus`) counts
/// and enforces it per signed-in user or visitor IP, per UTC day; the app only shows the server's
/// number. The last server value is cached per account and per UTC day so an offline open can
/// show it (marked as last known); it is cleared on logout and never carried to another account.
class ValuationQuota {
  ValuationQuota._();
  static final ValuationQuota instance = ValuationQuota._();

  static const int visitorLimit = 3;
  static const int signedInLimit = 15;
  static const String statusFunction = 'aiQuotaStatus';
  static const String cacheKey = 'valuationQuota.v1';

  final ValueNotifier<ValuationQuotaState> state =
      ValueNotifier<ValuationQuotaState>(const ValuationQuotaState(limit: visitorLimit));

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// Test stand-in for the signed-in uid ('' = signed out); null uses FirebaseAuth.
  @visibleForTesting
  static String? ownerForTesting;

  /// Test stand-in for the `aiQuotaStatus` callable.
  @visibleForTesting
  static Future<Object?> Function()? statusOverride;

  static String utcDay(DateTime time) => time.toUtc().toIso8601String().substring(0, 10);

  static String _owner() {
    final forced = ownerForTesting;
    if (forced != null) return forced.isEmpty ? 'visitor' : 'uid:$forced';
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      return uid == null ? 'visitor' : 'uid:$uid';
    } catch (_) {
      return 'visitor';
    }
  }

  static int _defaultLimit(String owner) => owner == 'visitor' ? visitorLimit : signedInLimit;

  // Which account and UTC day the current [state] belongs to.
  String? _stateOwner;
  String? _stateDay;

  // TAQ-328: bumped by every refresh and by logout, so a status answer that arrives after the
  // account changed (or after a newer refresh) is dropped instead of shown to the wrong account.
  int _generation = 0;

  bool _stillCurrent(int generation, String owner) => generation == _generation && _owner() == owner;

  /// Called when the valuation dialog opens: asks the server for the caller's own count, and
  /// falls back to today's cached value for this account when the server can't be reached.
  /// TAQ-346: [timeout] shortens the status call (e.g. while the count is last known), so a
  /// call on a dead connection doesn't hold up the next check.
  Future<void> refresh({Duration? timeout}) async {
    final owner = _owner();
    final day = utcDay(clock());
    final generation = ++_generation;
    _ensureCurrent(owner, day);
    try {
      final data = await _fetchStatus(timeout ?? const Duration(seconds: 10));
      if (!_stillCurrent(generation, owner)) return;
      if (data is Map && _apply(data, owner: owner, day: day)) return;
    } catch (_) {
      // Offline or not reachable: keep the last server value below.
    }
    if (!_stillCurrent(generation, owner)) return;
    // TAQ-330: no fresh server answer, so whatever number is shown is now the last known one.
    _markStale(owner, day);
    if (state.value.remaining != null && _stateOwner == owner && _stateDay == day) return;
    final cached = await _readCache(owner, day);
    if (cached != null && _stillCurrent(generation, owner)) {
      _set(owner, day, ValuationQuotaState(limit: cached.limit, remaining: cached.remaining));
    }
  }

  /// TAQ-330: a valuation could not reach the server (offline). The number stays, marked as
  /// last known, until a successful `aiQuotaStatus` makes it live again.
  void markOffline() => _markStale(_owner(), utcDay(clock()));

  void _markStale(String owner, String day) {
    final current = state.value;
    if (_stateOwner != owner || _stateDay != day || !current.live) return;
    state.value = ValuationQuotaState(limit: current.limit, remaining: current.remaining);
  }

  /// The `quota` block a valuation answer carries.
  void applyServerQuota(Object? quota) {
    if (quota is Map) _apply(quota, owner: _owner(), day: utcDay(clock()));
  }

  /// The server refused a valuation because today's allowance is used up.
  void markExhausted({Object? details}) {
    final owner = _owner();
    final day = utcDay(clock());
    final limit = details is Map && details['limit'] is num ? (details['limit'] as num).toInt() : _defaultLimit(owner);
    _set(owner, day, ValuationQuotaState(limit: limit, remaining: 0, live: true));
    unawaited(_writeCache(owner, day, limit, 0));
  }

  /// Known to be used up today for whoever is signed in now (server-reported).
  bool get knownExhausted {
    _ensureCurrent(_owner(), utcDay(clock()));
    return state.value.exhausted;
  }

  /// Logout: forget the shown count and the device cache.
  static Future<void> clearCache() async {
    instance._generation++;
    instance._stateOwner = null;
    instance._stateDay = null;
    instance.state.value = const ValuationQuotaState(limit: visitorLimit);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(cacheKey);
    } catch (_) {}
  }

  @visibleForTesting
  void resetForTesting() {
    _generation++;
    _stateOwner = null;
    _stateDay = null;
    state.value = const ValuationQuotaState(limit: visitorLimit);
  }

  // A new account or a new UTC day never shows the previous one's number.
  void _ensureCurrent(String owner, String day) {
    if (_stateOwner == owner && _stateDay == day) return;
    _stateOwner = owner;
    _stateDay = day;
    state.value = ValuationQuotaState(limit: _defaultLimit(owner));
  }

  void _set(String owner, String day, ValuationQuotaState value) {
    _stateOwner = owner;
    _stateDay = day;
    state.value = value;
  }

  bool _apply(Map data, {required String owner, required String day}) {
    final limit = data['limit'];
    final remaining = data['remaining'];
    if (limit is! num || remaining is! num) return false;
    final serverDay = data['day'] is String ? data['day'] as String : day;
    if (serverDay != day) return false;
    final value = ValuationQuotaState(limit: limit.toInt(), remaining: remaining.toInt().clamp(0, limit.toInt()), live: true);
    _set(owner, day, value);
    unawaited(_writeCache(owner, day, value.limit, value.remaining!));
    return true;
  }

  Future<Object?> _fetchStatus(Duration timeout) async {
    final override = statusOverride;
    if (override != null) return override();
    final callable = FirebaseFunctions.instance.httpsCallable(
      statusFunction,
      options: HttpsCallableOptions(timeout: timeout),
    );
    final call = SessionGuard.instance.run(() => callable.call<Object?>({'feature': 'valuation'}));
    final result = await call.timeout(timeout + const Duration(seconds: 2));
    return result.data;
  }

  Future<ValuationQuotaState?> _readCache(String owner, String day) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(cacheKey);
      if (raw == null) return null;
      final data = jsonDecode(raw);
      if (data is! Map || data['owner'] != owner) return null;
      final limit = data['limit'];
      if (limit is! num) return null;
      // A value from an earlier UTC day says nothing about today (the server reset at midnight UTC).
      if (data['day'] != day) return null;
      final remaining = data['remaining'];
      if (remaining is! num) return null;
      return ValuationQuotaState(limit: limit.toInt(), remaining: remaining.toInt());
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(String owner, String day, int limit, int remaining) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        cacheKey,
        jsonEncode({'owner': owner, 'day': day, 'limit': limit, 'remaining': remaining}),
      );
    } catch (_) {}
  }
}
