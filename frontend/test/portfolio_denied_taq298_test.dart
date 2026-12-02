import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_controller.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_data_service.dart';
import 'package:tashil_real_estate/features/requests/services/requests_service.dart';

import 'support/portfolio_fakes.dart';

class _DeniedInvoices extends FakePortfolioBackend {
  _DeniedInvoices() : super(agency: '');

  @override
  Stream<List<PortfolioInvoice>> watchInvoices(PortfolioScope scope) => Stream.fromFuture(Future<List<PortfolioInvoice>>.delayed(
      const Duration(milliseconds: 20), () => throw FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied')));
}

Future<(PortfolioController, List<String>)> _run({required bool switchAccount}) async {
  final logs = <String>[];
  final old = debugPrint;
  debugPrint = (String? m, {int? wrapWidth}) => logs.add(m ?? '');
  addTearDown(() => debugPrint = old);
  final backend = _DeniedInvoices();
  final c = PortfolioController(
    data: PortfolioDataService(backend: backend),
    requests: RequestsService(backend: FakeRequestsBackendForPortfolio()),
    agencyOnly: false,
    includeRequests: false,
  );
  addTearDown(c.dispose);
  await c.start();
  if (switchAccount) backend.uid = 'u2';
  await Future<void>.delayed(const Duration(milliseconds: 60));
  return (c, logs);
}

void main() {
  group('TAQ-298 portfolio denial diagnostics', () {
    test('same account: logs the collection and rules-or-query, shows the error state', () async {
      final (c, logs) = await _run(switchAccount: false);
      expect(logs.any((l) => l.contains('[TAQ-298] portfolio start scope=owner')), isTrue);
      expect(logs.any((l) => l.contains('[TAQ-298] Invoices listen error=permission-denied scope=owner cause=rules-or-query')), isTrue);
      expect(c.snapshot.load, PortfolioLoad.error);
    });

    test('account switched since start: logs stale-listener and cancels quietly', () async {
      final (c, logs) = await _run(switchAccount: true);
      expect(logs.any((l) => l.contains('[TAQ-298] Invoices listen error=permission-denied scope=owner cause=stale-listener')), isTrue);
      expect(c.snapshot.load, isNot(PortfolioLoad.error));
    });
  });
}
