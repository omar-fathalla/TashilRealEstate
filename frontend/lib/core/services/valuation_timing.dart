import 'dart:convert';

/// TAQ-342 (Plan T): how the address check went before a valuation.
enum GeocodeOutcome { skipped, ok, timeout, error }

/// TAQ-342 (Plan T): whether the App Check token was ready within its short budget.
enum AppCheckPrefetch { ready, timeout, error, off }

/// TAQ-342 (Plan T): how a valuation ended.
enum ValuationOutcome { ai, offline, quota }

/// TAQ-342 (Plan T): why it ended that way.
enum ValuationEndReason { ok, invalidOutput, timeout, unavailable, notUsable, refused, error }

/// TAQ-342 (Plan T): one valuation's client-side timing. Sizes, counts, durations and enums
/// only: never an address, coordinates, prompt, answer text, uid or token.
class ValuationTiming {
  ValuationTiming({required this.country});

  /// 'EG' or 'AE'.
  final String country;
  GeocodeOutcome geocode = GeocodeOutcome.skipped;
  int geocodeMs = 0;
  AppCheckPrefetch appCheck = AppCheckPrefetch.off;
  int appCheckMs = 0;
  int calls = 0;
  int status = 0;
  int sendMs = 0;
  int totalMs = 0;
  ValuationOutcome outcome = ValuationOutcome.offline;
  ValuationEndReason reason = ValuationEndReason.error;

  Map<String, Object> toLogFields() => {
        'country': country,
        'geocode': geocode.name,
        'geocodeMs': geocodeMs,
        'appCheck': appCheck.name,
        'appCheckMs': appCheckMs,
        'calls': calls,
        'status': status,
        'sendMs': sendMs,
        'totalMs': totalMs,
        'outcome': outcome.name,
        'reason': reason.name,
      };

  String toLogLine() => 'valuation timing ${jsonEncode(toLogFields())}';
}
