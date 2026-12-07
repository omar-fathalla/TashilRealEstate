import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:tashil_real_estate/core/config/public_site.dart';
import 'dart:async';

/// Answers whether the device can reach the internet right now.
typedef OnlineProbe = Future<bool> Function();

/// TAQ-373: when a publish fails because the device is offline, wait for the connection to come
/// back and publish again by itself, a few times at most, so the owner does not have to notice
/// and tap Publish again. If the device is already online when the failure happens, the failure
/// was not about the connection and nothing is armed.
class OfflinePublishResume {
  OfflinePublishResume({
    OnlineProbe? probe,
    this.interval = const Duration(seconds: 10),
    this.maxChecks = 30,
    this.maxAutoAttempts = 3,
  }) : _probe = probe ?? defaultProbe;

  final OnlineProbe _probe;

  /// Time between connection checks while waiting.
  final Duration interval;

  /// Checks before giving up (30 x 10 s = 5 minutes).
  final int maxChecks;

  /// Automatic publishes allowed before the owner taps Publish again.
  final int maxAutoAttempts;

  Timer? _timer;
  int _attempts = 0;
  int _generation = 0;

  bool get isWaiting => _timer != null;
  int get attempts => _attempts;

  /// Starts waiting for the connection. [onOnline] runs once, when a check succeeds.
  void arm(VoidCallback onOnline) {
    cancel();
    if (_attempts >= maxAutoAttempts) return;
    final generation = ++_generation;
    () async {
      if (await _online()) return;
      if (generation != _generation) return;
      var checks = 0;
      var checking = false;
      _timer = Timer.periodic(interval, (timer) async {
        if (checking) return;
        checks++;
        if (checks > maxChecks) {
          cancel();
          return;
        }
        checking = true;
        final online = await _online();
        checking = false;
        if (online && generation == _generation && _timer == timer) {
          cancel();
          _attempts++;
          onOnline();
        }
      });
    }();
  }

  /// The owner tapped Publish: start counting automatic publishes from zero again.
  void reset() {
    cancel();
    _attempts = 0;
  }

  void cancel() {
    _generation++;
    _timer?.cancel();
    _timer = null;
  }

  Future<bool> _online() async {
    try {
      return await _probe();
    } catch (_) {
      return false;
    }
  }

  /// Fetches the small version.json of the web app (same origin on web).
  static Future<bool> defaultProbe() async {
    final base = kIsWeb ? Uri.base.origin : publicSiteBaseUrl();
    final uri = Uri.parse('$base/version.json?probe=${DateTime.now().millisecondsSinceEpoch}');
    final res = await http.head(uri).timeout(const Duration(seconds: 5));
    return res.statusCode > 0;
  }
}
